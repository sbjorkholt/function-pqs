"""
LDL fine-tuning of NorBERT4-xlarge for WPQ intent classification.
5 categories: account, infogather, persrep, partyrep, obstruct
Loss: KL-divergence against soft label distributions from make_soft_labels.R
Model: ltg/norbert4-xlarge (trust_remote_code=True)
Output: data/norbert4xl_ldl/
"""

import argparse
import json
import math
import os

import numpy as np
import pandas as pd
import torch
import torch.nn.functional as F
from scipy.spatial.distance import jensenshannon
from torch.optim import AdamW
from torch.optim.lr_scheduler import CosineAnnealingLR
from torch.utils.data import DataLoader, Dataset
from tqdm import tqdm
from transformers import AutoModelForSequenceClassification, AutoTokenizer

CATS      = ["account", "infogather", "persrep", "partyrep", "obstruct"]
MODEL_ID  = "ltg/norbert4-xlarge"
OUT_DIR   = "data/norbert4xl_ldl"
DATA_PATH = "data/questions_soft_labels.csv"

N_EPOCHS   = 20
BATCH_SIZE = 16
GRAD_ACCUM = 1   # effective batch size = 16
LR         = 1e-5
MAX_LEN    = 512
EVAL_FRAC  = 0.10
SEED       = 382132


def reinitialize_rope_buffers(model):
    """
    Both NorBERT4 rope variants register their position-frequency tables as
    non-persistent buffers computed in __init__. HuggingFace's empty-init load
    path leaves those buffers as uninitialized memory after from_pretrained,
    which silently turns query/key into NaN on the first forward. Recompute them.
    """
    cfg = model.config
    for name, module in model.named_modules():
        cls_name = type(module).__name__

        if cls_name == "RotaryPositionalEmbeddings":
            # Fallback path: precomputed cos_matrix / sin_matrix of shape (1, max_seq, head_size)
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
            # FlashAttention path: inv_freq buffer, cos/sin computed lazily on first forward
            module.inv_freq.copy_(module._compute_inv_freq(device=module.inv_freq.device))
            module._seq_len_cached = 0  # invalidate any cached cos/sin built from bad inv_freq


class SoftLabelDataset(Dataset):
    def __init__(self, texts, labels, tokenizer):
        self.encodings = tokenizer(
            texts,
            truncation  = True,
            padding     = "max_length",
            max_length  = MAX_LEN,
        )
        self.labels = labels

    def __len__(self):
        return len(self.labels)

    def __getitem__(self, idx):
        item = {k: torch.tensor(v[idx]) for k, v in self.encodings.items()}
        item["labels"] = torch.tensor(self.labels[idx], dtype=torch.float32)
        return item


def parse_args():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--data",    default=DATA_PATH, help="soft-label CSV: id, <categories>, text")
    p.add_argument("--out",     default=OUT_DIR)
    p.add_argument("--epochs",  type=int, default=N_EPOCHS)
    p.add_argument("--max-len", type=int, default=MAX_LEN)
    p.add_argument("--batch-size", type=int, default=BATCH_SIZE)
    p.add_argument("--grad-accum", type=int, default=GRAD_ACCUM,
                   help="steps to accumulate; effective batch = batch-size * grad-accum. "
                        "Raising --max-len to 1024 needs --batch-size 8 --grad-accum 2 to "
                        "keep both the effective batch and the memory footprint unchanged.")
    return p.parse_args()


