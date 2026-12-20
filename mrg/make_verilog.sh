#!/usr/bin/env bash
# Turn the SystemVerilog design plus the Wishbone wrapper into one plain Verilog file,
# mrg/build/transformer_mrg.v, which is what `mrg` builds for the board (its build reads
# plain Verilog, not SystemVerilog).
#
# The conversion uses yosys with the slang SystemVerilog frontend. Both are already in
# the mrg toolchain image, so all you need is Docker. With a local yosys that has slang
# (OSS CAD Suite), set LOCAL_YOSYS=1 to skip Docker.
set -euo pipefail
cd "$(dirname "$0")/.."

IMAGE=ghcr.io/manhattanreasoning/mrg-sandbox@sha256:f2d8ac33821e5949faa87c953d8ff9039c9e5fc752bca40b6c328c574fd83975
mapfile -t rtl < <(sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/^#/d' -e '/^$/d' design_files.f)
mkdir -p mrg/build

script="read_slang ${rtl[*]} mrg/Transformer_MRG.sv --top transformer_mrg; \
hierarchy -top transformer_mrg; proc; flatten; opt_clean; \
write_verilog -noattr mrg/build/transformer_mrg.v"

if [[ "${LOCAL_YOSYS:-0}" == 1 ]]; then
    yosys -q -m slang -p "$script"
else
    docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/w" -w /w --entrypoint yosys "$IMAGE" -q -m slang -p "$script"
fi
echo "wrote mrg/build/transformer_mrg.v"
