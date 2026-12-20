# FPGA Transformer Inference Accelerator

An RTL implementation of a **4×4 single-head Transformer encoder block** in synthesizable SystemVerilog, designed for FPGA inference using signed INT8 arithmetic, fixed-point computation, and multi-cycle datapaths.

The project explores how the computational operations of a Transformer can be translated into digital hardware, from matrix multiplication and self-attention to normalization and feed-forward processing. The design was functionally verified through RTL simulation and synthesized using AMD Xilinx Vivado.

## Features

- Complete single-head Transformer encoder datapath, including Query, Key, and Value (QKV) projection, scaled dot-product self-attention, output projection, residual connections, layer normalization, and a feed-forward network.
- Signed 8-bit matrix operands and multiply-accumulate (MAC) units with 32-bit accumulators.
- Fixed-point scaling, requantization, and saturation to manage numerical precision.
- Multi-cycle 4×4 matrix multiplication controlled by finite state machines (FSMs).
- Row-wise fixed-point softmax and layer normalization implemented in RTL.
- Modular architecture with start, busy, and done control signals for coordinating processing stages.
- Module-level and integrated SystemVerilog testbenches.
- FPGA synthesis, resource utilization analysis, and static timing analysis.

## Architecture

The accelerator processes a 4×4 input matrix through the following stages. Each stage performs a dedicated Transformer operation in hardware.

```mermaid
flowchart TD
    X["Input: 4×4 matrix"] --> QKV["QKV projection and requantization"]
    QKV --> Q["Query (Q)"]
    QKV --> K["Key (K)"]
    QKV --> V["Value (V)"]
    Q --> S["Scaled attention scores"]
    K --> S
    S --> SM["Row-wise fixed-point softmax"]
    SM --> C["Attention context"]
    V --> C
    C --> OP["Output projection"]
    OP --> R1["Residual addition"]
    X --> R1
    R1 --> LN1["Layer normalization"]
    LN1 --> FFN["Feed-forward network"]
    FFN --> R2["Residual addition"]
    LN1 --> R2
    R2 --> LN2["Layer normalization"]
    LN2 --> Y["Output: 4×4 matrix"]
```

### Processing stages

| Stage | Hardware implementation |
| --- | --- |
| QKV projection | Matrix multiplications generate Query, Key, and Value representations. |
| Requantization | Arithmetic right shifts and signed saturation convert wider results back to INT8. |
| Attention scores | Matrix multiplication computes query-key similarity, followed by fixed-point scaling. |
| Softmax | Row-wise processing converts scores into normalized attention weights using fixed-point arithmetic. |
| Attention context | Attention weights are applied to the Value matrix. |
| Output projection | A weight matrix multiplication projects the attention output. |
| Residual connections | Element-wise addition with signed saturation combines intermediate and skip-path values. |
| Layer normalization | Row-wise normalization uses arithmetic logic, including an integer square-root implementation. |
| Feed-forward network | Two linear transformation stages process the normalized representation. |
| Top-level control | FSMs sequence stages and manage transaction completion. |

### Numerical representation

| Parameter | Configuration |
| --- | --- |
| Attention heads | 1 |
| Input and output matrix dimensions | 4×4 |
| Matrix operand precision | Signed INT8 |
| MAC accumulation precision | Signed 32-bit |
| Requantization shift | 4 bits |
| INT8 saturation limits | −128 to +127 |
| Computation | Fixed-point, multi-cycle RTL |

Internal intermediate widths vary by operation; the design does not use INT8 for every intermediate value.

## RTL organization

The design is modular, with major components including:

| Module/file | Purpose |
| --- | --- |
| `QKV_Projection.v` | Matrix multiplication for Query, Key, and Value projections |
| `Requantization.sv` | Fixed-point shifting and saturation |
| `QKV_Requantization.sv` | Requantization of QKV outputs |
| `Attention_Scores.sv` | Attention score calculation |
| `Score_Scale.sv` | Attention score scaling |
| `Softmax_Row_4.sv`, `Softmax_Matrix.sv` | Row-level and matrix-level softmax |
| `Attention_Weights_Top.sv` | Attention weight processing |
| `Attention_Context.sv` | Weighted Value matrix computation |
| `Output_Projection_4x4.sv` | Final attention projection |
| `Residual_Add_4x4.sv` | Saturating residual addition |
| `Integer_Sqrt_64.sv` | Integer square-root computation |
| `LayerNorm_Row_4.sv`, `LayerNorm_Matrix_4x4.sv` | Row-level and matrix-level normalization |
| `FFN_Linear_4x4.sv`, `Feed_Forward_4x4.sv` | Feed-forward linear stages and integration |
| `Transformer_Block_Top.sv` | Complete Transformer block integration |
| `design_files.f` | RTL source manifest |
| `testbench.sv` | Integrated simulation testbench |
| `synth_transformer.tcl` | Vivado batch synthesis script |

The manifest also contains intermediate wrapper modules used to connect and sequence the processing stages.

