# Functions of Nonlegislative Activities

Paper and pipeline for *Functions of Nonlegislative Activities: Conceptualization and measurement* (Bjørkholt & Søyland).

The paper unifies three theoretical strands — oversight, issue competition, and obstruction — into one typology for nonlegislative activities, and measures the multifunctionality of single instances through soft-label manual coding plus Label Distribution Learning (LDL) on a fine-tuned NorBERT4 model. The application is written parliamentary questions (WPQs) in the Norwegian Storting.

Everything lives here: manuscript, pipeline, coding inputs, model code, and predicted proportions.

## Typology

| Top-level function | Sub-type | Label | Code | Norwegian |
|---|---|---|---|---|
| Oversight | Reactive | Accountability | `account` | Ansvarliggjøring |
| | Active | Information gathering | `infogather` | Informasjonsinnhenting |
| Issue competition | Personal representation | Personal campaigning | `persrep` | Personlig representasjon |
| | Party-promotion | Partisan campaigning | `partyrep` | Partipolitisk representasjon |
| Obstruction | Cost-imposing | Response-cost imposition | `obstruct` | Obstruksjon |

A single WPQ can serve several functions at once. The soft-label representation carries that into training rather than forcing one label.

## Status

Pipeline steps 1–6 are complete. All 47,295 WPQs (sessions 1996-97 through 2024-2025) have predicted distributions.

| Model | Eval JS | Eval MAE |
|---|:-:|:-:|
| `norbert4-large` (default) | 0.1459 | 0.1417 |
| `norbert4-xlarge` (robustness) | 0.1467 | 0.1378 |

Predicted proportions under `norbert4-large`:

| Category | Mean | Argmax count | Eval MAE |
|---|:-:|:-:|:-:|
| `infogather` | 0.370 | 18,216 | 0.243 |
| `account` | 0.336 | 17,331 | 0.206 |
| `persrep` | 0.152 | 7,713 | 0.131 |
| `partyrep` | 0.131 | 4,029 | 0.107 |
| `obstruct` | 0.010 | 6 | 0.023 |

Obstruction is effectively absent from Norwegian WPQs. Whether that is institutional or a measurement artifact is still open, and the paper has a fully written obstruction section that depends on the answer.

**The bottleneck is step 7.** No regression script exists, the three analysis tests are headings only, and the independent variables they need (coalition status, committee membership, MP reelection status) are not in `data/wpqs.csv` and have not been gathered.

## Layout

```
question_functions.qmd     The paper (Quarto → PDF via pdflatex/natbib)
refs.bib
old_segments_of_text.qmd   Text cut in the 2026 revision, kept for salvage
README.md                  This file: pipeline, manuscript plan, model notes
src/r/                     Scraping, corpus building, training-set construction
src/r/archive/             GloVe, FastText, tidymodels, NorBERT3, Fox HPC runs
src/python/                Model training, prediction, LLM annotation
src/prompts/               Coding instructions sent to the Claude API
validation/                Alternative specifications and diagnostics
data/                      Corpus, coding, checkpoints, predictions
data/pilot/                LLM annotation pilot: sample, runs, learning curve
tables/  plots/            Output used by the paper
notes/  archive/           Earlier notes and superseded versions
```