def main():
    args = parse_args()
    global OUT_DIR, MAX_LEN, N_EPOCHS, BATCH_SIZE, GRAD_ACCUM
    OUT_DIR, MAX_LEN, N_EPOCHS = args.out, args.max_len, args.epochs
    BATCH_SIZE, GRAD_ACCUM = args.batch_size, args.grad_accum
    print(f"train: {args.data} -> {OUT_DIR} | {N_EPOCHS} epochs, max_len {MAX_LEN}, "
          f"batch {BATCH_SIZE} x accum {GRAD_ACCUM} = effective {BATCH_SIZE * GRAD_ACCUM}")
    os.makedirs(OUT_DIR, exist_ok=True)

    data   = pd.read_csv(args.data)
    labels = data[CATS].values.astype(np.float32)
    texts  = data["text"].tolist()

    np.random.seed(SEED)
    eval_idx  = np.random.choice(len(texts), size=int(EVAL_FRAC * len(texts)), replace=False)
    train_idx = np.setdiff1d(np.arange(len(texts)), eval_idx)

    pd.DataFrame({"id": data["id"].iloc[eval_idx].values}).to_csv(
        os.path.join(OUT_DIR, "eval_ids.csv"), index=False
    )

    tokenizer = AutoTokenizer.from_pretrained(MODEL_ID, trust_remote_code=True)

    train_ds = SoftLabelDataset([texts[i] for i in train_idx], labels[train_idx], tokenizer)
    eval_ds  = SoftLabelDataset([texts[i] for i in eval_idx],  labels[eval_idx],  tokenizer)

    train_loader = DataLoader(train_ds, batch_size=BATCH_SIZE, shuffle=True)
    eval_loader  = DataLoader(eval_ds,  batch_size=BATCH_SIZE, shuffle=False)

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"Device: {device}")

    model = AutoModelForSequenceClassification.from_pretrained(
        MODEL_ID, num_labels=len(CATS), trust_remote_code=True
    )
    reinitialize_rope_buffers(model)
    model.gradient_checkpointing_enable()
    model.to(device)

    optimizer = AdamW(model.parameters(), lr=LR, weight_decay=0.01)
    # The scheduler advances once per optimizer step, not once per batch, so its
    # horizon must be counted in optimizer steps. Sizing it in batches leaves the
    # cosine only 1/GRAD_ACCUM traversed at the end of training, so the learning
    # rate never anneals and the last epoch is always the best one.
    optimizer_steps_per_epoch = math.ceil(len(train_loader) / GRAD_ACCUM)
    scheduler = CosineAnnealingLR(optimizer, T_max=N_EPOCHS * optimizer_steps_per_epoch)

    best_js = float("inf")
    best_mae_per_cat, best_mae, best_epoch = None, None, None

    for epoch in range(N_EPOCHS):

        # ── train ──────────────────────────────────────────────────────────
        model.train()
        train_loss = 0.0
        optimizer.zero_grad()

        for step, batch in enumerate(tqdm(train_loader, desc=f"Epoch {epoch+1:02d}/{N_EPOCHS}")):
            labels_b = batch.pop("labels").to(device)
            inputs   = {k: v.to(device) for k, v in batch.items()}

            with torch.amp.autocast("cuda", dtype=torch.bfloat16):
                logits    = model(**inputs).logits
                log_probs = F.log_softmax(logits, dim=-1)
                labels_c  = labels_b.clamp(min=1e-8)
                loss      = F.kl_div(log_probs, labels_c, reduction="batchmean") / GRAD_ACCUM

            loss.backward()
            train_loss += loss.item() * GRAD_ACCUM

            if (step + 1) % GRAD_ACCUM == 0 or (step + 1) == len(train_loader):
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                optimizer.step()
                scheduler.step()
                optimizer.zero_grad()

        # ── eval ───────────────────────────────────────────────────────────
        model.eval()
        all_probs, all_labels = [], []

        with torch.no_grad(), torch.amp.autocast("cuda", dtype=torch.bfloat16):
            for batch in eval_loader:
                labels_b = batch.pop("labels").to(device)
                inputs   = {k: v.to(device) for k, v in batch.items()}

                logits = model(**inputs).logits
                probs  = F.softmax(logits, dim=-1)
                all_probs.append(probs.cpu().numpy())
                all_labels.append(labels_b.cpu().numpy())

        all_probs  = np.vstack(all_probs)
        all_labels = np.vstack(all_labels)

        js_divs  = [jensenshannon(p, q) ** 2 for p, q in zip(all_probs, all_labels)]
        mean_js  = float(np.mean(js_divs))
        mae_per_cat = np.abs(all_probs - all_labels).mean(axis=0)
        mean_mae = float(mae_per_cat.mean())

        print(
            f"Epoch {epoch + 1:02d}/{N_EPOCHS} | "
            f"train_loss: {train_loss / len(train_loader):.4f} | "
            f"eval_js: {mean_js:.4f} | eval_mae: {mean_mae:.4f}"
        )

        if mean_js < best_js:
            # Capture the metrics *of this epoch*, not whatever the loop happens to
            # hold at the end: the saved checkpoint is this one, so eval_results.json
            # must describe it. Reporting a best-epoch JS beside a last-epoch MAE
            # describes two different models.
            best_js, best_mae_per_cat, best_mae, best_epoch = \
                mean_js, mae_per_cat, mean_mae, epoch + 1
            model.save_pretrained(OUT_DIR)
            tokenizer.save_pretrained(OUT_DIR)
            eval_preds_df = pd.DataFrame(all_probs, columns=CATS)
            eval_preds_df["id"] = data["id"].iloc[eval_idx].values
            eval_preds_df.to_csv(os.path.join(OUT_DIR, "eval_predictions.csv"), index=False)
            print(f"  → saved best model (js={best_js:.4f})")

    with open(os.path.join(OUT_DIR, "eval_results.json"), "w") as f:
        json.dump({
            "js_divergence": best_js,
            "mae_per_category": dict(zip(CATS, best_mae_per_cat.tolist())),
            "mae_mean": best_mae,
            "best_epoch": best_epoch,
            "n_epochs": N_EPOCHS,
            "categories": CATS,
        }, f, indent=4)

    print(f"\nDone. Best eval JS: {best_js:.4f} (epoch {best_epoch}/{N_EPOCHS}), MAE {best_mae:.4f}")


if __name__ == "__main__":
    main()
