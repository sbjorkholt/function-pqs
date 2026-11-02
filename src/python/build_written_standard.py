"""
Written standard (Bokmål or Nynorsk) of every question, as a covariate.

Nothing upstream separates the two standards: both go through the same LLM
prompt, the same NorBERT model and the same predictions. This records which
standard each question is written in, so analyses can check whether the measure
behaves the same in both.

Classification is langid.py (Lui & Baldwin 2012) with its pretrained model,
on the text normalised exactly as the training text is (draw_annotation_sample.R).
Two results are kept:
  - a forced choice between nb and nn, with the probability of Nynorsk, which is
    the column to use. Keep p_nynorsk rather than the label if you want your own
    cut-off.
  - langid's open-set label over all its languages. It mostly says `no`
    (generic Norwegian, learned largely from Bokmål), so it is kept as raw output
    rather than used.

Only questions in the frozen corpus are written (the ids in
data/mp/question_covariates.csv), so a newer scrape passed as --corpus adds no
questions the pipeline never saw.

    pip install langid
    python src/python/build_written_standard.py --corpus data/wpqs.csv

Output: data/mp/question_written_standard.csv
  id, qid, question_from_id, n_chars, written_standard (nb/nn), p_nynorsk,
  langid_open, langid_open_p
Read it with na = "": Nikolai Astrup's question_from_id is the literal string "NA".
"""

import argparse
import csv
import re
import sys

from langid.langid import LanguageIdentifier, model

CORPUS_PATH     = "data/wpqs.csv"
COVARIATES_PATH = "data/mp/question_covariates.csv"
OUT_PATH        = "data/mp/question_written_standard.csv"
FIELDS = ["id", "qid", "question_from_id", "n_chars", "written_standard", "p_nynorsk",
          "langid_open", "langid_open_p"]


def normalize_text(x):
    """Mirrors normalize_text() in the R scripts, so langid sees the training text."""
    x = re.sub(r"<br\s*/?>", " ", x)
    x = x.replace("Tidligere innsendt spørsmål gjentas:", " ")
    x = re.sub(r"Spørsmål fra [^:]+:", " ", x)
    x = re.sub(r"\s+", " ", x).strip()
    x = re.sub(r"NA$", "", x)
    return re.sub(r"\s+", " ", x).strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--corpus", default=CORPUS_PATH)
    parser.add_argument("--out", default=OUT_PATH)
    args = parser.parse_args()
    csv.field_size_limit(sys.maxsize)

    # csv, not pandas: keeps the literal "NA" in Astrup's id rather than reading it as missing
    frozen = {row["id"] for row in csv.DictReader(open(COVARIATES_PATH, encoding="utf-8"))}

    open_set = LanguageIdentifier.from_modelstring(model, norm_probs=True)
    binary   = LanguageIdentifier.from_modelstring(model, norm_probs=True)
    binary.set_languages(["nb", "nn"])

    written = skipped = no_text = 0
    with open(args.out, "w", encoding="utf-8", newline="") as out:
        writer = csv.DictWriter(out, fieldnames=FIELDS)
        writer.writeheader()
        for row in csv.DictReader(open(args.corpus, encoding="utf-8")):
            if row["id"] not in frozen:
                skipped += 1
                continue
            text = normalize_text(row["text"]) if row["text"] not in ("", "NA") else ""
            record = {"id": row["id"], "qid": f"{row['id']}_{row['question_from_id']}",
                      "question_from_id": row["question_from_id"], "n_chars": len(text)}
            if text:
                label, p = binary.classify(text)
                open_label, open_p = open_set.classify(text)
                record.update(written_standard=label,
                              p_nynorsk=round(p if label == "nn" else 1 - p, 6),
                              langid_open=open_label, langid_open_p=round(open_p, 6))
            else:
                no_text += 1
            writer.writerow(record)
            written += 1

    print(f"{written} questions -> {args.out} ({no_text} without text left unlabelled)")
    if skipped:
        print(f"{skipped} rows in {args.corpus} are not in the frozen corpus and were skipped")
    if written != len(frozen):
        print(f"WARNING: {len(frozen) - written} frozen-corpus questions are missing from {args.corpus}")


if __name__ == "__main__":
    main()
