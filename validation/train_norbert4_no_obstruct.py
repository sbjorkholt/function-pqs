"""
Validation: LDL fine-tuning of NorBERT4-large WITHOUT the obstruct category.
4 categories: account, infogather, persrep, partyrep
Soft labels are renormalized to sum to 1 after dropping obstruct.
Output: data/norbert4_no_obstruct/
"""

import json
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

CATS      = ["account", "infogather", "persrep", "partyrep"]
MODEL_ID  = "ltg/norbert4-large"
OUT_DIR   = "data/norbert4_no_obstruct"
DATA_PATH = "data/questions_soft_labels.csv"

N_EPOCHS   = 20
BATCH_SIZE = 8
LR         = 1e-5
MAX_LEN    = 512
EVAL_FRAC  = 0.10
SEED       = 382132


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


def main():
    os.makedirs(OUT_DIR, exist_ok=True)

    data = pd.read_csv(DATA_PATH)

    # Drop obstruct and renormalize remaining categories to sum to 1
    labels_raw = data[CATS].values.astype(np.float32)
    row_sums = labels_raw.sum(axis=1, keepdims=True)
    row_sums = np.where(row_sums == 0, 1.0, row_sums)
    labels = labels_raw / row_sums

    texts = data["text"].tolist()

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
    model.to(device)

    optimizer = AdamW(model.parameters(), lr=LR, weight_decay=0.01)
    scheduler = CosineAnnealingLR(optimizer, T_max=N_EPOCHS * len(train_loader))

    best_js = float("inf")

    for epoch in range(N_EPOCHS):

        # ── train ──────────────────────────────────────────────────────────
        model.train()
        train_loss = 0.0

        for batch in tqdm(train_loader, desc=f"Epoch {epoch+1:02d}/{N_EPOCHS}"):
            labels_b = batch.pop("labels").to(device)
            inputs   = {k: v.to(device) for k, v in batch.items()}

            logits    = model(**inputs).logits
            log_probs = F.log_softmax(logits, dim=-1)
            labels_c  = labels_b.clamp(min=1e-8)
            loss      = F.kl_div(log_probs, labels_c, reduction="batchmean")

            loss.backward()
            optimizer.step()
            scheduler.step()
            optimizer.zero_grad()
            train_loss += loss.item()

        # ── eval ───────────────────────────────────────────────────────────
        model.eval()
        all_probs, all_labels = [], []

        with torch.no_grad():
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
            best_js = mean_js
            model.save_pretrained(OUT_DIR)
            tokenizer.save_pretrained(OUT_DIR)
            eval_preds_df = pd.DataFrame(all_probs, columns=CATS)
            eval_preds_df["id"] = data["id"].iloc[eval_idx].values
            eval_preds_df.to_csv(os.path.join(OUT_DIR, "eval_predictions.csv"), index=False)
            print(f"  → saved best model (js={best_js:.4f})")

    with open(os.path.join(OUT_DIR, "eval_results.json"), "w") as f:
        json.dump({
            "js_divergence": best_js,
            "mae_per_category": dict(zip(CATS, mae_per_cat.tolist())),
            "mae_mean": mean_mae,
            "categories": CATS,
        }, f, indent=4)

    print(f"\nDone. Best eval JS: {best_js:.4f}")


if __name__ == "__main__":
    main()
