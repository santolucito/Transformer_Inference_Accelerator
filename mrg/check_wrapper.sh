#!/usr/bin/env bash
# Simulate the converted board design next to the original RTL and check they agree.
# Uses Icarus Verilog from the mrg toolchain image (or your own with LOCAL_IVERILOG=1).
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -f mrg/build/transformer_mrg.v ]] || ./mrg/make_verilog.sh

IMAGE=ghcr.io/manhattanreasoning/mrg-sandbox@sha256:f2d8ac33821e5949faa87c953d8ff9039c9e5fc752bca40b6c328c574fd83975
mapfile -t rtl < <(sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/^#/d' -e '/^$/d' design_files.f)
cmd="iverilog -g2012 -s wrapper_tb -o /tmp/wrapper_sim ${rtl[*]} mrg/build/transformer_mrg.v mrg/wrapper_tb.sv && vvp -n /tmp/wrapper_sim"

if [[ "${LOCAL_IVERILOG:-0}" == 1 ]]; then
    bash -c "$cmd"
else
    docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/w" -w /w --entrypoint sh "$IMAGE" -c "$cmd"
fi
