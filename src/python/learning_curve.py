"""
Learning curve for the LDL model: how much does eval performance improve with
more labelled questions? Trains on nested subsets of the existing training pool
against a FIXED eval split (the same one train_norbert4_ldl.py uses), so the
only thing varying is training-set size.

Writes metrics to data/pilot/learning_curve.json. Saves no checkpoints and
touches nothing in data/norbert4_ldl/.

Run from the project root inside the nla_functions venv:
    python src/python/learning_curve.py
"""
import json, os, sys, time
import numpy as np, pandas as pd, torch, torch.nn.functional as F
from scipy.spatial.distance import jensenshannon
from torch.optim import AdamW
from torch.optim.lr_scheduler import CosineAnnealingLR
from torch.utils.data import DataLoader

sys.path.insert(0, "src/python")
from train_norbert4_ldl import (CATS, MODEL_ID, SEED, EVAL_FRAC, N_EPOCHS,
                                BATCH_SIZE, LR, SoftLabelDataset,
                                reinitialize_rope_buffers)
from transformers import AutoModelForSequenceClassification, AutoTokenizer

OUT_PATH  = "data/pilot/learning_curve.json"
SUBSETS   = [250, 500, 750, None]          # None = full training pool
DATA_PATH = "data/manual_coding/questions_soft_labels.csv"

data   = pd.read_csv(DATA_PATH)
labels = data[CATS].values.astype(np.float32)
texts  = data["text"].tolist()

# identical split to the production script
np.random.seed(SEED)
eval_idx  = np.random.choice(len(texts), size=int(EVAL_FRAC * len(texts)), replace=False)
train_idx = np.setdiff1d(np.arange(len(texts)), eval_idx)
rng = np.random.default_rng(SEED)
train_pool = rng.permutation(train_idx)          # shuffled once -> subsets are nested
print(f"eval set: {len(eval_idx)} questions (fixed)   training pool: {len(train_pool)}", flush=True)

tokenizer = AutoTokenizer.from_pretrained(MODEL_ID, trust_remote_code=True)
eval_ds     = SoftLabelDataset([texts[i] for i in eval_idx], labels[eval_idx], tokenizer)
eval_loader = DataLoader(eval_ds, batch_size=BATCH_SIZE, shuffle=False)
device = torch.device("cuda")

def evaluate(model):
    model.eval(); P, L = [], []
    with torch.no_grad():
        for b in eval_loader:
            lb = b.pop("labels").to(device)
            P.append(F.softmax(model(**{k: v.to(device) for k, v in b.items()}).logits, -1).cpu().numpy())
            L.append(lb.cpu().numpy())
    P, L = np.vstack(P), np.vstack(L)
    js  = float(np.mean([jensenshannon(p, q) ** 2 for p, q in zip(P, L)]))
    mae = np.abs(P - L).mean(axis=0)
    return js, float(mae.mean()), mae

results = []
for n in SUBSETS:
    idx = train_pool if n is None else train_pool[:n]
    n_lab = len(idx)
    print(f"\n===== training on {n_lab} questions =====", flush=True)
    t0 = time.time()

    ds = SoftLabelDataset([texts[i] for i in idx], labels[idx], tokenizer)
    loader = DataLoader(ds, batch_size=BATCH_SIZE, shuffle=True)

    model = AutoModelForSequenceClassification.from_pretrained(
        MODEL_ID, num_labels=len(CATS), trust_remote_code=True)
    reinitialize_rope_buffers(model); model.to(device)
    opt = AdamW(model.parameters(), lr=LR, weight_decay=0.01)
    sch = CosineAnnealingLR(opt, T_max=N_EPOCHS * len(loader))

    best = {"js": float("inf")}
    for ep in range(N_EPOCHS):
        model.train(); tot = 0.0
        for b in loader:
            lb = b.pop("labels").to(device)
            logits = model(**{k: v.to(device) for k, v in b.items()}).logits
            loss = F.kl_div(F.log_softmax(logits, -1), lb.clamp(min=1e-8), reduction="batchmean")
            loss.backward(); opt.step(); sch.step(); opt.zero_grad(); tot += loss.item()
        js, mae, mae_cat = evaluate(model)
        print(f"  n={n_lab} ep {ep+1:02d}/{N_EPOCHS} loss {tot/len(loader):.4f} js {js:.4f} mae {mae:.4f}", flush=True)
        if js < best["js"]:
            best = {"js": js, "mae": mae, "mae_per_cat": dict(zip(CATS, mae_cat.tolist())), "epoch": ep + 1}

    best["n_train"] = n_lab
    best["minutes"] = round((time.time() - t0) / 60, 1)
    results.append(best)
    print(f"  -> best js {best['js']:.4f} mae {best['mae']:.4f} ({best['minutes']} min)", flush=True)
    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    json.dump(results, open(OUT_PATH, "w"), indent=2)
    del model; torch.cuda.empty_cache()

print("\n===== LEARNING CURVE =====")
for r in results:
    print(f"  n={r['n_train']:>4}  js={r['js']:.4f}  mae={r['mae']:.4f}  (best epoch {r['epoch']})")
