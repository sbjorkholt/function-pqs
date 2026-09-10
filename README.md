# Functions of Nonlegislative Activities

Paper and pipeline for *Functions of Nonlegislative Activities: Conceptualization and measurement* (Bjørkholt & Søyland).

The paper unifies three theoretical strands — oversight, issue competition, and obstruction — into a single typology for nonlegislative activities, and measures the multifunctionality of individual instances through soft labels plus Label Distribution Learning (LDL) on a fine-tuned NorBERT4 model. The application is written parliamentary questions (WPQs) in the Norwegian Storting, 1996-97 through 2024-2025.

Everything lives here: manuscript, pipeline, annotation, model code, predictions, and analysis covariates.

## Typology

| Top-level function | Sub-type | Label | Code | Norwegian |
|---|---|---|---|---|
| Oversight | Reactive | Accountability | `account` | Ansvarliggjøring |
| | Active | Information gathering | `infogather` | Informasjonsinnhenting |
| Issue competition | Personal representation | Personal campaigning | `persrep` | Personlig representasjon |
| | Party-promotion | Partisan campaigning | `partyrep` | Partipolitisk representasjon |
| Obstruction | Cost-imposing | Response-cost imposition | `obstruct` | Obstruksjon |

A single question can serve several functions at once. The soft-label representation carries that into training rather than forcing one label per instance.

## Current state

All 47,295 WPQs have predicted function distributions in `data/proportions_norbert4_ldl_llm.csv`.

| Category | Corpus mean | Argmax count | Eval MAE |
|---|:-:|:-:|:-:|
| `account` | 0.301 | 17,805 | 0.104 |
| `infogather` | 0.316 | 14,218 | 0.105 |
| `persrep` | 0.189 | 9,464 | 0.077 |
| `partyrep` | 0.176 | 5,427 | 0.086 |
| `obstruct` | 0.018 | 381 | 0.022 |

Held-out evaluation: **JS divergence 0.0496, mean MAE 0.0789** on 200 questions. Mean multifunctionality (normalised entropy over the five categories) is 0.604.

The measurement is built; the manuscript's analysis sections are the remaining work.

## Layout

```
question_functions.qmd     The paper (Quarto → PDF via pdflatex/natbib)
refs.bib
old_segments_of_text.qmd   Text cut in the 2026 revision, kept for salvage
README.md                  This file
src/r/                     Scraping, corpus building, annotation samples, covariates
src/python/                Annotation via the Claude API, model training, prediction
src/prompts/               Coding instructions sent to the annotation model
validation/                Robustness specifications and diagnostics
data/                      Corpus, annotation, labels, checkpoints, predictions
data/archive/              Superseded outputs, kept for provenance
tables/  plots/            Output used by the paper
notes/  archive/           Earlier notes and superseded versions
```

