"""
Diagnostic: find coder votes that disappear between raw coding files and the
final questions_coded_with_text.csv produced by make_train.R.

Two failure modes are detected:
  1. text_unmatched — the coder text could not be matched to any wpqs.csv entry,
     so the entire row was silently dropped (file_id became NA).
  2. category_missing — the text matched a file_id, but at least one of the
     coder's categories (main or sub) is absent from coded_with_text for that id.

Run from project root.
"""
import os
import sys
import glob
import re
import pandas as pd

NORWEGIAN_TO_ENGLISH = {
    "Ansvarliggjøring":             "account",
    "Informasjonsinnhenting":       "infogather",
    "Personlig representasjon":     "persrep",
    "Partipolitisk representasjon": "partyrep",
    "Obstruksjon":                  "obstruct",
    # Legacy label for obstruct, used in the sample1-6 coding files. Kept so the
    # existing hand-coded data still maps; new coding uses "Obstruksjon".
    "Apolitisk strategi":           "obstruct",
}


def squish(s: str) -> str:
    return re.sub(r"\s+", " ", s).strip() if isinstance(s, str) else ""


def clean_text(s: str) -> str:
    if not isinstance(s, str):
        return ""
    t = re.sub(r"<br\s*/?>", " ", s)
    t = re.sub(r"Tidligere innsendt spørsmål gjentas:", " ", t)
    t = re.sub(r"Spørsmål fra [^:]+:", " ", t)
    t = squish(t)
    t = re.sub(r"NA$", "", t)
    return squish(t)


def expand_categories(s):
    """Split a 'A//B//C' string into a list of english category names."""
    if not isinstance(s, str):
        return []
    out = []
    for p in s.split("//"):
        p = p.strip()
        if p in NORWEGIAN_TO_ENGLISH:
            out.append(NORWEGIAN_TO_ENGLISH[p])
    return out


def build_text_index(wpqs):
    """Build prefix-length-keyed dicts {prefix -> file_id}, like make_train.R."""
    indices = {}
    for n in (200, 100, 50):
        prefix_to_id = {}
        for _, row in wpqs.iterrows():
            prefix = clean_text(row["text"])[:n]
            if prefix and prefix not in prefix_to_id:
                prefix_to_id[prefix] = row["file_id"]
        indices[n] = prefix_to_id
    return indices


def match_file_id(text, indices):
    """Try matching text prefix at lengths 200, 100, 50 (same order as make_train.R)."""
    cleaned = clean_text(text)
    for n in (200, 100, 50):
        prefix = cleaned[:n]
        if prefix in indices[n]:
            return indices[n][prefix]
    return None


def main():
    wpqs = pd.read_csv("data/wpqs.csv")
    wpqs["file_id"] = wpqs["id"].astype(str) + "_" + wpqs["question_from_id"].astype(str)
    indices = build_text_index(wpqs)

    coder_files = sorted(glob.glob("data/manual_coding/sample*/*.csv"))
    raw_rows = []
    for f in coder_files:
        d = pd.read_csv(f)
        d = d[["coder", "main", "sub", "text"]]
        raw_rows.append(d)
    raw = pd.concat(raw_rows, ignore_index=True)
    raw = raw[raw["main"].notna() | raw["sub"].notna()].reset_index(drop=True)

    raw["file_id"]   = raw["text"].apply(lambda t: match_file_id(t, indices))
    raw["main_cats"] = raw["main"].apply(expand_categories)
    raw["sub_cats"]  = raw["sub"].apply(expand_categories)

    n_total       = len(raw)
    n_unmatched   = raw["file_id"].isna().sum()
    n_matched     = n_total - n_unmatched
    print(f"\n=== Text matching ===")
    print(f"raw coded rows:     {n_total}")
    print(f"matched to file_id: {n_matched} ({n_matched/n_total*100:.1f}%)")
    print(f"unmatched (dropped silently): {n_unmatched} ({n_unmatched/n_total*100:.1f}%)")

    # Per-coder breakdown of unmatched
    if n_unmatched:
        print(f"\nUnmatched rows by coder:")
        print(raw[raw["file_id"].isna()]["coder"].value_counts().to_string())

    # Show a few unmatched examples
    if n_unmatched:
        print(f"\nFirst 3 unmatched-text examples (showing first 120 chars cleaned):")
        for _, r in raw[raw["file_id"].isna()].head(3).iterrows():
            print(f"  coder={r['coder']} main={r['main']!r}")
            print(f"    cleaned text: {clean_text(r['text'])[:120]}...")

    # Check category-level dropout for matched rows
    matched = raw[raw["file_id"].notna()].copy()
    coded   = pd.read_csv("data/questions_coded_with_text.csv")
    coded_pairs = set(zip(coded["id"], coded["type"]))

    expected_pairs = set()
    for _, r in matched.iterrows():
        for cat in r["main_cats"] + r["sub_cats"]:
            expected_pairs.add((r["file_id"], cat))

    missing_pairs = expected_pairs - coded_pairs
    print(f"\n=== Category dropout (matched rows) ===")
    print(f"distinct (file_id, category) votes from raw matched data: {len(expected_pairs)}")
    print(f"present in questions_coded_with_text.csv:                 {len(expected_pairs & coded_pairs)}")
    print(f"MISSING (matched but dropped):                            {len(missing_pairs)}")

    if missing_pairs:
        # Show a few examples
        print(f"\nFirst 5 dropped (id, category) pairs:")
        for fid, cat in sorted(missing_pairs)[:5]:
            # Which coders voted this?
            voters = []
            for _, r in matched[matched["file_id"] == fid].iterrows():
                if cat in r["main_cats"]:
                    voters.append(f"{r['coder']}(main)")
                elif cat in r["sub_cats"]:
                    voters.append(f"{r['coder']}(sub)")
            text_sample = clean_text(wpqs[wpqs["file_id"] == fid]["text"].iloc[0])[:140]
            print(f"  id={fid} category={cat} voters={voters}")
            print(f"    text: {text_sample}...")

    # Concrete check: id=20020_OA case the user flagged
    print(f"\n=== Spot-check id=20020_OA (the cluster-bombs question) ===")
    print(f"Raw coder data:")
    for _, r in matched[matched["file_id"] == "20020_OA"].iterrows():
        print(f"  coder={r['coder']} main={r['main_cats']} sub={r['sub_cats']}")
    print(f"In questions_coded_with_text:")
    print(coded[coded["id"] == "20020_OA"][["type", "coded_type"]].to_string(index=False))


if __name__ == "__main__":
    main()
