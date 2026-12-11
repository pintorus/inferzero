#!/usr/bin/env bash
# Alchemist (A770) tuner: one ARC_* variable at a time against the default,
# median of N runs of runz --bench-pp, CSV out (format from the A770 study).
# usage: bench/alchemist_tune.sh MODEL [PP] [TG] [REPS] > results.csv
set -uo pipefail
cd "$(dirname "$0")/.."
M=${1:?model.gguf}; PP=${2:-4096}; TG=${3:-256}; REPS=${4:-3}; CTX=${CTX:-$((PP+TG+512))}
commit=$(git rev-parse --short HEAD 2>/dev/null || echo unknown)
driver=$(dpkg-query -W -f='${Version}' libze-intel-gpu1 2>/dev/null || echo unknown)
model=$(basename "$M")
SWEEP=(
  ""
  ARC_BATCH=32 ARC_BATCH=64 ARC_BATCH=128
  ARC_GEMM_SPLIT=8 ARC_GEMM_SPLIT=17 ARC_GEMM_SPLIT=34
  ARC_GEMM_GRF=128 ARC_GEMM_GRF=256
  ARC_GEMM_XW_TM=16 ARC_GEMM_XW_TM=32 ARC_GEMM_XW_TM=64
  ARC_GEMM_XW_NC=1 ARC_GEMM_XW_NC=2 ARC_GEMM_XW_NC=4
  ARC_GVROWS=1 ARC_GVROWS=2 ARC_GVROWS=4
  ARC_MOE_X8=0 ARC_MOE_X8=1
  ARC_MOE_XW8=0 ARC_MOE_XW8=1 ARC_MOE_XW8=16
  ARC_MOE_DN_QIN=0 ARC_MOE_DN_QIN=1
  ARC_MOE_RG_KQ=0 ARC_MOE_RG_KQ=1
)
[ -n "${ONLY:-}" ] && SWEEP=("${ONLY}")
med() { sort -g | awk '{a[NR]=$1} END{print (NR? a[int((NR+1)/2)] : "")}'; }
echo "commit,gpu,driver,model,quant,context,config,prefill_tps,decode_tps,ttft_ms,vram_mib,ram_mib,power_w,logits_ok"
for cfg in "${SWEEP[@]}"; do
  pps=(); tgs=()
  for ((r=0; r<REPS; r++)); do
    out=$(env ${cfg} timeout 900 ./bin/runz "$M" --bench-pp "$PP" --n "$TG" --ctx "$CTX" 2>&1)
    pps+=("$(grep -E "^pp$PP run" <<<"$out" | tail -1 | grep -oE '[0-9.]+ tokens/s' | cut -d' ' -f1)")
    tgs+=("$(grep -E "^tg$TG:" <<<"$out" | grep -oE '[0-9.]+ tokens/s' | cut -d' ' -f1)")
  done
  pp=$(printf '%s\n' "${pps[@]}" | grep . | med); tg=$(printf '%s\n' "${tgs[@]}" | grep . | med)
  echo "$commit,A770,$driver,$model,IQ4_XS,$PP,${cfg:-default},${pp:-fail},${tg:-fail},,,,,"
done
