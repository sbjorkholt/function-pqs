"""
LDL fine-tuning of NorBERT4 for WPQ function classification.

5 categories: account, infogather, persrep, partyrep, obstruct
Loss: KL-divergence against the soft-label distributions built by build_llm_soft_labels.R
Model: --model large | xlarge (or any HuggingFace id), loaded with trust_remote_code=True

One script covers both model sizes so that a size comparison differs only in the
model. Every run records the settings it used in eval_results.json, and
predict_norbert4_ldl.py reads max_len back from there.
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

CATS = ["account", "infogather", "persrep", "partyrep", "obstruct"]

MODEL_IDS = {"large": "ltg/norbert4-large", "xlarge": "ltg/norbert4-xlarge"}
OUT_DIRS  = {"large": "data/norbert4_ldl",  "xlarge": "data/norbert4xl_ldl"}

DATA_PATH  = "data/manual_coding/questions_soft_labels.csv"
N_EPOCHS   = 20
BATCH_SIZE = 16
GRAD_ACCUM = 1
LR         = 1e-5
MAX_LEN    = 1024
EVAL_FRAC  = 0.10
SEED       = 382132


def reinitialize_rope_buffers(model):
    """
    Both NorBERT4 rope variants register their position-frequency tables as
    persistent=False buffers computed in __init__. They aren't saved with the
    checkpoint, and HuggingFace's empty-init load path leaves them as
    uninitialized memory after from_pretrained, which silently turns query/key
    into NaN on the first forward. Recompute them.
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
            module._seq_len_cached = 0  # invalidate cos/sin cached from the bad inv_freq


class SoftLabelDataset(Dataset):
    def __init__(self, texts, labels, tokenizer, max_len):
        self.encodings = tokenizer(
            texts,
            truncation = True,
            padding    = "max_length",
            max_length = max_len,
        )
        self.labels = labels

    def __len__(self):
        return len(self.labels)

    def __getitem__(self, idx):
        item = {k: torch.tensor(v[idx]) for k, v in self.encodings.items()}
        item["labels"] = torch.tensor(self.labels[idx], dtype=torch.float32)
        return item


def parse_args():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--model", default="large",
                   help="large, xlarge, or a HuggingFace model id (default: large)")
    p.add_argument("--data",  default=DATA_PATH,
                   help="soft-label CSV: id, <categories>, and optionally text")
    p.add_argument("--questions", default="data/annotation/questions.jsonl",
                   help="JSONL with qid and text, used when the soft-label CSV has no text column")
    p.add_argument("--out",   default=None,
                   help="output directory (default: data/norbert4_ldl or data/norbert4xl_ldl)")
    p.add_argument("--epochs",     type=int, default=N_EPOCHS)
    p.add_argument("--max-len",    type=int, default=MAX_LEN)
    p.add_argument("--batch-size", type=int, default=BATCH_SIZE)
    p.add_argument("--grad-accum", type=int, default=GRAD_ACCUM,
                   help="batches to accumulate; effective batch = batch-size * grad-accum")
    p.add_argument("--lr", type=float, default=LR)
    p.add_argument("--no-amp", action="store_true",
                   help="train in fp32 instead of bfloat16 autocast")
    p.add_argument("--no-grad-checkpointing", action="store_true",
                   help="keep all activations; faster per step, much more memory")
    args = p.parse_args()

    args.model_id = MODEL_IDS.get(args.model, args.model)
    if args.out is None:
        if args.model not in OUT_DIRS:
            p.error("--out is required when --model is a raw HuggingFace id")
        args.out = OUT_DIRS[args.model]
    return args


