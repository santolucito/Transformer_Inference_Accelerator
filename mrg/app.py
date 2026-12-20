"""Run the Transformer block on a real cloud FPGA with Manhattan Reasoning Gym (mrg).

    ./mrg/make_verilog.sh       # once: SystemVerilog -> mrg/build/transformer_mrg.v
    mrg run mrg/app.py          # builds the bitstream, programs a board, runs the cases below
    mrg reset                   # free the board when you are done

Each case loads X and all weights over the bus, starts one inference, waits for done,
and compares Z8 with the output of the RTL simulation for the same inputs.
"""
from pathlib import Path

import manhattan_reasoning_gym as mrg

DESIGN = Path(__file__).with_name("build") / "transformer_mrg.v"


class Regs(mrg.RegisterMap):
    "Byte addresses (word n => 4*n). Matrices are one word per row, column c in byte c."
    X, WQ, WK, WV, WO8, W1, W2 = 0x00, 0x10, 0x20, 0x30, 0x40, 0x50, 0x60
    GAMMA1, BETA1, B1, B2, GAMMA2, BETA2 = 0x70, 0x74, 0x78, 0x7C, 0x80, 0x84
    START, STATUS, CYCLES, Z8 = 0x100, 0x104, 0x108, 0x110


app = mrg.cloud.App("transformer_block", design=str(DESIGN), registers=Regs)


def eye(k):
    return [[k if r == c else 0 for c in range(4)] for r in range(4)]


def word(row):
    "Four signed INT8 values -> one 32-bit word, element c in byte c."
    return sum((v & 0xFF) << (8 * c) for c, v in enumerate(row))


def signed8(w):
    return [((w >> (8 * c)) & 0xFF) - 256 * ((w >> (8 * c + 7)) & 1) for c in range(4)]


# Two fixed cases; `expect` is Z8 from simulating the original RTL (Transformer_Block_Top) with Icarus.
ZERO = [[0] * 4 for _ in range(4)]
CASES = [
    dict(name="identity weights, one strong token per row",
         X=eye(32), WQ=eye(16), WK=eye(16), WV=eye(16), WO8=eye(16), W1=ZERO, W2=ZERO,
         gamma1=[16] * 4, beta1=[0] * 4, b1=[0] * 4, b2=[0] * 4, gamma2=[16] * 4, beta2=[0] * 4,
         expect=[0xF7F7F71B, 0xF7F71BF7, 0xF71BF7F7, 0x1BF7F7F7]),
    dict(name="ramp input through attention and the FFN",
         X=[[16 * (c + 1) - 4 * r for c in range(4)] for r in range(4)],
         WQ=eye(16), WK=eye(16), WV=eye(16), WO8=eye(16), W1=eye(16), W2=eye(8),
         gamma1=[16] * 4, beta1=[0] * 4, b1=[1] * 4, b2=[0] * 4, gamma2=[16] * 4, beta2=[0] * 4,
         expect=[0x1605F8ED] * 4),
]


def run(case):
    for name in ("X", "WQ", "WK", "WV", "WO8", "W1", "W2"):
        for r, row in enumerate(case[name]):
            app.write(getattr(Regs, name) + 4 * r, word(row))
    for name in ("gamma1", "beta1", "b1", "b2", "gamma2", "beta2"):
        app.write(getattr(Regs, name.upper()), word(case[name]))
    app.write(Regs.START, 1)
    while not app.read(Regs.STATUS) & 0b10:    # bit 1: done
        pass
    cycles = app.read(Regs.CYCLES)
    return [app.read(Regs.Z8 + 4 * r) for r in range(4)], cycles


@app.local_entrypoint()
def main():
    ok = True
    for case in CASES:
        z8, cycles = run(case)
        match = z8 == case["expect"]
        ok &= match
        hz = app.design_clock_hz
        timing = f" ({cycles / hz * 1e6:.1f} us at {hz / 1e6:.0f} MHz)" if hz else ""
        print(f"{'PASS' if match else 'FAIL'} {case['name']}: {cycles} cycles{timing}")
        for r, w in enumerate(z8):
            print(f"    Z8[{r}] = {signed8(w)}" + ("" if w == case["expect"][r] else f"   simulation: {signed8(case['expect'][r])}"))
    assert ok, "the board disagrees with the RTL simulation"
