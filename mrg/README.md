# Running the Transformer block on a cloud FPGA

This folder runs `Transformer_Block_Top` on a real FPGA from [Manhattan Reasoning Gym](https://pypi.org/project/manhattan-reasoning-gym/) (`mrg`): a Lattice ECP5-5G board (LFE5UM5G-85F) that you program and talk to from Python. The build uses the open toolchain (yosys and nextpnr), so it needs no Vivado.

## What you need

- Python 3.12 or newer and Docker (the `mrg` toolchain image, about 1.7 GB, is pulled on first use)
- An `mrg` API key for the board (`mrg login`). Steps 1 to 3 need no key.

```bash
pip install manhattan-reasoning-gym
```

## 1. Make one Verilog file

```bash
./mrg/make_verilog.sh
```

The board's build reads plain Verilog, not SystemVerilog. This script reads every file in `design_files.f` plus the bus wrapper `mrg/Transformer_MRG.sv` with yosys and its slang SystemVerilog frontend, both already in the `mrg` image. It writes the whole design as one flat module, `mrg/build/transformer_mrg.v`.

## 2. Check the conversion in a simulator (optional, no board)

```bash
./mrg/check_wrapper.sh
```

This simulates the converted board design next to the original `Transformer_Block_Top` in Icarus Verilog. It feeds both 12 random requests, loading the board design over its bus as the board's SoC does, and checks that every output row matches. It takes about 3 minutes.

## 3. See how big and fast it is (optional, no board)

```bash
mrg synth mrg/build/transformer_mrg.v    # resource use
mrg pnr   mrg/build/transformer_mrg.v    # place and route with the board's SoC: real Fmax and timing
```

On the ECP5 the design synthesizes to 6.6k LUT4s, 14.4k flip-flops and 9 DSP blocks (MULT18X18D).

## 4. Run it on the board

```bash
mrg login
mrg run mrg/app.py
mrg reset                                 # free the board when you are done
```

`mrg run` builds the bitstream on your computer with Docker (`--cloud` builds it in the cloud instead), programs a board, and runs `mrg/app.py`. The script loads X and all the weights over the bus, starts an inference, waits for `done`, and compares Z8 with the RTL simulation for the same inputs. It runs two fixed cases and prints the cycle count of each.

On a board (December 2026) both cases match the simulation exactly, at 2,539 cycles each: 50.8 µs at the 50 MHz design clock.

```text
PASS identity weights, one strong token per row: 2539 cycles (50.8 us at 50 MHz)
PASS ramp input through attention and the FFN: 2539 cycles (50.8 us at 50 MHz)
```

After the first run the board stays yours: `mrg run mrg/app.py --no-program` runs again without rebuilding.

## The register map

Byte address = 4 × word, which is what `app.read` / `app.write` and `mrg read` / `mrg write` take. Matrices take one word per row, with column `c` in byte `c` (bits `8c+7` to `8c`), as signed INT8. Vectors use the same layout, with element `c` in byte `c`.

| Byte address | Word | | |
|---|---|---|---|
| `0x00` to `0x0C` | 0 to 3 | write, read | X |
| `0x10`, `0x20`, `0x30`, `0x40` | 4, 8, 12, 16 | write, read | WQ, WK, WV, WO8 (4 rows each) |
| `0x50`, `0x60` | 20, 24 | write, read | W1, W2 (4 rows each) |
| `0x70` to `0x84` | 28 to 33 | write, read | gamma1, beta1, b1, b2, gamma2, beta2 |
| `0x100` | 64 | write | start one inference with the inputs above (ignored while busy) |
| `0x104` | 65 | read | bit 0 busy, bit 1 done (stays set until the next start) |
| `0x108` | 66 | read | clock cycles from start to done of the last inference |
| `0x110` to `0x11C` | 68 to 71 | read | Z8, one row per word |

## Files

| File | What it does |
|---|---|
| `Transformer_MRG.sv` | Wishbone wrapper: the bus contract `mrg` binds to, input registers, start/status, Z8 readout |
| `make_verilog.sh` | SystemVerilog to one plain Verilog file, with yosys-slang from the `mrg` image |
| `wrapper_tb.sv`, `check_wrapper.sh` | simulate the converted design against the original RTL |
| `app.py` | the `mrg run` entry point: load inputs, run, compare Z8 |
