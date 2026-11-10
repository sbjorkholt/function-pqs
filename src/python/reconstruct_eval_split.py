"""
Rebuild the held-out evaluation split that train_norbert4_ldl.py drew, without
needing the checkpoint directory (eval_ids.csv is written there, and it is not
in git).

The split is np.random.seed(SEED) followed by np.random.choice over the rows of
the training file, in file order. NumPy's legacy global generator is frozen
across versions, so the same file and seed give the same split. Whenever a
checkpoint's eval_ids.csv is present, the reconstruction is checked against it.

    python src/python/reconstruct_eval_split.py

Output: data/crosscoding/heldout_ids.csv -- id, in the order the split drew them
"""

import os
import sys

import numpy as np
import pandas as pd

from label_version import version_path

# Must match train_norbert4_ldl.py. Not imported from there, because that module
# loads torch and transformers at import time.
EVAL_FRAC = 0.10
SEED      = 382132

DATA_PATH      = version_path("soft_labels.csv")
OUT_PATH       = "data/crosscoding/heldout_ids.csv"
CHECKPOINT_IDS = [version_path("norbert4_ldl_llm", "eval_ids.csv"), version_path("norbert4xl_ldl_llm", "eval_ids.csv")]


def main():
    data = pd.read_csv(DATA_PATH)
    np.random.seed(SEED)
    eval_idx = np.random.choice(len(data), size=int(EVAL_FRAC * len(data)), replace=False)
    heldout  = pd.DataFrame({"id": data["id"].iloc[eval_idx].values})

    checked = 0
    for path in CHECKPOINT_IDS:
        if not os.path.exists(path):
            continue
        if pd.read_csv(path)["id"].tolist() != heldout["id"].tolist():
            sys.exit(f"reconstruction does not match {path}; use that file instead")
        print(f"matches {path}")
        checked += 1
    if not checked:
        print("no checkpoint eval_ids.csv found; the split is reconstructed, not checked")

    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    heldout.to_csv(OUT_PATH, index=False)
    print(f"{len(heldout)} held-out ids of {len(data)} -> {OUT_PATH}")


if __name__ == "__main__":
    main()
