"""
Predict WPQ intent distributions using fine-tuned NorBERT4-large (no obstruct).
Output: data/proportions_norbert4_no_obstruct.csv
"""

import numpy as np
import pandas as pd
import torch
import torch.nn.functional as F
from torch.utils.data import DataLoader, Dataset
from tqdm import tqdm
from transformers import AutoModelForSequenceClassification, AutoTokenizer

CATS      = ["account", "infogather", "persrep", "partyrep"]
MODEL_DIR = "data/norbert4_no_obstruct"
DATA_PATH = "data/wpqs.csv"
OUT_PATH  = "data/proportions_norbert4_no_obstruct.csv"

BATCH_SIZE = 32
MAX_LEN    = 512


class TextDataset(Dataset):
    def __init__(self, texts, tokenizer):
        self.encodings = tokenizer(
            texts,
            truncation  = True,
            padding     = "max_length",
            max_length  = MAX_LEN,
        )

    def __len__(self):
        return len(self.encodings["input_ids"])

    def __getitem__(self, idx):
        return {k: torch.tensor(v[idx]) for k, v in self.encodings.items()}


def main():
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"Device: {device}")

    tokenizer = AutoTokenizer.from_pretrained(MODEL_DIR, trust_remote_code=True)
    model = AutoModelForSequenceClassification.from_pretrained(
        MODEL_DIR, num_labels=len(CATS), trust_remote_code=True
    )
    model.to(device)
    model.eval()

    data  = pd.read_csv(DATA_PATH)
    texts = data["text"].fillna("").tolist()

    dataset = TextDataset(texts, tokenizer)
    loader  = DataLoader(dataset, batch_size=BATCH_SIZE, shuffle=False)

    all_probs = []
    with torch.no_grad():
        for batch in tqdm(loader, desc="Predicting"):
            inputs = {k: v.to(device) for k, v in batch.items()}
            logits = model(**inputs).logits
            probs  = F.softmax(logits, dim=-1)
            all_probs.append(probs.cpu().numpy())

    all_probs = np.vstack(all_probs)

    result = pd.DataFrame(all_probs, columns=CATS)
    result.insert(0, "id", data["id"].values)
    result.to_csv(OUT_PATH, index=False)

    print(f"\nPredicted {len(result)} documents → {OUT_PATH}")
    print(f"\nCategory means:")
    print(result[CATS].mean().to_string())


if __name__ == "__main__":
    main()
