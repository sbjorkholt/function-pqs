#!/usr/bin/env bash
# Train and predict both NorBERT4 sizes from scratch, unattended.
#
# Both runs use identical settings — 1024 tokens, effective batch 16, lr 1e-5,
# 20 epochs, bf16 autocast, gradient checkpointing, same data and seed — so the
# only difference between them is the model. Physical batch differs only to fit
# xlarge in 24 GB; grad-accum keeps the effective batch equal.
#
# Each model is predicted immediately after it trains, so a later failure still
# leaves the earlier pipeline complete.
#
# Usage:  nohup bash src/run_model_comparison.sh > /dev/null 2>&1 &

set -euo pipefail
cd "$(dirname "$0")/.."

PYTHON=~/.virtualenvs/nla_functions/bin/python
LABELS=data/annotation/questions_soft_labels_llm.csv
CORPUS=data/wpqs.csv

mkdir -p logs data/archive
LOG=logs/model_comparison_$(date +%Y%m%d_%H%M).log
exec > >(tee -a "$LOG") 2>&1

echo "=== started $(date) ==="

# The existing corpus predictions are what every R analysis currently reads.
# Keep a copy before overwriting so old and new can be compared.
if [ -f data/proportions_norbert4_ldl_llm.csv ]; then
    cp data/proportions_norbert4_ldl_llm.csv \
       data/archive/proportions_norbert4_ldl_llm_pre_unified.csv
fi

# From scratch: a half-written checkpoint next to a stale eval_results.json is
# how a two-epoch model ends up wearing a twenty-epoch score.
rm -rf data/norbert4_ldl_llm data/norbert4xl_ldl_llm

run_model () {
    local name=$1 batch=$2 accum=$3 model_dir=$4 out_csv=$5 predict_batch=$6

    echo; echo "=== train $name $(date +%H:%M) ==="
    "$PYTHON" src/python/train_norbert4_ldl.py \
        --model "$name" --data "$LABELS" --out "$model_dir" \
        --max-len 1024 --batch-size "$batch" --grad-accum "$accum"

    # eval_results.json is written only on a clean finish; without it the
    # checkpoint is mid-run and must not be predicted from.
    if [ ! -f "$model_dir/eval_results.json" ]; then
        echo "FAILED: $name did not finish; skipping prediction" >&2
        return 1
    fi

    echo; echo "=== predict $name $(date +%H:%M) ==="
    "$PYTHON" src/python/predict_norbert4_ldl.py \
        --model-dir "$model_dir" --data "$CORPUS" --out "$out_csv" \
        --batch-size "$predict_batch"
}

run_model large  16 1 data/norbert4_ldl_llm   data/proportions_norbert4_ldl_llm.csv   32
run_model xlarge  8 2 data/norbert4xl_ldl_llm data/proportions_norbert4xl_ldl_llm.csv 8

echo; echo "=== eval summary ==="
"$PYTHON" - <<'PY'
import json, os
for d in ["data/norbert4_ldl_llm", "data/norbert4xl_ldl_llm"]:
    p = os.path.join(d, "eval_results.json")
    if not os.path.exists(p):
        print(f"{d:26s} did not finish"); continue
    r = json.load(open(p)); c = r["config"]
    print(f"{c['model_id']:22s} JS {r['js_divergence']:.4f}  MAE {r['mae_mean']:.4f}  "
          f"best epoch {r['best_epoch']}/{c['n_epochs']}  "
          f"(len {c['max_len']}, eff. batch {c['effective_batch']})")
PY

echo; echo "=== finished $(date) ==="
