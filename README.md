# Functions of Nonlegislative Activities

Paper and pipeline for *Functions of Nonlegislative Activities: Conceptualization and measurement* (Bjørkholt & Søyland).

The paper brings three theoretical strands (oversight, issue competition, and obstruction) together into one typology of what nonlegislative activities do. It then measures how the functions mix within each individual instance, using soft labels and Label Distribution Learning (LDL) on a fine-tuned NorBERT4 model. The application is every written parliamentary question (WPQ) in the Norwegian Storting since the 1996–97 session.

This README describes the design, the pipeline, and the state of the work. It deliberately reports no results, since those shift with every rerun. [Where the numbers come from](#where-the-numbers-come-from) lists the file or script that produces each one.

## Typology

| Function | Sub-type | Label | Code | Norwegian |
|---|---|---|---|---|
| Oversight | Reactive | Accountability | `account` | Ansvarliggjøring |
| | Active | Information gathering | `infogather` | Informasjonsinnhenting |
| Issue competition | Personal representation | Personal campaigning | `persrep` | Personlig representasjon |
| | Party-promotion | Partisan campaigning | `partyrep` | Partipolitisk representasjon |
| Obstruction | Cost-imposing | Response-cost imposition | `obstruct` | Obstruksjon |

A single question can serve several functions at once. Soft labels carry that into training rather than forcing one label per question, and the model predicts a distribution over the five codes for every question.

## Layout

```
question_functions.qmd     The paper (Quarto → PDF via pdflatex)
refs.bib
figures/                   Standalone TikZ figures (measurement pipeline)
tables/                    Tables for the paper
old_segments_of_text.qmd   Text cut in the 2026 revision, kept for salvage
src/r/                     Corpus, samples, soft labels, covariates, scoring, analysis
src/python/                Annotation via the Claude API, training, prediction
src/prompts/               Coding instructions sent to the annotation model
src/run_model_comparison.sh  Unattended train + predict for both model sizes
validation/                Robustness specifications and diagnostics
data/                      Corpus, annotation, labels, checkpoints, predictions
notes/  logs/  archive/  literature/   Local only (gitignored)
```

## How the measure was built

The measurement went through two rounds, and `@fig-pipeline` in the paper (`figures/measurement_pipeline.tex`) shows both.

**Round 1 (2024): hand coding.** The first codebook was built on Wiberg & Koura's list of question functions and defined each function by examples. Three research assistants and one researcher coded questions in doccano under a single-label scheme with optional sub-labels, and NorBERT4 was trained on the pooled codes. Two lessons came out of this round. First, much of the coder disagreement traced back to the scheme itself, which left multifunctionality implicit. Second, the model's learning curve flattened out.

**Round 2 (2026): LLM annotation.** The revised codebook is the annotation prompt (`src/prompts/function_coding_prompt.md`), and it makes multifunctionality explicit. A pilot compared annotator models and prompt versions on a random subset of the hand-coded questions. Claude Opus 5 then annotated a fresh random sample of the corpus five times per question. The five draws are pooled into soft labels, NorBERT4 is trained on those labels, and the trained model predicts every question in the corpus.

The hand coding is now used only as a development and validation reference, not as training labels, for four reasons:
- It is not a random draw of the corpus. It is roughly flat across sessions while question volume grew steeply, so the most recent sessions are nearly absent.
- Three of its batches were targeted keyword hunts.
- Most of its questions were seen by only one coder.
- It predates the current version of the framework.

## Pipeline

### 1. Corpus: `src/r/scrape_all_wpqs.R`, `src/r/structure_wpq.R`

These download every WPQ from the Stortinget API and assemble one corpus with concatenated text and a composite `file_id` (`{id}_{question_from_id}`). Output: `data/wpqs.csv`.

**`wpqs.csv` is a frozen source, not a derived file.** The API is live: the corpus grows and IDs have been realigned, so re-scraping gives a different file and changes every downstream number. Do not regenerate it.

### 2. Annotation sample: `src/r/draw_annotation_sample.R`

Draws a simple random sample of the corpus. The text is normalised the way the training text is normalised (`<br/>` stripped, whitespace squished), so the annotator sees what the model will see. Output: `data/annotation/annotation_sample.jsonl`.

### 3. Annotation: `src/python/annotate_batch.py`

Sends each question to Claude Opus 5 with the coding instructions. Each draw presents the category descriptions in a rotated order, because models over-select whichever option is listed first. The rotations come from a small fixed set so that prompt caching still works.

```bash
python src/python/annotate_batch.py submit \
    --input  data/annotation/annotation_sample.jsonl \
    --output data/annotation/annotations_opus5_draw0.jsonl \
    --draws 1 --draw-start 0 --cache-ttl 1h
python src/python/annotate_batch.py fetch --output data/annotation/annotations_opus5_draw0.jsonl
```

Repeat with `--draw-start 1` through `4`. `submit --dry-run` validates the requests and prices them from live token counts without sending anything. A real submit refuses to run if a batch record already exists for that output path. `src/python/annotate_with_claude.py` does the same synchronously, which is useful for small tests.

`data/annotation/prompt_used_for_draws.md` is a snapshot of the prompt the main run used. If `src/prompts/function_coding_prompt.md` changes, the snapshot still records what the existing draws saw.

Output: `data/annotation/annotations_opus5_draw{0..4}.jsonl`

### 4. Soft labels: `src/r/build_llm_soft_labels.R`

Pools the draws into one distribution per question. A `main` code counts 1.0 and each `sub` code 0.4; these are summed across draws and normalised within each question. Repeated draws play the role that multiple coders play in hand coding: agreement concentrates the mass, disagreement spreads it. The script pools one model's draws only, so the Sonnet comparison draw is never mixed in.

Output: `data/annotation/questions_soft_labels_llm.csv`

### 5. Training: `src/python/train_norbert4_ldl.py`

Uses KL-divergence loss against the soft-label distributions, holds out a fixed evaluation split, and keeps the checkpoint with the best Jensen-Shannon divergence. Defaults are set at the top of the script, and every run records its settings under `config` in `eval_results.json`.

```bash
python src/python/train_norbert4_ldl.py \
    --data data/annotation/questions_soft_labels_llm.csv \
    --out  data/norbert4_ldl_llm
```

`--model xlarge` swaps in `ltg/norbert4-xlarge`. Both sizes go through one script, so a comparison differs only in the model.

### 6. Prediction: `src/python/predict_norbert4_ldl.py`

Applies a checkpoint to the whole corpus. It reads `max_len` back from the checkpoint's `eval_results.json`, so prediction cannot truncate text at a different length than training did.

```bash
python src/python/predict_norbert4_ldl.py \
    --model-dir data/norbert4_ldl_llm \
    --data data/wpqs.csv \
    --out  data/proportions_norbert4_ldl_llm.csv
```

`src/run_model_comparison.sh` runs steps 5 and 6 for both sizes unattended. It archives the previous predictions before overwriting them and logs to `logs/`.

### 7. Covariates: `src/r/build_mp_covariates.R`, `src/r/build_lameduck_bridge.R`

`build_mp_covariates.R` joins each question to its asker and to the cabinet in office on the day it was sent. Output: `data/mp/question_covariates.csv`.

`build_lameduck_bridge.R` links the Fiva & Nedregård (2023) nomination data to Storting MP identifiers. Their replication file keys on names, so the bridge matches normalised names within each parliamentary period and records the match type; a few rows need a documented manual crosswalk. Output: `data/lameduck/mp_name_bridge.csv`.

`build_representative_parties.R` fetches every period's representative list, deputies included, so that the party of the minister a question was addressed to can be looked up. Output: `data/mp/representatives_by_period.csv`. Like `wpqs.csv`, it is a frozen source, because the API is live.

### 8. Analysis: `src/r/analyse_function_predictions.R`

```bash
Rscript src/r/analyse_function_predictions.R data/proportions_norbert4_ldl_llm.csv
```

Runs three tests on any predictions file, each at three levels: the top-level function, the sub-type share within a function, and the five raw categories.
- **Government status.** With MP fixed effects, does the same legislator shift between accountability and information gathering when their party enters cabinet?
- **Election cycle.** Does issue competition rise as an election approaches? This uses sitting months only and controls for the calendar month.
- **Lame duck.** Following Fiva & Nedregård's design, do MPs who lose a renomination contest reduce issue competition after the nomination meeting? The script reports randomisation inference stratified on post-meeting exposure, a pre-trend check, and an event study.

## Where the numbers come from

| Number | Source |
|---|---|
| Held-out JS and MAE, best epoch, training settings | `data/norbert4*_ldl_llm/eval_results.json` |
| Training log for both model sizes | `logs/model_comparison_*.log` |
| Soft-label marginals | `data/annotation/questions_soft_labels_llm.csv` |
| Corpus-level function shares | `data/proportions_norbert4*_ldl_llm.csv` |
| Hypothesis tests | `src/r/analyse_function_predictions.R` |
| Soft shares vs single labels vs counts | `validation/compare_soft_argmax_count.R` |
| Multifunctionality (entropy) in the lame-duck design | `validation/lameduck_multifunctionality.R` |
| Partner vs own minister in coalition cabinets | `validation/coalition_partner_questions.R` |
| Annotator pilot (model comparison) | `Rscript src/r/score_annotation_pilot.R data/pilot/annotations_*.jsonl` |
| Model–coder agreement | `src/r/score_human_llm_agreement.R` |
| Round 1 learning curve | `data/pilot/learning_curve.json` |
| Function shares by party | `src/r/make_table_party_distribution.R` → `tables/party_distribution.tex` |
| Annotation cost | `projected_cost_usd` in each `*.batch.json` |

## Validation

| Check | Script | State |
|---|---|---|
| Annotator pilot: models and prompt versions | `draw_annotation_pilot_sample.R`, `annotate_with_claude.py`, `score_annotation_pilot.R` | Done |
| Party prefix in the pilot text | `validation/pilot_party_prefix_split.R` | Done |
| Model–coder agreement on every hand-coded question | `draw_human_coded_sample.R`, `annotate_batch.py`, `score_human_llm_agreement.R` | Done; scoring bug below |
| Model size, large vs xlarge | `src/run_model_comparison.sh` | Done; which size is primary is undecided |
| Hypothesis tests (construct validity) | `analyse_function_predictions.R` | Done |
| Does the measure change the answer? Soft shares, single labels (argmax), and question counts on the same designs | `validation/compare_soft_argmax_count.R` | Done; the count panels treat months when an MP was not sitting as zero questions |
| Multifunctionality as the outcome in the lame-duck design, against a uniform-tilt benchmark | `validation/lameduck_multifunctionality.R` | Done |
| Coalition monitoring: cabinet type, and questions to partner vs own ministers | `validation/coalition_partner_questions.R` | Done; the cabinet-type split has too few single-party questions to test |
| Learning curve on the LLM labels | `src/python/learning_curve.py` | Open; so far run on the human labels only |
| Four-category model without `obstruct` | `validation/*_no_obstruct.py` | Not run; the scripts are stale (see below) |
| Vocabulary behind each category | `validation/axis_decomposition.R` | Diagnostic only; reads files from the `question_gender` project |
| Fresh blind double-coding under the current codebook | none | Not started, but already in `@fig-pipeline` |
| Alternative soft-label weightings | none | Not started |

The learning curve on the LLM labels is the clean answer to "why this sample size?". The Round 1 curve cannot tell model saturation apart from a label-noise floor.

## Known issues and traps

- **`make_train.R` is marked `NEEDS REVIEW`.**
  - Its `sample[1-5]` filter excludes the `sample6` recode, while it still reads `coded_partisan_campaign.rds`, which that recode was meant to replace.
  - Its final `select()` drops the `coder` column.
- **`score_human_llm_agreement.R` sorts questions into agreement groups by counting main-label rows instead of distinct coders.** As a result, a single coder who wrote two main labels counts as "coders split". Fixing it requires `make_train.R` to keep `coder`.
- **`data/manual_coding.csv` is a legacy file** whose IDs have collapsed onto one value. Never compute coder-level reliability from it; use the `sample*/` files.
- **The pilot text is not the production text.** About half of the pilot questions carry a "Spørsmål fra [party]:" prefix, because RA sample 4 was exported with party shown. The production sample carries no prefix, and training and prediction strip it.
- **The `validation/*_no_obstruct.py` scripts predate the current pipeline.** They train on the human soft labels, use a shorter `MAX_LEN`, and lack the rope-buffer fix below. Port them onto `train_norbert4_ldl.py` before running them.
- **Stortinget API.** Parliamentary periods ending before 2000 take a two-digit end year (`1993-97`).
- **Nikolai Astrup's `mp_id` is the literal string `"NA"`.** `read_csv()` turns it into a missing value unless the file is read with `na = ""`, and dplyr joins then match missing to missing without warning. `build_mp_covariates.R` and `make_table_party_distribution.R` still use the default. The first gets Astrup right only because both of its inputs lose his ID the same way and the join pairs them back up; the second uses party only, so it is unaffected.
- **Claude 5 models reject `temperature`.** Variation across draws comes from sampling and prompt rotation.

## Model notes

`ltg/norbert4-large` is the default and `ltg/norbert4-xlarge` the comparison. Both require `trust_remote_code=True` and both need the rope fix below.

**Rope-buffer bug.** NorBERT4's rotary embeddings register their cos/sin/inv_freq tables as non-persistent buffers computed in `__init__`. The empty-init load path in `from_pretrained` never runs that `__init__`, so the buffers arrive as uninitialised memory: finite garbage rather than NaN. The first forward pass then returns NaN logits. Every train and predict script calls `reinitialize_rope_buffers(model)` immediately after `from_pretrained`. Keep it. (Verified on `transformers` 5.9.0 / `torch` 2.6.0 against model revision `49475ca`; it affects both sizes.)

**FlashAttention.** It is optional; the model falls back to a non-flash path when flash-attn is absent. Once installed, both sizes take the flash path, which requires CUDA tensors, and running on CPU fails in the Triton rotary kernel. The reason to install it anyway is xlarge: its bf16 fallback path overflows on an RTX 3090. Use a prebuilt wheel matching torch 2.6 + cu12 + cxx11abiFALSE + cp312:

```bash
pip install "https://github.com/Dao-AILab/flash-attention/releases/download/v2.7.4.post1/flash_attn-2.7.4.post1+cu12torch2.6cxx11abiFALSE-cp312-cp312-linux_x86_64.whl"
```

## Data and sharing

| Path | Contents | In git |
|---|---|:-:|
| `data/wpqs.csv` | Full corpus with text and metadata | No |
| `data/annotation/` | Annotation sample, five Opus draws, pooled soft labels, prompt snapshot | Yes |
| `data/annotation/annotations_opus5_humancoded.jsonl`, `…sonnet5…` | Agreement run and the one-off Sonnet draw | No |
| `data/pilot/` | Annotator pilot, prompt versions, Round 1 learning curve | Yes |
| `data/manual_coding/` | Round 1 hand coding (`sample*/` CSVs) | Yes |
| `data/questions_soft_labels.csv` | Soft labels from the hand coding (`make_train.R` → `make_soft_labels.R`) | Yes |
| `data/mp/` | MP attributes, cabinets, per-question covariates, every representative's party by period | Yes |
| `data/lameduck/` | Fiva & Nedregård data and the name → `mp_id` bridge | Yes |
| `data/norbert4_ldl_llm/`, `data/norbert4xl_ldl_llm/` | Fine-tuned checkpoints | No |
| `data/proportions_norbert4*_ldl_llm.csv` | Predicted distributions for the whole corpus | No |
| `data/archive/` | Superseded predictions and annotation runs | No |

What a collaborator needs beyond a clone depends on the task:
- **Rerunning the analysis:** the predictions files, plus `data/wpqs.csv` for `validation/coalition_partner_questions.R`, which needs the minister each question was addressed to.
- **Retraining or predicting:** `data/wpqs.csv`.
- **Bit-identical predictions without a GPU rerun:** the checkpoint, because GPU nondeterminism can shift results slightly even with a fixed seed.

`data/session_questions/` and `data/single_questions/` are raw scrape intermediates that only feed `wpqs.csv`.

## Running

R runs from the project root. Python runs from the project root inside the `nla_functions` virtualenv:

```bash
source ~/.virtualenvs/nla_functions/bin/activate
quarto render question_functions.qmd
```

The pipeline figure is compiled separately: `cd figures && pdflatex measurement_pipeline.tex`.

**Only Martin edits `question_functions.qmd` directly.**

## Manuscript

Target: APSR, then AJPS, then EJPR.

### Core argument

The paper intervenes in one of the longest-standing empirical literatures in political science: nonlegislative activities, from McCubbins & Schwartz (1984) through Ogul, Aberbach, Wiberg, and decades of PQ research. That literature picks a theoretical lane (oversight, representation, or obstruction) and tests volume correlates within it, implicitly assuming that one function dominates. But volume says nothing about function, and single-label classification builds the same assumption into the method.

Three contributions:

1. **Scope criterion.** An operational, output-anchored procedure for sorting activities into legislative and nonlegislative (`@fig-lanla`, appendix `@tbl-criterion-applied`), so the framework's domain is defined rather than assumed.
2. **Framework.** One classification scheme that synthesises the three siloed strands, showing that the functions coexist within individual questions.
3. **Measurement.** LDL encodes the theoretical claim directly: simultaneous functions are captured by a distribution rather than lost to a forced single label.

Norway is the proof of concept, not the scope of the contribution. A single case is a strength here, because cross-country institutional variation confounds the validation of a new measure. Generalisation comes from others applying the framework to their own cases: any language with a BERT model, any institution with text.

### Literature positioning

- No direct competitor exists for multi-function classification of parliamentary questions.
- Maricut-Akbik (2021, EJPR) is closest: a Q&A framework for oversight effectiveness, but with a different unit of analysis (question–answer pairs) and a different goal (effectiveness, not function).
- Harmening (2026) is the nearest multifunctionality argument, but operationalises it at the MP level through question tone, not at the level of individual instances.
- Geys & Mause (2016) and Fiva & Nedregård (2023) study lame-duck effects on parliamentary behaviour by *counting* activities. What a distributional measure adds is how the function mix changes.
- LDL has not been used in political science text classification (in computer science: emotion detection, age estimation).
- Existing BERT-based PQ work classifies by *topic* (e.g. Abercrombie & Batista-Navarro 2020), not by *function*.
- Keep the assumed-dominance critique front and centre: each strand does not *claim* dominance, it *assumes* it by testing only one function.

### Section status

**Abstract.** Commented out, to be rewritten once the rest is done. The old draft claimed election-cycle timing that the election-cycle test does not support, and it did not mention LLM annotation.

**§1 Introduction.** Drafted through the contribution paragraphs. The findings, implications, and roadmap paragraphs are placeholders, and the methods paragraph still describes "soft-label manual coding".

**§2 Typology.** Substantially complete. Still open:
- Whether to engage Mansbridge's representation types.
- The fixme on Storting decentralisation in the oversight subsection.
- Two forward references that §3 has to deliver on: how the personal-versus-party boundary is weighted, and how obstruction is measured.
- The oversight subsection places coalition-partner monitoring under active oversight (information gathering). `validation/coalition_partner_questions.R` points to accountability instead, so the placement needs revisiting.

**§3 Measurement.** Has an opening paragraph, the pipeline figure, a notes callout, and stubs with literature in comments. It needs:
- Why single-label coding fails for multifunctional activities.
- The Round 1 → Round 2 story.
- The soft-label construction, and how LDL trains against the full distribution.
- Why JS and MAE rather than accuracy.
- The model–coder agreement argument: disagreement tracks multifunctionality rather than noise.

**§4 Application.** Empty. It needs the corpus, the annotation procedure, the model setup, and face validity (the top-scoring questions in each category).

**§5 Analysis.** Headings exist for government status and lame duck; the election-cycle test has no heading yet. The soft/argmax/count comparison is the test the introduction promises (l. 93), and the partner-versus-own comparison reframes the government-status finding. It also needs distribution figures. `tables/party_distribution.tex` exists but is not yet included.

**§6 Discussion.** Empty; notes sit in a comment. It should cover expectations for other institutional designs, Norway as a validation case, and what changes when the single-function assumption is dropped.

**Appendix.** The criterion table is done. The classification scheme (`@tbl-classificationscheme`) is inherited from Wiberg & Koura and phrased as *purposes* ("create personal publicity"), while §2 defines functions independently of intent. It needs either a rewrite as functions or framing as the Round 1 codebook.

**Cleanup.**
- Keywords are still placeholders.
- §3 refers to "Appendix XX".
- The footnotes `[^motions]` and `[^doccano]` are defined but never referenced.
- `fixme` and `[TBD!]` markers remain.

## Language

The corpus is Norwegian throughout, and the category labels in the coding instructions are Norwegian. The paper is in English.