Large files under `data/` are gitignored — see [Sharing](#sharing).

## Pipeline

### 1. Build the corpus — `src/r/scrape_all_wpqs.R`, `src/r/structure_wpq.R`

Downloads every WPQ from the Stortinget API and assembles them into one corpus with concatenated text and a composite `file_id` (`{id}_{question_from_id}`).

Output: `data/wpqs.csv` — 47,295 questions

**`wpqs.csv` is a frozen source, not a derived artifact.** It is nominally regenerable, but the Stortinget API is live: the corpus grows and IDs have been realigned, so re-scraping yields a different file and changes every downstream number. Do not regenerate it.

### 2. Draw the annotation sample — `src/r/draw_annotation_sample.R`

A simple random sample of the corpus, with text normalised the way training text is normalised (`<br/>` stripped, whitespace squished).

Output: `data/annotation/annotation_sample.jsonl` — 2,000 questions

The draw is proportional to the corpus on both party (largest deviation 1.3pp) and session (all 29 represented).

### 3. Annotate — `src/python/annotate_batch.py`

Sends each question to Claude Opus 5 with the coding instructions in `src/prompts/function_coding_prompt.md`, five times per question. Each draw uses a different ordering of the category descriptions, since models over-select whichever option is listed first.

```bash
python src/python/annotate_batch.py submit \
    --input  data/annotation/annotation_sample.jsonl \
    --output data/annotation/annotations_opus5_draw0.jsonl \
    --draws 1 --draw-start 0 --cache-ttl 1h
python src/python/annotate_batch.py fetch --output data/annotation/annotations_opus5_draw0.jsonl
```

`submit --dry-run` validates the request set and prices it from live token counts without sending anything; a real submit refuses to run if a batch record already exists for that output path. Repeat with `--draw-start 1` through `4`. Roughly $10 per draw over the Batch API.

`src/python/annotate_with_claude.py` does the same synchronously — faster, twice the price, useful for small tests.

Output: `data/annotation/annotations_opus5_draw{0..4}.jsonl`

### 4. Build soft labels — `src/r/build_llm_soft_labels.R`

Pools the five draws into one distribution per question: a `main` code counts 1.0 and each `sub` code 0.4, summed across draws and normalised within question. Repeated draws play the role multiple coders play in hand coding — agreement concentrates mass, disagreement spreads it.

Output: `data/annotation/questions_soft_labels_llm.csv` — 2,000 questions

| Category | Label marginal |
|---|:-:|
| `account` | 0.294 |
| `infogather` | 0.313 |
| `persrep` | 0.183 |
| `partyrep` | 0.184 |
| `obstruct` | 0.025 |

### 5. Train — `src/python/train_norbert4_ldl.py`

AdamW with cosine annealing, KL-divergence loss against the soft-label distributions, evaluated on a held-out 10% by Jensen-Shannon divergence and per-category MAE. Saves the best-by-JS checkpoint. `SEED=382132`.

```bash
python src/python/train_norbert4_ldl.py \
    --data data/annotation/questions_soft_labels_llm.csv \
    --out  data/norbert4_ldl_llm
```

Defaults: 20 epochs, batch 16, lr 1e-5, `MAX_LEN=1024`, bf16 autocast and gradient checkpointing. About 20 minutes for `large` on a 24 GB GPU.

`--model xlarge` swaps in `ltg/norbert4-xlarge` (~1.9B params) as a robustness comparison. One script covers both sizes so that the comparison differs only in the model; every run records its settings under `config` in `eval_results.json`, and prediction reads `max_len` back from there.

```bash
python src/python/train_norbert4_ldl.py --model xlarge \
    --data data/annotation/questions_soft_labels_llm.csv \
    --out  data/norbert4xl_ldl_llm
```

### 6. Predict — `src/python/predict_norbert4_ldl.py`

Applies the trained model to every question in the corpus.

```bash
python src/python/predict_norbert4_ldl.py \
    --model-dir data/norbert4_ldl_llm \
    --data data/wpqs.csv \
    --out  data/proportions_norbert4_ldl_llm.csv
```

Prediction normalises text and uses `MAX_LEN=1024`, matching training on both counts.

### 7. Build analysis covariates — `src/r/build_mp_covariates.R`, `src/r/build_lameduck_bridge.R`

`build_mp_covariates.R` joins each question to its asker and to the cabinet in office on the day it was sent, producing gender, age, government status, cabinet type, months to the next election, and a continued-service indicator.

Output: `data/mp/question_covariates.csv` — one row per question

`build_lameduck_bridge.R` links the Fiva & Nedregård (2023) nomination data to Storting MP identifiers. Their replication file keys on names rather than IDs, so the bridge fetches the official representative lists and matches on a normalised name within period. All 1,004 MP-election rows resolve; 18 need a documented manual crosswalk.

Output: `data/lameduck/mp_name_bridge.csv`

Two traps worth knowing if you touch this: parliamentary periods ending before 2000 take a two-digit end year in the API (`1993-97`, not `1993-1997`), and one representative's `mp_id` is the literal string `"NA"`, so these files must be read with `na = ""` or R turns a real identifier into a missing value.

## Findings so far

**Government status shifts the composition of oversight.** Within legislator, comparing the same MP when their party is in cabinet against when it is not (253 MPs, 25,355 questions): `account` falls 0.080 (SE 0.006) and `infogather` rises 0.041 (SE 0.006). Written questions are overwhelmingly an opposition instrument — only 4.1% come from government-party MPs — but those that remain shift from holding to account toward gathering information.

**Losing renomination suppresses issue competition.** Using Fiva & Nedregård's nomination-fight data, MPs who lose a renomination contest reduce issue competition by 0.080 (randomisation-inference p < 0.0005; 19 treated legislator-terms) relative to other incumbents after the nomination meeting, with both `persrep` and `partyrep` falling and oversight rising. Making *winners* the treatment yields a fifth the effect. Issue competition is forward-looking behaviour; oversight is the job.

**Issue competition is not election-timed.** With legislator fixed effects, the effect of months-to-election on issue competition is 0.0002 over a full four-year cycle. Consistent with campaigning migrating out of the Storting rather than intensifying within it.

## Data files

| Path | Description |
|---|---|
| `data/wpqs.csv` | Full corpus with text and metadata (gitignored, 240M) |
| `data/annotation/` | Annotation sample, five draws, pooled soft labels, prompt snapshot |
| `data/proportions_norbert4_ldl_llm.csv` | Predicted function distributions, all 47,295 questions |
| `data/mp/` | MP attributes, cabinet composition, per-question covariates |
| `data/lameduck/` | Fiva & Nedregård nomination data and the name→`mp_id` bridge |
| `data/manual_coding/` | Hand-coded labels from 2024 (3 RAs, 1 researcher, 1,069 questions) |
| `data/questions_soft_labels.csv` | Soft labels from the hand coding, via `make_train.R` + `make_soft_labels.R` |
| `data/pilot/` | Annotation method development: model comparison, prompt versions, learning curve |
| `data/norbert4_ldl_llm/` | Fine-tuned checkpoint (gitignored, 1.4G) |
| `data/archive/` | Superseded predictions and annotation runs, with notes on why |

The hand coding is retained for validation rather than training. It is unrepresentative of the corpus — roughly flat across sessions where question volume grew seventeen-fold, so it over-weights the 1990s threefold and contains 11 questions from 2021-2025 — and three of its samples were targeted hunts rather than random draws.

## Sharing

In git and enough to reproduce the analysis without a GPU: the annotation sample and draws, the pooled soft labels, the predictions, the covariates, and `data/manual_coding/`.

Out-of-band, too large for git:

| Path | Size | Regenerable? |
|---|:-:|---|
| `data/wpqs.csv` | 240M | Nominally — but don't, see step 1 |
| `data/norbert4_ldl_llm/` | 1.4G | Yes, in ~20 minutes on a 24 GB GPU |

Send the checkpoint only if bit-stable predictions are needed without a GPU rerun; GPU nondeterminism can shift results slightly even with the fixed seed. Otherwise `wpqs.csv` alone is the transfer.

Not needed by collaborators: `data/session_questions/` and `data/single_questions/` (raw scrape intermediates that only feed `wpqs.csv`) and `literature/` (local PDF library).

## Model notes

`ltg/norbert4-large` (16 layers, 1024 hidden) is the default; `ltg/norbert4-xlarge` (32 layers, 1536 hidden, ~1.9B params) is the robustness comparison. Both require `trust_remote_code=True`, and both need the rope fix below — neither produces usable output without it.

**Rope-buffer bug.** NorBERT4's rotary position embeddings (`RotaryPositionalEmbeddings`, `UnpaddedRotaryEmbedding`) register their cos/sin/inv_freq tables as `persistent=False` buffers computed in `__init__`, and the empty-init load path in `from_pretrained` never runs that `__init__`. The buffers arrive as uninitialised memory — not NaN, just finite garbage, with `inv_freq` values reaching 4.5e+29 where the real ones lie between 0 and 1. Query and key get multiplied by that, and the first forward returns NaN logits.

Every train and predict script calls `reinitialize_rope_buffers(model)` immediately after `from_pretrained`. Keep it.

Verified 2026-09-02 on `transformers` 5.9.0 / `torch` 2.6.0 against model revision `49475ca`: 0 of 28 rope buffers load correctly, giving `[nan, nan, nan, nan, nan]` without the fix against `[0.62, -0.77, -1.90, -0.97, 0.94]` with it. It affects `large` as much as `xl`.

**FlashAttention.** The model imports flash-attn when available and falls back to a non-flash path when it is not, so it is optional — but once installed, **both** sizes take `flash_attention_forward`, and that path requires CUDA tensors. Running on CPU with flash-attn present dies in the Triton rotary kernel with `Pointer argument (at 0) cannot be accessed from Triton (cpu tensor?)`. The reason to install it is xl-specific: the xl bf16 fallback attention path overflows on an RTX 3090. Install from a prebuilt wheel matching torch 2.6 + cu12 + cxx11abiFALSE + cp312:

```bash
pip install "https://github.com/Dao-AILab/flash-attention/releases/download/v2.7.4.post1/flash_attn-2.7.4.post1+cu12torch2.6cxx11abiFALSE-cp312-cp312-linux_x86_64.whl"
```

Building from source needs the system CUDA toolkit (`pacman -S cuda`) and ~20 minutes; the wheel takes 30 seconds.

## Running scripts

R from the project root; Python from the project root inside the `nla_functions` virtualenv.

```bash
source ~/.virtualenvs/nla_functions/bin/activate
quarto render question_functions.qmd
```

**Only Martin edits `question_functions.qmd` directly.**

## Manuscript

Target: APSR, then AJPS, then EJPR.

### Core argument

The paper intervenes in one of the longest-standing empirical literatures in political science — nonlegislative activities, from McCubbins & Schwartz (1984) through Ogul, Aberbach, Wiberg, and decades of PQ research. That literature picks a theoretical lane (oversight, representation, obstruction) and tests volume correlates within it, implicitly assuming one function dominates. But volume tells you nothing about function, and single-label classification imposes the same assumption methodologically.

Three contributions:

1. **Scope criterion** — an operational, output-anchored procedure for sorting activities into legislative and nonlegislative (`@fig-lanla`, appendix `@tbl-criterion-applied`), so the framework's domain is defined rather than assumed.
2. **Framework** — synthesise the three siloed strands into one classification scheme, showing the functions coexist within individual questions.
3. **Measurement** — LDL encodes the theoretical claim directly: simultaneous functions are captured by the distribution rather than lost to a forced single label.

Norway is the proof of concept, not the scope of the contribution. Single-case is a strength here: cross-country institutional variation confounds when validating a new measure. Generalisation comes from others applying the framework to their cases — any language with a BERT model, any institution with text.

### Literature positioning

- No direct competitor exists for multi-function classification of parliamentary questions.
- Maricut-Akbik (2021, EJPR) is closest — a Q&A framework for oversight effectiveness — but a different unit of analysis (question-answer pairs) and a different goal (effectiveness, not function).
- Harmening (2026) is the nearest multifunctionality argument, but operationalises at the MP level via question tone, not at the level of individual instances.
- Geys & Mause (2016) and Fiva & Nedregård (2023) study lame-duck effects on parliamentary behaviour by *counting* activities. Measuring how the function mix changes is what a distributional measure adds.
- LDL has not been used in political science text classification (in CS: emotion detection, age estimation).
- Existing BERT-based PQ work classifies by *topic* (e.g. Abercrombie & Batista-Navarro 2020), not by *function*.
- Keep the assumed-dominance critique front and centre: each strand does not *claim* dominance, it *assumes* it by testing only one function.

### Section status

**§1 Introduction** — drafted, ends in placeholders. Needs a rewrite, the findings paragraph, the implications paragraph, and the progress-of-paper paragraph.

**§2 Typology** — substantially complete. Open: whether to engage Mansbridge's representation types; the personal-versus-party boundary, which forward-references a weighting discussion in the methods.

Table 3 in the appendix (`@tbl-classificationscheme`) is inherited from Wiberg & Koura and phrased as a list of *purposes* ("force compromise on a reluctant government", "create personal publicity"), while §2 defines functions independently of intent. Rewriting those cells as functions removes an inconsistency between the theory section and the coder-facing scheme.

**§3 Measurement** — stubs only. Needs: why single-label coding fails for multifunctional activities; the soft-label construction; how LDL trains against the full distribution via KL-divergence; why the task is hard; why JS and MAE rather than accuracy.

**§4 Application** — empty. Needs the classification scheme, corpus description, annotation procedure, and model setup with face validity.

**§5 Analysis** — empty; three findings above are ready to write up. Also: distribution figures, and the face-validity report (top-scoring texts in each category are substantively clean).

**§6 Discussion** — empty. Expectations for other institutional designs; Norway as a validation case; what changes when the single-function assumption is dropped.

**§7 Validation** — scripts exist in `validation/`, not yet run. The four-category model with `obstruct` dropped; `norbert4-xlarge` as a size comparison; alternative soft-label weightings; `axis_decomposition.R` for what vocabulary drives each category.

**§8 Cleanup** — keywords still `[keyword1, keyword2, keyword3]`; remaining `fixme` and `[TBD!]` comments; commented-out figures.

## Language

The corpus is Norwegian throughout, and category labels are Norwegian in the coding instructions. The paper is in English.
