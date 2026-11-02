# Function annotations

`function_annotations.jsonl` holds every annotation of the functions of a written question, from the first rounds of RA hand coding to the blind cross-coding, human and LLM alike. It is built by `src/r/build_annotation_dataset.R` from the raw files listed under each round below, and it can be rebuilt from them at any time. Run `python src/python/doccano_crosscoding.py pull` first if the cross-coding has changed.

Nothing is filtered, deduplicated or weighted. Rows that the training pipeline drops (sample6, failed LLM calls, double mains, repeated codings of the same question) are kept as they are, so every selection is made explicitly by whoever uses the file.

## Format

JSON Lines with one line per question (3,120 questions, 13,272 annotations). Each line holds the question and an array of its annotations.

```r
library(tidyverse)
library(jsonlite)
annotations <- stream_in(file("data/function_annotations.jsonl")) |>
  as_tibble() |>
  unnest(annotations)          # one row per annotation; main and sub are list-columns
```

```python
import json, pandas as pd
rows = [json.loads(line) for line in open("data/function_annotations.jsonl", encoding="utf-8")]
annotations = pd.json_normalize(rows, "annotations", ["qid", "text"])
```

## Question fields

| field | content |
|-------|---------|
| `qid` | Composite question id, `<id>_<question_from_id>` as in `data/wpqs.csv`. `null` when the text could not be matched to a question (see `qid_match`). |
| `text` | The question text as in the corpus, normalized as in `make_train.R` (the text NorBERT is trained on). For unmatched questions, the normalized text the annotator saw. |
| `annotations` | Array of annotations, fields below. |

## Annotation fields

| field | content |
|-------|---------|
| `annotation_id` | `<source file without data/ and extension>:<source_row>`. Unique. |
| `round` | Coding round, see below. |
| `annotator` | doccano/file username for humans, model id for LLMs (`claude` for the baseline, `unknown` where no model was recorded). |
| `annotator_type` | `research_assistant`, `researcher` (martigso, solvebjo) or `llm`. |
| `model` | Model id as recorded in the source, LLM rounds only. |
| `prompt` | Prompt file, where known (`llm_main` only). |
| `draw` | Draw number for repeated LLM annotation of the same question. |
| `main` | Array of main functions as category codes: `account`, `infogather`, `persrep`, `partyrep`, `obstruct`. Usually one; two in some early hand coding; empty for failed LLM calls and two sample4 rows coded with a sub only. |
| `sub` | Array of sub functions, same codes. |
| `main_raw`, `sub_raw` | The labels exactly as written in the source, with `//` between multiple labels. Hand coding and cross-coding only; the LLM output is already in codes. |
| `error` | Error recorded by the annotation script for an LLM call. |
| `coded_at` | When the annotation was made: the time the question was ticked done in doccano (`crosscoding`), or the batch submission time (`llm_main`). ISO 8601, UTC. Not recorded for the other rounds. |
| `batch_id` | Anthropic message batch id (`llm_main`). |
| `position` | Order of the question in the annotator's file or doccano project. |
| `source_file`, `source_row` | Raw file and row (data rows and JSONL lines count from 1) the annotation comes from. The exact text the annotator saw is there. |
| `source_id` | The question id as given in the source file. Legacy or broken in most hand-coded files, pilot ids (`q001`) in the pilot rounds, `rowkey` in the cross-coding. |
| `qid_match` | How `qid` was found: `given` (the source carries the current qid), `text_200`, `text_100` or `text_50` (matched on the first 200, 100 or 50 characters of the normalized text, as in `make_train.R`), or `unmatched`. |

## Rounds

| round | annotations | questions | annotators | source and selection |
|-------|------------:|----------:|------------|----------------------|
| `sample1` | 187 | 187 | beatesba | `data/manual_coding/sample1/`. Ad hoc sample. |
| `sample2` | 200 | 200 | ingrkjoh | `data/manual_coding/sample2/`. Ad hoc sample. |
| `sample3` | 187 | 187 | sophiesk | `data/manual_coding/sample3/`. Ad hoc sample. |
| `sample4` | 796 | 453 | beatesba, ingrkjoh, sophiesk, martigso | `data/manual_coding/sample4/`. Ad hoc sample coded by several coders. |
| `sample5` | 44 | 44 | martigso | `data/manual_coding/sample5/`. Hunt selected on obstruction and party cues. |
| `sample6` | 75 | 75 | martigso | `data/manual_coding/sample6/`. Hunt selected by a party-name regex. Not used in `make_train.R`. |
| `partisan_campaign` | 121 | 120 | solvebjo | `data/manual_coding/coded_partisan_campaign.rds`. Targeted coding of partisan campaigning; every row is `partisan_campaigning = 1` and is coded `partyrep` main, as in `make_train.R`. One question appears twice. |
| `persrep_top` | 59 | 59 | martigso | `data/manual_coding/persrep_top.csv`, the coded rows only. Hunt selected by place-name matching. The file writes `main/sub`. |
| `llm_baseline` | 100 | 100 | claude | `data/pilot/baseline_claude_coding.csv`. An early Claude coding; model and prompt not recorded. Its ids are legacy ids, so 96 questions are matched only when `data/wpqs.csv` is present at build time. |
| `llm_pilot` | 900 | 100 | claude-opus-4-6, claude-opus-5, claude-sonnet-5 | `data/pilot/annotations_claude-*.jsonl`. Three draws per model on the 100 pilot questions, drawn at random from the hand-coded sample1-4 (`draw_annotation_pilot_sample.R`). Seven draws have no main, three of them with an API error. |
| `llm_prompt_v4` | 300 | 100 | unknown | `data/pilot/prompt_iterations/v4_theory_rewrite_sonnet.jsonl`. Three draws on the pilot questions with prompt iteration v4. No model id was recorded; the file name points to Sonnet. Iterations v1-v3 hold no labels and are not included. |
| `llm_main` | 10,000 | 2,000 | claude-opus-5 | `data/annotation/annotations_opus5_draw[0-4].jsonl`. Five draws on a simple random sample of 2,000 questions (`draw_annotation_sample.R`), with the prompt in `data/annotation/prompt_used_for_draws.md`. The NorBERT soft labels are built from these (`build_llm_soft_labels.R`). |
| `crosscoding` | 303 | 200 | martigso (200), solvebjo (103) | `data/crosscoding/crosscoding_labels.csv`. Blind cross-coding in doccano of the 200 questions held out from NorBERT training, with the codebook in `data/crosscoding/codebook.md`. |

1,266 questions have at least one human annotation, and 339 of them also have LLM annotations.

## Notes

- The hand coding in sample1-6, `partisan_campaign` and `persrep_top` predates the current version of the framework. The legacy label "Apolitisk strategi" is coded `obstruct`, and the raw label is kept in `main_raw`/`sub_raw`.
- The hand-coded files' own ids cannot be used as keys (all of sample4 shares one id), so their questions are matched on text. All hand-coded rows match. The 100- and 50-character matches were checked against the full texts (at least 98% similar over the first 400 characters).
- The LLM rounds code in English category codes directly. The human rounds use the Norwegian labels, mapped as follows: Ansvarliggjøring = `account`, Informasjonsinnhenting = `infogather`, Personlig representasjon = `persrep`, Partipolitisk representasjon = `partyrep`, Obstruksjon (or Apolitisk strategi) = `obstruct`.