def main():
    args = parse_args()
    os.makedirs(args.out, exist_ok=True)
    print(f"train: {args.model_id} on {args.data} -> {args.out}\n"
          f"       {args.epochs} epochs, max_len {args.max_len}, lr {args.lr}, "
          f"batch {args.batch_size} x accum {args.grad_accum} "
          f"= effective {args.batch_size * args.grad_accum}")

    data   = pd.read_csv(args.data)
    if "text" not in data.columns:
        # The LLM soft labels carry ids only; the text is stored once, in the questions file.
        questions = pd.read_json(args.questions, lines=True)[["qid", "text"]]
        data = data.merge(questions, left_on="id", right_on="qid", how="left", validate="one_to_one")
        if data["text"].isna().any():
            raise SystemExit(f"{data['text'].isna().sum()} ids in {args.data} have no text in {args.questions}")
    labels = data[CATS].values.astype(np.float32)
    texts  = data["text"].tolist()

    np.random.seed(SEED)
    eval_idx  = np.random.choice(len(texts), size=int(EVAL_FRAC * len(texts)), replace=False)
    train_idx = np.setdiff1d(np.arange(len(texts)), eval_idx)

    pd.DataFrame({"id": data["id"].iloc[eval_idx].values}).to_csv(
        os.path.join(args.out, "eval_ids.csv"), index=False
    )

    tokenizer = AutoTokenizer.from_pretrained(args.model_id, trust_remote_code=True)

    train_ds = SoftLabelDataset([texts[i] for i in train_idx], labels[train_idx],
                                tokenizer, args.max_len)
    eval_ds  = SoftLabelDataset([texts[i] for i in eval_idx],  labels[eval_idx],
                                tokenizer, args.max_len)

    train_loader = DataLoader(train_ds, batch_size=args.batch_size, shuffle=True)
    eval_loader  = DataLoader(eval_ds,  batch_size=args.batch_size, shuffle=False)

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"Device: {device}")

    model = AutoModelForSequenceClassification.from_pretrained(
        args.model_id, num_labels=len(CATS), trust_remote_code=True
    )
    reinitialize_rope_buffers(model)
    if not args.no_grad_checkpointing:
        model.gradient_checkpointing_enable()
    model.to(device)

    autocast = torch.amp.autocast("cuda", dtype=torch.bfloat16,
                                  enabled=not args.no_amp and device.type == "cuda")

    optimizer = AdamW(model.parameters(), lr=args.lr, weight_decay=0.01)
    # The scheduler advances once per optimizer step, not once per batch, so its
    # horizon must be counted in optimizer steps. Sizing it in batches leaves the
    # cosine only 1/grad_accum traversed by the end of training, so the learning
    # rate never anneals and the last epoch is always the best one.
    optimizer_steps_per_epoch = math.ceil(len(train_loader) / args.grad_accum)
    scheduler = CosineAnnealingLR(optimizer, T_max=args.epochs * optimizer_steps_per_epoch)

    best_js = float("inf")
    best_mae_per_cat, best_mae, best_epoch = None, None, None

    for epoch in range(args.epochs):

        # ── train ──────────────────────────────────────────────────────────
        model.train()
        train_loss = 0.0
        optimizer.zero_grad()

        for step, batch in enumerate(tqdm(train_loader, desc=f"Epoch {epoch+1:02d}/{args.epochs}")):
            labels_b = batch.pop("labels").to(device)
            inputs   = {k: v.to(device) for k, v in batch.items()}

            with autocast:
                logits    = model(**inputs).logits
                log_probs = F.log_softmax(logits, dim=-1)
                labels_c  = labels_b.clamp(min=1e-8)
                loss      = F.kl_div(log_probs, labels_c, reduction="batchmean") / args.grad_accum

            loss.backward()
            train_loss += loss.item() * args.grad_accum

            if (step + 1) % args.grad_accum == 0 or (step + 1) == len(train_loader):
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                optimizer.step()
                scheduler.step()
                optimizer.zero_grad()

        # ── eval ───────────────────────────────────────────────────────────
        model.eval()
        all_probs, all_labels = [], []

        with torch.no_grad(), autocast:
            for batch in eval_loader:
                labels_b = batch.pop("labels").to(device)
                inputs   = {k: v.to(device) for k, v in batch.items()}

                logits = model(**inputs).logits
                probs  = F.softmax(logits.float(), dim=-1)
                all_probs.append(probs.cpu().numpy())
                all_labels.append(labels_b.cpu().numpy())

        all_probs  = np.vstack(all_probs)
        all_labels = np.vstack(all_labels)

        js_divs     = [jensenshannon(p, q) ** 2 for p, q in zip(all_probs, all_labels)]
        mean_js     = float(np.mean(js_divs))
        mae_per_cat = np.abs(all_probs - all_labels).mean(axis=0)
        mean_mae    = float(mae_per_cat.mean())

        print(
            f"Epoch {epoch + 1:02d}/{args.epochs} | "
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
            model.save_pretrained(args.out)
            tokenizer.save_pretrained(args.out)
            eval_preds_df = pd.DataFrame(all_probs, columns=CATS)
            eval_preds_df["id"] = data["id"].iloc[eval_idx].values
            eval_preds_df.to_csv(os.path.join(args.out, "eval_predictions.csv"), index=False)
            print(f"  → saved best model (js={best_js:.4f})")

    with open(os.path.join(args.out, "eval_results.json"), "w") as f:
        json.dump({
            "js_divergence": best_js,
            "mae_per_category": dict(zip(CATS, best_mae_per_cat.tolist())),
            "mae_mean": best_mae,
            "best_epoch": best_epoch,
            "categories": CATS,
            # Recorded so a checkpoint is self-describing: prediction reads max_len
            # back from here, and a run is comparable to another only if these match.
            "config": {
                "model_id":            args.model_id,
                "data":                args.data,
                "n_epochs":            args.epochs,
                "max_len":             args.max_len,
                "batch_size":          args.batch_size,
                "grad_accum":          args.grad_accum,
                "effective_batch":     args.batch_size * args.grad_accum,
                "lr":                  args.lr,
                "amp_bfloat16":        not args.no_amp,
                "grad_checkpointing":  not args.no_grad_checkpointing,
                "eval_frac":           EVAL_FRAC,
                "seed":                SEED,
            },
        }, f, indent=4)

    print(f"\nDone. Best eval JS: {best_js:.4f} (epoch {best_epoch}/{args.epochs}), MAE {best_mae:.4f}")


if __name__ == "__main__":
    main()
