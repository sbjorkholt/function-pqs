"""
Predict WPQ intent distributions using fine-tuned NorBERT4-xlarge.
Loads the best checkpoint from data/norbert4xl_ldl/ and predicts on all WPQs.
Output: data/proportions_norbert4xl_ldl.csv
"""

import argparse
import re

import numpy as np
import pandas as pd
import torch
import torch.nn.functional as F
from torch.utils.data import DataLoader, Dataset
from tqdm import tqdm
from transformers import AutoModelForSequenceClassification, AutoTokenizer

CATS      = ["account", "infogather", "persrep", "partyrep", "obstruct"]
MODEL_DIR = "data/norbert4xl_ldl"
DATA_PATH = "data/wpqs.csv"
OUT_PATH  = "data/proportions_norbert4xl_ldl.csv"

BATCH_SIZE = 16
MAX_LEN    = 512
def normalize_text(x):
    """
    Same normalisation make_train.R applies when building the training set.
    Training text comes from questions_soft_labels.csv, which is already stripped;
    prediction reads raw wpqs.csv, where 77% of questions still carry <br/>. Without
    this the model predicts on text of a different shape than it was trained on.
    """
    x = re.sub(r"<br\s*/?>", " ", x)
    x = re.sub(r"Tidligere innsendt spørsmål gjentas:", " ", x)
    x = re.sub(r"Spørsmål fra [^:]+:", " ", x)
    x = re.sub(r"\s+", " ", x).strip()
    x = re.sub(r"NA$", "", x)
    return re.sub(r"\s+", " ", x).strip()


def reinitialize_rope_buffers(model):
    """
    NorBERT4's rope position tables are persistent=False buffers — they aren't
    saved with the checkpoint and HuggingFace's empty-init load path leaves them
    as uninitialized memory. Recompute them, or query/key go NaN on first forward.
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
    def __init__(self, texts, tokenizer, max_len=MAX_LEN):
        self.encodings = tokenizer(
            texts,
            truncation  = True,
            padding     = "max_length",
            max_length  = max_len,
        )

    def __len__(self):
        return len(self.encodings["input_ids"])

    def __getitem__(self, idx):
        return {k: torch.tensor(v[idx]) for k, v in self.encodings.items()}


def main():
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"Device: {device}")

    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--model-dir", default=MODEL_DIR)
    p.add_argument("--data",      default=DATA_PATH)
    p.add_argument("--out",       default=OUT_PATH)
    p.add_argument("--max-len",   type=int, default=MAX_LEN)
    args = p.parse_args()
    print(f"predict: {args.data} with {args.model_dir} (max_len {args.max_len}) -> {args.out}")

    tokenizer = AutoTokenizer.from_pretrained(args.model_dir, trust_remote_code=True)
    model = AutoModelForSequenceClassification.from_pretrained(
        args.model_dir, num_labels=len(CATS), trust_remote_code=True
    )
    reinitialize_rope_buffers(model)
    model.to(device)
    model.eval()

    data  = pd.read_csv(args.data)
    texts = data["text"].fillna("").tolist()
    texts = [normalize_text(t) for t in texts]

    dataset = TextDataset(texts, tokenizer, args.max_len)
    loader  = DataLoader(dataset, batch_size=BATCH_SIZE, shuffle=False)

    all_probs = []
    with torch.no_grad(), torch.amp.autocast("cuda", dtype=torch.bfloat16):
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
    print(f"\nCategory means:")
    print(result[CATS].mean().to_string())


if __name__ == "__main__":
    main()