## Functional verification

The design was tested with **Icarus Verilog** and inspected using **EPWave**. Individual datapath and control modules were verified before integration at the Transformer block level.

Verification covered operations including QKV requantization, score scaling, softmax, attention context, output projection, residual addition, layer normalization, and feed-forward computation.

Examples from the integrated simulation results:

| Test case | Result | Latency |
| --- | --- | ---: |
| All-zero input | PASS | 2,538 cycles |
| Known second residual and layer normalization | PASS | 2,538 cycles |
| Nonuniform attention favoring a matching token | PASS | 2,538 cycles |
| Signed weights — request 0 | PASS | 2,514 cycles |
| Signed weights — request 1 | PASS | 2,530 cycles |

All tests in the final reported regression passed. The table shows selected cases, not an exhaustive test list. Latency is measured in simulation clock cycles; it is not a measured real-board execution time.

### Run the simulation

From the repository root, using Bash and Icarus Verilog with SystemVerilog support:

```bash
tb_build=$(mktemp -d /tmp/transformer_tb.XXXXXX)

mapfile -t rtl_files < <(
    sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
        -e '/^#/d' -e '/^$/d' design_files.f
)

iverilog -g2012 -s Transformer_Block_Top_tb -o "$tb_build/sim" \
    "${rtl_files[@]}" testbench.sv &&
vvp "$tb_build/sim"
```

This command assumes the source manifest and integrated testbench are present in the repository root and match the RTL filenames. Bash 4 or newer is required for `mapfile`. Use EPWave or another waveform viewer to inspect simulation waveforms when a waveform dump is produced by the testbench.

## FPGA synthesis results

The complete RTL architecture was synthesized using **AMD Xilinx Vivado 2026.1**. The reported resource utilization was:

| Resource | Used | Available | Utilization |
| --- | ---: | ---: | ---: |
| Slice LUTs | 12,141 | 20,800 | 58.37% |
| Slice registers | 14,402 | 41,600 | 34.62% |
| DSP slices | 13 | 90 | 14.44% |
| Block RAM (BRAM) | 0 | — | 0% |

The design's hierarchical utilization and static timing reports were analyzed to identify resource-intensive modules and potential optimization opportunities.

### Selected hierarchical LUT utilization

| Module | LUTs |
| --- | ---: |
| `Attention_Norm_Top` | 7,002 |
| `LayerNorm_Matrix_4x4` | 2,849 |
| Feed-forward network | 2,225 |

These are selected hierarchy figures. Nested module counts may overlap and should not be added together.

### Run synthesis

With Vivado configured and available on your PATH, inspect the FPGA part, top module, clock constraint, and source manifest defined by the synthesis script. From the repository root, the batch invocation is:

```bash
vivado -mode batch -source synth_transformer.tcl
```

Review the generated utilization and timing reports to evaluate resource usage and critical paths. Synthesis results depend on the target FPGA, clock constraint, and tool settings.

## Run it on a cloud FPGA

The [`mrg/`](mrg/README.md) folder runs the block on a real Lattice ECP5 board from [Manhattan Reasoning Gym](https://pypi.org/project/manhattan-reasoning-gym/) (`mrg`), using the open yosys/nextpnr toolchain:

```bash
pip install manhattan-reasoning-gym     # needs Python 3.12+ and Docker
./mrg/make_verilog.sh                   # SystemVerilog -> one Verilog file, with a Wishbone wrapper
./mrg/check_wrapper.sh                  # optional: simulate it against the original RTL
mrg login
mrg run mrg/app.py                      # build, program a board, run two cases and check Z8
mrg reset                               # free the board
```

On a board the block gives the same Z8 as the RTL simulation, in 2,539 cycles (50.8 µs at 50 MHz). [`mrg/README.md`](mrg/README.md) has the register map and the details.

## Tools and technologies

| Tool / technology | Application |
| --- | --- |
| SystemVerilog / Verilog | Synthesizable RTL design and testbenches |
| Icarus Verilog | RTL simulation and functional verification |
| EPWave | Waveform inspection and debugging |
| AMD Xilinx Vivado 2026.1 | FPGA synthesis, resource and timing analysis |
| Tcl / Bash | Batch synthesis and simulation workflow |

## Project status and future work

The project has completed functional RTL verification and FPGA synthesis. It is a simulation-validated, small-scale Transformer encoder hardware prototype; it has not been deployed or tested on a physical FPGA board.

Potential extensions include:

- Reducing resource consumption and cycle latency in softmax and layer normalization.
- Exploring pipelining, parallel MAC architectures, and improved scheduling.
- Parameterizing matrix dimensions and extending the architecture to multiple attention heads.
- Comparing numerical accuracy against a software floating-point reference across larger test sets.
- Completing place-and-route, validating timing closure, and testing on physical FPGA hardware.

## Author

**Poyraz An**  
Computer Engineering student at the University of South Florida (USF)  
Interests: RTL design, FPGA development, computer architecture, and hardware acceleration for machine learning.
