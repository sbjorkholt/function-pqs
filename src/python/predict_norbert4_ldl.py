"""
Predict WPQ function distributions with a fine-tuned NorBERT4 checkpoint.

Works for any checkpoint written by train_norbert4_ldl.py, whichever model size
it used. max_len defaults to the value the checkpoint was trained with, read from
its eval_results.json, so prediction cannot silently truncate at a different
length than training did.

Output: a CSV of id + one column per category.
"""

import argparse
import json
import os
import re

import numpy as np
import pandas as pd
import torch
import torch.nn.functional as F
from torch.utils.data import DataLoader, Dataset
from tqdm import tqdm
from transformers import AutoModelForSequenceClassification, AutoTokenizer

CATS      = ["account", "infogather", "persrep", "partyrep", "obstruct"]
MODEL_DIR = "data/norbert4_ldl"
DATA_PATH = "data/wpqs.csv"
OUT_PATH  = "data/proportions_norbert4_ldl.csv"

BATCH_SIZE      = 32
FALLBACK_MAX_LEN = 1024   # only used for checkpoints predating the recorded config


def normalize_text(x):
    """
    Same normalisation make_train.R applies when building the training set.
    Training text comes from the soft-label CSV, which is already stripped;
    prediction reads raw wpqs.csv, where 77% of questions still carry <br/>.
    Without this the model predicts on text of a different shape than it saw.
    """
    x = re.sub(r"<br\s*/?>", " ", x)
    x = re.sub(r"Tidligere innsendt spørsmål gjentas:", " ", x)
    x = re.sub(r"Spørsmål fra [^:]+:", " ", x)
    x = re.sub(r"\s+", " ", x).strip()
    x = re.sub(r"NA$", "", x)
    return re.sub(r"\s+", " ", x).strip()


def reinitialize_rope_buffers(model):
    """
    Both NorBERT4 rope variants register their position-frequency tables as
    persistent=False buffers. They aren't saved with the checkpoint, and
    HuggingFace's empty-init load path leaves them as uninitialized memory,
    which silently turns query/key into NaN on the first forward. Recompute them.
    """
    cfg = model.config
    for name, module in model.named_modules():
        cls_name = type(module).__name__

        if cls_name == "RotaryPositionalEmbeddings":
            layer_idx = int(name.split(".")[name.split(".").index("layers") + 1])
            theta     = 160_000 if (layer_idx + 1) % cfg.local_global_ratio == 0 else 10_000
            head_size = module.cos_matrix.size(-1)
            max_seq   = module.cos_matrix.size(-2)
            inv_freq  = 1.0 / (theta ** (torch.arange(0, head_size, 2, dtype=torch.float32) / head_size))
            pos       = torch.arange(max_seq, dtype=torch.float32)
            embedding = torch.einsum("n, d -> nd", pos, inv_freq)
            embedding = torch.cat([embedding, embedding], dim=-1).unsqueeze(0)
            module.cos_matrix.copy_(embedding.cos())
            module.sin_matrix.copy_(embedding.sin())

        elif cls_name == "UnpaddedRotaryEmbedding":
            module.inv_freq.copy_(module._compute_inv_freq(device=module.inv_freq.device))
            module._seq_len_cached = 0


class TextDataset(Dataset):
    def __init__(self, texts, tokenizer, max_len):
        self.encodings = tokenizer(
            texts,
            truncation = True,
            padding    = "max_length",
            max_length = max_len,
        )

    def __len__(self):
        return len(self.encodings["input_ids"])

    def __getitem__(self, idx):
        return {k: torch.tensor(v[idx]) for k, v in self.encodings.items()}


def training_max_len(model_dir):
    """The max_len the checkpoint was trained at, or None if it predates the record."""
    results_path = os.path.join(model_dir, "eval_results.json")
    if not os.path.exists(results_path):
        return None
    with open(results_path) as f:
        return json.load(f).get("config", {}).get("max_len")


def parse_args():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--model-dir",  default=MODEL_DIR)
    p.add_argument("--data",       default=DATA_PATH)
    p.add_argument("--out",        default=OUT_PATH)
    p.add_argument("--max-len",    type=int, default=None,
                   help="override the training max_len recorded in the checkpoint")
    p.add_argument("--batch-size", type=int, default=BATCH_SIZE)
    p.add_argument("--no-amp", action="store_true",
                   help="predict in fp32 instead of bfloat16 autocast")
    args = p.parse_args()

    trained_at = training_max_len(args.model_dir)
    if args.max_len is None:
        args.max_len = trained_at if trained_at else FALLBACK_MAX_LEN
        if trained_at is None:
            print(f"warning: {args.model_dir} records no training config; "
                  f"assuming max_len {args.max_len}")
    elif trained_at and args.max_len != trained_at:
        print(f"warning: predicting at max_len {args.max_len} but the checkpoint "
              f"was trained at {trained_at}")
    return args


def main():
    args = parse_args()

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"Device: {device}")
    print(f"predict: {args.data} with {args.model_dir} (max_len {args.max_len}) -> {args.out}")

    tokenizer = AutoTokenizer.from_pretrained(args.model_dir, trust_remote_code=True)
    model = AutoModelForSequenceClassification.from_pretrained(
        args.model_dir, num_labels=len(CATS), trust_remote_code=True
    )
    reinitialize_rope_buffers(model)
    model.to(device)
    model.eval()

    data  = pd.read_csv(args.data)
    texts = [normalize_text(t) for t in data["text"].fillna("").tolist()]

    dataset = TextDataset(texts, tokenizer, args.max_len)
    loader  = DataLoader(dataset, batch_size=args.batch_size, shuffle=False)

    autocast = torch.amp.autocast("cuda", dtype=torch.bfloat16,
                                  enabled=not args.no_amp and device.type == "cuda")

    all_probs = []
    with torch.no_grad(), autocast:
        for batch in tqdm(loader, desc="Predicting"):
            inputs = {k: v.to(device) for k, v in batch.items()}
            logits = model(**inputs).logits
            probs  = F.softmax(logits.float(), dim=-1)
            all_probs.append(probs.cpu().numpy())

    all_probs = np.vstack(all_probs)

    result = pd.DataFrame(all_probs, columns=CATS)
    result.insert(0, "id", data["id"].values)
    result.to_csv(args.out, index=False)

    print(f"\nPredicted {len(result)} documents → {args.out}")
    print("\nCategory means:")
    print(result[CATS].mean().to_string())


if __name__ == "__main__":
    main()