Large files under `data/` are gitignored — see [Sharing](#sharing).

## Running scripts

R from the project root; Python from the project root inside the `nla_functions` virtualenv.

```r
source("src/r/make_train.R")
source("src/r/make_soft_labels.R")
```

```bash
source ~/.virtualenvs/nla_functions/bin/activate
python src/python/train_norbert4_ldl.py      # or train_norbert4xl_ldl.py
python src/python/predict_norbert4_ldl.py    # or predict_norbert4xl_ldl.py
python src/python/diagnostic_label_dropout.py
```

LLM annotation (see [Annotation with Claude](#annotation-with-claude)):

```r
source("src/r/draw_annotation_pilot_sample.R")
```

```bash
python src/python/annotate_with_claude.py \
    --input  data/pilot/pilot_sample.jsonl \
    --output data/pilot/annotations_claude-opus-5.jsonl \
    --model claude-opus-5 --draws 3
```

```bash
Rscript src/r/score_annotation_pilot.R data/pilot/annotations_*.jsonl
```

```bash
quarto render question_functions.qmd
```

**Only Martin edits `question_functions.qmd` directly.**

## Pipeline

### 1. Scrape WPQs — `src/r/scrape_all_wpqs.R`
Downloads all WPQs from the Stortinget API.
Output: `data/session_questions/wpqs/{session}.csv`, `data/single_questions/wpqs/{id}.csv`

### 2. Build corpus — `src/r/structure_wpq.R`
Assembles individual question files into one corpus with concatenated text and a composite `file_id` (`{NSporsmalId}_{question_from_id}`).
Output: `data/wpqs.csv` — 47,295 WPQs

`wpqs.csv` is a frozen source, not a derived artifact. It is nominally regenerable, but the Stortinget API is live: the corpus grows and IDs have been realigned, so re-scraping yields a different file, breaks the text-matching in step 3, and changes every prediction. Do not regenerate it.

### 3. Build training data — `src/r/make_train.R`
Combines three sources of manual coding, normalizes coder text against the corpus to recover composite IDs, deduplicates per `(id, type, coder)`, joins the question text.

1. RA + researcher samples — `data/manual_coding/sample{1-5}/*.csv`. One `main` and up to three `sub` categories per question, `//`-delimited. Three RAs (`beatesba`, `ingrkjoh`, `sophiesk`) and one researcher (`martigso`) — the `solvebjo.csv` files in sample1–4 hold 1,028 assigned questions but are entirely uncoded, so Solveig contributes nothing here. `beatesba` put two categories in `main` on 43 rows against the scheme; `make_train.R` splits them and both are weighted as `main`.
2. Solveig's targeted partisan-campaign coding — `coded_partisan_campaign.rds` → `main_partisan_targeting`.
3. Martin's targeted personal-representation coding — `persrep_top.csv` → `main_persrep_targeting` / `sub_persrep_targeting`.

Each row gets a `coded_type` so the next step can weight by annotator status and slot position.

Output: `data/questions_coded_with_text.csv` — 2,645 rows

`src/python/diagnostic_label_dropout.py` reports coder votes lost between the raw files and this output (text-match failures, or categories that vanish downstream).

**Pending:** the glob is `sample[1-5]/`, excluding `sample6/martigso.csv`. sample6 is a recode of Solveig's partisan hunt — the two files cover the same 121 questions, matched on text — with the full main/sub scheme applied instead of her binary flag. It is 66 of 120 coded (rows 55–120; rows 1–54 are blank).

Once finished it should replace `coded_partisan_campaign.rds` as source 2, and the glob should widen to `sample[1-6]`. That matters: her flag enters as `main_partisan_targeting` at weight 1.50, i.e. partyrep-as-main for all 120, while the recode splits them 24 main / 28 sub / 8 not partyrep at all. It also matters that those 120 were selected by a regex on party names — 97.5% of them mention a party against 7% elsewhere — so relabelling fixes the labels but not the selection. Excluding the block entirely removes party names from the top of the partyrep axis and replaces them with issue-ownership content (`validation/axis_decomposition.R`). Report predictions with and without it.

### 4. Build soft labels — `src/r/make_soft_labels.R`
Converts the long coding table into a per-document distribution over the five categories.

| `coded_type` | Weight |
|---|:-:|
| `ra_main` | 1.00 |
| `ra_sub` | 0.40 |
| `researcher_main` | 1.50 |
| `researcher_sub` | 0.60 |
| `main_partisan_targeting` | 1.50 |
| `main_persrep_targeting` | 1.50 |
| `sub_persrep_targeting` | 0.60 |

Weights are normalized within each question to sum to 1. Multi-coder agreement accumulates by summation, so texts where several coders pick the same main category end up with more mass on that label.

Output: `data/questions_soft_labels.csv` — 1,069 questions. Of these, 442 carry mass on one category, 334 on two, 244 on three, 47 on four, 2 on all five.

IDs are disjoint from `data/pilot/baseline_claude_coding.csv`, so Claude-generated codings never leak into training.

### 5. Train — `src/python/train_norbert4_ldl.py` / `train_norbert4xl_ldl.py`
Both use AdamW + CosineAnnealingLR with KL-divergence loss against the soft labels, evaluate on a held-out 10% by Jensen-Shannon divergence and per-category MAE, and save the best-by-JS checkpoint. `SEED=382132`.

- `ltg/norbert4-large` — 20 epochs, batch 8, lr 1e-5, `MAX_LEN=1024` → `data/norbert4_ldl/`
- `ltg/norbert4-xlarge` (~1.9B params) — 20 epochs, batch 16, lr 1e-5, `MAX_LEN=512`, bf16 autocast + gradient checkpointing to fit 24 GB (~18 GB peak), needs `flash-attn` → `data/norbert4xl_ldl/`

### 6. Predict — `src/python/predict_norbert4_ldl.py` / `predict_norbert4xl_ldl.py`
Applies the trained model to every WPQ in `data/wpqs.csv`.
Output: `data/proportions_norbert4_ldl.csv`, `data/proportions_norbert4xl_ldl.csv`

### 7. Regression analysis — not yet written
Predicted proportions become dependent variables. See the Analysis section of the manuscript plan below.
Output: `tables/`, `plots/`

### Robustness — `validation/`
`train_norbert4_no_obstruct.py` and `predict_norbert4_no_obstruct.py` fit a 4-category model with `obstruct` dropped and soft labels renormalized. Not yet run.

## Annotation with Claude

Under consideration as a replacement for the hand-coded training set: annotate a
random sample with the Claude API instead, keeping the same main/sub scheme. The
hand coding is non-random (three targeted hunts, none finished), unevenly
distributed across coders, and predates the framework's current form; a random
sample coded consistently fixes all three at once.

**The main run is on hold pending a conversation with Solveig.**

### Decided

Claude Opus 5, roughly 2,000 questions, 5 draws each, pooled into soft labels at
the same main/sub weights the human pipeline uses. About $44 with the Batch API
and prompt caching.

### Why those parameters

A 100-question pilot (`data/pilot/`), scored against the hand-coded sample:

| model | distribution deviation | main agreement | main-or-sub | stable across 3 draws |
|---|:-:|:-:|:-:|:-:|
| `claude-opus-5` | **0.037** | 0.560 | 0.900 | 86/100 |
| `claude-opus-4-6` | 0.205 | 0.517 | 0.915 | 81/99 |
| `claude-sonnet-5` | 0.259 | 0.565 | 0.920 | 83/100 |

Agreement barely separates them; the marginal distribution does, and that is what
propagates into every proportion the paper reports. Sonnet over-assigns
accountability by ~13pp, Opus 4.6 under-assigns information gathering by ~10pp,
Opus 5 reproduces the human marginals closely. Opus 5 costs 3.4× Sonnet, which is
$27 on a run this size.

Sample size comes from `src/python/learning_curve.py`, which trains the LDL model
on nested subsets of the existing 1,069 labels against a fixed eval split:

| n_train | eval JS | eval MAE |
|---:|:-:|:-:|
| 250 | 0.2115 | 0.1879 |
| 500 | 0.1639 | 0.1532 |
| 750 | 0.1433 | 0.1424 |
| 963 (all) | 0.1460 | 0.1383 |

Returns are exhausted by ~750 questions — the existing training set is already on
the plateau, so more labels of the same quality buy nothing. Whether that plateau
is model saturation or a label-noise floor is open; re-running the curve on
LLM-annotated labels is the test. Budget is better spent on draws per question
than on more questions, because LDL trains against distributions and noisy targets
propagate directly.

### Contents of `data/pilot/`

| File | What it is |
|---|---|
| `pilot_sample.jsonl` | The 100 questions the comparison runs on, with every coder's `main`/`sub`. Drawn from sample1–4 only, so no hunt selection leaks in |
| `annotations_claude-{opus-5,sonnet-5,opus-4-6}.jsonl` | 3 draws per question per model under the final prompt |
| `prompt_iterations/` | The same questions under earlier prompt versions, kept so the tuning is auditable |
| `baseline_claude_coding.csv` | An earlier 100-question Claude coding on a *different* sample, predating this work. The before-picture: `account` 0.59, `persrep` 0.03, `partyrep` 0.00 against human 0.33 / 0.16 / 0.10 |
| `learning_curve.json` | Output of `src/python/learning_curve.py` |

Re-score any of them with `src/r/score_annotation_pilot.R`; no API calls are needed
to reproduce the comparison.

### Notes for the real run

- **Send text only.** No party, minister, date or county. The human coders saw
  text alone, and metadata would contaminate any downstream analysis that uses
  party or government status as an independent variable.
- **Rotate category order, don't reshuffle.** Models over-select whichever option
  is listed first, so order must vary — but a fresh shuffle per call gives every
  request a different prefix and defeats prompt caching, which is most of the cost
  at scale. `annotate_with_claude.py` uses five fixed rotations.
- **Parse defensively.** Returned labels are sometimes lowercased, and the model
  occasionally emits a second JSON object. Match case-insensitively and take the
  first object, not the widest brace match.
- `temperature` is deprecated on Claude 5 and Opus 4.7/4.8 (HTTP 400). It still
  works on Opus 4.6 and earlier. Variation comes from resampling instead — about
  14% of questions change their main label across three Opus 5 draws.

### Open question

Pooled LLM soft labels put 1% of questions on a single category; the human soft
labels put 41% there. Either the framework's multifunctionality claim is finally
being measured properly, or the model pads secondary codes. Nothing in the
existing data settles it — a gold-standard set coded under the current framework
would.

## Manuscript plan

Target: APSR, then AJPS, then EJPR.

### Core argument

The paper intervenes in one of the longest-standing empirical literatures in political science — nonlegislative activities, from McCubbins & Schwartz (1984) through Ogul, Aberbach, Wiberg, and decades of PQ research. That literature picks a theoretical lane (oversight, representation, obstruction) and tests volume correlates within it, implicitly assuming one function dominates. But volume tells you nothing about function, and single-label classification imposes the same assumption methodologically.

Three contributions:

1. **Scope criterion** — an operational, output-anchored procedure for sorting activities into legislative vs nonlegislative (`@fig-lanla`, appendix `@tbl-criterion-applied`), so the framework's domain is defined rather than assumed.
2. **Framework** — synthesize the three siloed strands into one classification scheme, showing the functions coexist within individual questions.
3. **Measurement** — LDL encodes the theoretical claim directly: simultaneous functions are captured by the distribution rather than lost to a forced single label.

Norway is the proof of concept, not the scope of the contribution. Single-case is a strength here: cross-country institutional variation confounds when validating a new measure. Generalization comes from others applying the framework to their cases — any language with a BERT model, any institution with text.

### Literature positioning

- No direct competitor exists for multi-function classification of parliamentary questions.
- Maricut-Akbik (2021, EJPR) is closest — a Q&A framework for oversight effectiveness — but different unit of analysis (question-answer pairs) and different goal (effectiveness, not function).
- Harmening (2026) is the nearest multifunctionality argument, but operationalizes at the MP level via question tone, not at the level of individual instances. Our measure goes one level deeper.
- LDL has not been used in political science text classification (in CS: emotion detection, age estimation).
- Existing BERT-based PQ work classifies by *topic* (e.g. Abercrombie & Batista-Navarro 2020), not by *function*.
- Keep the assumed-dominance critique front and centre: each strand does not *claim* dominance, it *assumes* it by testing only one function.

### 1. Introduction
Drafted, flagged for rewrite, ends in placeholders.

- [ ] Rewrite the intro (a `fixme` flags it at the top of the section)
- [ ] Fill the findings paragraph (`[INSERT FINDINGS FROM TEST! AND ALSO COME UP WITH A TEST!]`)
- [ ] Write the implications paragraph (`[TBD!]`)
- [ ] Write the "progress of paper" paragraph (`[TBD!]`)
- [ ] Sharpen the framing as a measurement intervention in one of the discipline's oldest literatures
- [x] Methodological description updated to one NorBERT4 model + soft labels/LDL (no longer four binary classifiers)
- [x] BERT no longer called an "LLM"
- [x] Real-world hook: Une Bastholm's King Charles "dinner" WPQ (2023), which carries oversight, issue competition, and obstruction at once

### 2. A typology of functions
Substantially complete.

- [ ] Decide whether to keep, trim, or relocate the obstruction sub-section given the near-zero result — the section is fully written, so this is a final call once the analysis lands
- [ ] Consider engaging Mansbridge's representation types and the broader party-government debate (currently principal-agent + issue ownership only)
- [ ] Revisit the personal-vs-party representation boundary once weighting is described in methods (the draft forward-references "we discuss the details of how we weight these below")
- [x] Categories derived from first principles before WPQs are introduced
- [x] Scope criterion added (`@fig-lanla` + appendix `@tbl-criterion-applied`)
- [x] Explanatory-dominance critique made explicit in abstract, intro, and typology

Dropped: "remove 'temporary' from hypotheses" and "finalize H2a" — the draft no longer carries labeled hypotheses; the empirical claims live in the Analysis subsections.

### 3. How to measure functions of nonlegislative activities
Stubs only — bracketed placeholders for Soft labels, LDL, Modelling.

- [ ] **Soft labels**: why single-type (CAP-style "one type only") coding fails for multifunctional activities; disagreement is signal, not noise
- [ ] Describe the soft-label construction and weights (table above)
- [ ] **LDL**: how label distribution learning trains against the full distribution via KL-divergence rather than collapsing to one label
- [ ] **Modelling**: why the task is hard; NorBERT4 fine-tuning; report JS and MAE rather than per-model accuracy
- [ ] Reframe inter-coder disagreement as feeding the weights rather than a pure limitation
- [ ] Avoid any "needs a cluster" framing — training runs on a single 24 GB GPU

### 4. Application: WPQs in the Storting
All four subsections empty.

- [ ] **Classification scheme**: present the coder-facing scheme (appendix `@tbl-classificationscheme` drafted) and per-category examples (drafted)
- [ ] **Data**: corpus description — 47,295 WPQs, time span, metadata
- [ ] **Manual coding**: 3 RAs + 2 researchers, doccano setup, sample sizes, 1,069 coded questions, agreement handling
- [ ] **NorBERT**: model choice, training setup, eval, face validity

### 5. Analysis: What functions are used when?
All three subsections empty. This is the project bottleneck.

- [ ] Generate distribution figures from `data/proportions_norbert4_ldl.csv`
- [ ] **Coalition partner oversight**: test the active-oversight / coalition-monitoring claim
- [ ] **Electoral cycle and issue competition**: test whether partisan campaigning rises across the electoral cycle, handling the September-election / summer-recess timing problem (spring-session DiD on election years, or MP reelection-status interaction)
- [ ] **Subtle obstruction patterns**: write up the "performative innocence" pattern; address whether near-zero obstruction is institutional or a measurement artifact
- [ ] Report face validity: top-scoring texts in each category make substantive sense (verified during development)
- [ ] Dig for surprising findings — conditions where the expected function flips; government-party MPs using WPQs in ways existing theories don't predict
- [ ] Gather the independent variables: coalition status, committee membership, MP reelection status

### 6. Discussion
Empty.

- [ ] Write it
- [ ] Lay out expectations for other institutional designs (stronger party discipline → less personal representation; weaker question institutions → more obstruction)
- [ ] Frame Norway as a clean validation case; generalization comes from portability
- [ ] Connect back to the 40-year literature: what changes when we stop assuming single functions?

### 7. Validation
Scripts exist in `validation/`; not yet run or written up.

- [ ] Run the 4-category model without obstruction
- [ ] Compare 5-category vs 4-category predictions — do the remaining four shift when obstruction is removed?
- [ ] Use norbert4-xlarge as a robustness comparison
- [ ] Consider alternative soft-label weightings

### 8. Cleanup
- [ ] Fill in keywords (still `[keyword1, keyword2, keyword3]`)
- [ ] Resolve remaining `fixme` / `change:` / `[TBD!]` comments
- [ ] Remove commented-out old figures and tables
- [x] Renders to PDF via pdflatex

## Data files

| File | Description |
|---|---|
| `data/wpqs.csv` | Full corpus with text and metadata (gitignored, 240M) |
| `data/manual_coding/` | Hand-coded labels — the only irreplaceable source |
| `data/questions_coded_with_text.csv` | Long-form labelled rows with text (2,645) |
| `data/questions_soft_labels.csv` | Soft-label distributions for training (1,069) |
| `data/pilot/` | LLM annotation pilot — sample, model runs, learning curve. **Not used in training**; IDs disjoint from the training set |
| `data/norbert4_ldl/`, `data/norbert4xl_ldl/` | Fine-tuned checkpoints (gitignored, 1.4G + 3.7G) |
| `data/proportions_norbert4{,xl}_ldl.csv` | Predicted category proportions |

## Sharing

In git and enough to redo the analysis without a GPU: `data/manual_coding/`, both derived training files, and both proportion files.

Out-of-band, too large for git:

| Path | Size | Regenerable? |
|---|:-:|---|
| `data/wpqs.csv` | 240M | Nominally — but don't, see step 2 |
| `data/norbert4_ldl/`, `data/norbert4xl_ldl/` | 1.4G + 3.7G | Yes, on a 24 GB GPU |

Send the checkpoints only if bit-stable proportions are needed without a GPU rerun; GPU nondeterminism can shift results slightly even with the fixed seed. Otherwise `wpqs.csv` alone is the transfer.

Not needed by collaborators: `data/session_questions/` and `data/single_questions/` (raw scrape intermediates that only feed `wpqs.csv`) and `literature/` (local PDF library).

## Model notes

`ltg/norbert4-large` (16 layers, 1024 hidden) is the default and works without special setup. `ltg/norbert4-xlarge` (32 layers, 1536 hidden, ~1.9B params) needs the fixes below. Both require `trust_remote_code=True`.

**Rope-buffer bug.** NorBERT4's rotary position embeddings (`RotaryPositionalEmbeddings`, `UnpaddedRotaryEmbedding`) register their cos/sin/inv_freq tables as `persistent=False` buffers computed in `__init__`. Under `transformers` ≥4.30 with the empty-init load path, `from_pretrained` leaves those buffers as uninitialized memory — query/key are multiplied by garbage and produce NaN logits on the first forward. Every train and predict script calls `reinitialize_rope_buffers(model)` immediately after `from_pretrained`. This affects both sizes; `large` has only *appeared* to work without it because the uninitialized memory happened to land at non-destructive values. Keep the fix in.

**FlashAttention (xl only).** The xl bf16 fallback attention path overflows on an RTX 3090. Install from a prebuilt wheel matching torch 2.6 + cu12 + cxx11abiFALSE + cp312:

```bash
pip install "https://github.com/Dao-AILab/flash-attention/releases/download/v2.7.4.post1/flash_attn-2.7.4.post1+cu12torch2.6cxx11abiFALSE-cp312-cp312-linux_x86_64.whl"
```

Building from source needs the system CUDA toolkit (`pacman -S cuda`) and ~20 minutes; the wheel takes 30 seconds.

## Language

The corpus is Norwegian throughout, and category labels are Norwegian in the coder instructions. The paper is in English.
