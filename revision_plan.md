# Revision plan

Target: APSR (then AJPS, then EJPR as fallback)

## Core argument

The paper intervenes in one of the longest-standing empirical literatures in political science — the study of nonlegislative activities, running from McCubbins & Schwartz (1984) through Ogul, Aberbach, Wiberg, and decades of PQ research. The existing literature picks a theoretical lane (oversight, representation, obstruction) and tests volume correlates within that lane, implicitly *assuming* explanatory dominance of one function. But volume tells you nothing about function, and single-label classification imposes the same assumption methodologically.

We make two contributions:
1. **Framework**: synthesize three siloed theoretical strands into a unified classification scheme, showing these functions coexist within individual questions
2. **Measurement**: the LDL approach encodes the theoretical claim directly — the measurement itself captures simultaneous functions rather than forcing a single label, which is a methodological challenge to how the field has operationalized these concepts for 40+ years

## Framing: single-case generalizability

Norway is the proof of concept, not the scope of the contribution. The single-case choice is a strength: institutional variation across countries confounds when validating a new measurement. Generalization comes from others applying the framework and pipeline to their cases. Any language with a BERT model and any institution with text can use this approach.

## Literature positioning

- No direct competitor exists for multi-function classification of parliamentary questions
- Maricut-Akbik (2021, EJPR) is closest — Q&A framework for oversight effectiveness — but different unit of analysis (question-answer pairs) and different goal (effectiveness, not function classification)
- LDL has not been used in political science text classification (used in CS for emotion detection, age estimation)
- Existing BERT-based PQ work classifies by *topic* (e.g., Abercrombie & Batista-Navarro 2020), not by *function*
- The assumed-explanatory-dominance critique should be front and center: each strand doesn't *claim* dominance explicitly, but *assumes* it by testing only one function

## 1. Introduction

### Lines 66–83 (opening + WPQ example)
Substantively done: mechanical pass through, water-bottle plan replaced with qnid=81169 (Bastholm → Borch coronation-quiche), gap-paragraph citation chain in (`[@Bryce1921;@Martin2020]`), bridge sentence at line 83 finished (*"Consequently, assuming uniform functions in nonlegislative activities can bias our inference about legislative behavior."*).

- [ ] **Verify LDL prediction for qnid=81169** before relying on it as the canonical multi-function example. Want non-trivial issue-competition + obstruction probability mass; if it argmaxes to oversight, pick another in-corpus example.

### Contribution paragraphs (lines 85–91)
The contribution and methodological-contribution paragraphs are now drafted. Both contributions are visible (framework + LDL/transformer pipeline). What remains:

- [ ] **Terminology consistency**: line 86 says *"obstructionism"* while lines 76, 91 and the section headings throughout use *"obstruction"*. Pick one and global-replace.
- [ ] **Methods sentence at line 88** is currently telegraphic (*"we utilize Label Distribution Learning (LDL) in combination with transformer models..."*). Worth expanding into a proper sentence that names the contribution clearly: *"single NorBERT4 trained with Label Distribution Learning to predict the soft-label distribution across categories"*. Drop "LLM" — BERT isn't an LLM in the sense readers will assume.
- [ ] **Sub-distinctions decision** — line 86 keeps active/reactive oversight and self/party promotion. I'd flagged removing these from the intro (theory-section material), but it's a stylistic call: keeping them previews more structure for the reader, removing them keeps the intro lean. Decide and apply.
- [ ] **Subject-verb at line 91**: *"our pipeline correctly identify"* → *"identifies"* (singular subject).

### `[TBD!]` blocks (lines 94, 97)
- [ ] **Implications paragraph** — what changes when we stop assuming single functions? What does the framework let other studies do?
- [ ] **Progress-of-paper paragraph** — standard end-of-intro roadmap (theory → measurement → application → analysis → discussion).

### Other intro work
- [ ] Update findings paragraph (line 91) with actual estimates once analysis is rerun
- [ ] Finalize the `[Under construction]` / `fixme` notes (line 65)
- [ ] Frame the contribution as a measurement intervention in one of the discipline's oldest empirical literatures (where it fits naturally)

## 2. Theoretical framework (§2)

The section is now structured as `# Theoretical framework` with subsections `## Scope: (Non)legislative activities` and `## Functions of nonlegislative activities`, plus three function subsections. Substantive reframe of the scope section is **done**: operational-criterion framing, figure with binding-output nodes (dual-swap), prose aligned with figure, contribution claim, anmodningsvedtak limit case with generalized discretion-breaks-chain principle, bridging paragraph with structural-binding logic and concession to legislative multifaceting, Talbert genealogy correctly positioned, Russo & Wiberg now cited as the closest adjacent operational move.

### Heading-level bug (urgent)
- [ ] **Oversight / Issue competition / Obstruction are at `##` but should be `###`** under "Functions of nonlegislative activities." Currently they read as siblings of "Functions of nonlegislative activities" rather than its children. Bump them to `###` so the hierarchy reads correctly in the TOC.

### Scope subsection (§2.1)
- [ ] **One sentence on Palonen (2018, *Parliaments, Estates & Representation*)** as the nearest theoretical neighbor — ideal-type cut at the politics layer vs. our procedural cut at the activity layer. Optional but strengthens APSR breadth signal. Skim Palonen 2024 (Redlich/Westminster procedure) before citing in case the newer paper does something operational.
- [ ] **Caption upgrade for `fig-lanla`** — current "Map for how to classify legislative and nonlegislative activities" is flat. Use a caption that names the criterion (e.g., "Recognition procedure for classifying activities by the bindingness of their output").
- [ ] **Mermaid → PDF rendering** — `out-width` and `fig-width` are set; verify the figure renders cleanly to PDF (Chromium/Playwright on system, or `mermaid-format: png` if needed).

### Function-categories subsection (§2.2)
- [ ] Derive categories from first principles (principal-agent, issue competition, procedural obstruction) rather than from the PQ literature specifically — the categories should feel inevitable before WPQs are mentioned
- [ ] Remove "temporary" from hypotheses
- [ ] Decide whether to keep or trim the obstruction section given empirical results (0.16% mean predicted probability, 18 argmax out of 47k WPQs — essentially nonexistent in Norwegian WPQs)
- [ ] Finalize H2a (partisan campaigning) — the paper admits uncertainty about how to test it
- [ ] Engage with broader debates: delegation theory beyond McCubbins & Schwartz, Mansbridge's four types of representation, party government literature
- [ ] Make explicit that existing strands *assume* explanatory dominance rather than claiming it — they test correlates of volume within a single theoretical lane

### Defending the framework against exhaustiveness pushback
The framework's three top-level categories (oversight / issue competition / obstruction) absorb the main critiques (Wiberg/Koura's 14 functions, constituency representation, information-gathering, coalition oversight) via sub-structure and the function-vs-motivation distinction. The defense exists; it just needs to be **visible** at the moments reviewers will look:

- [ ] **Where the three categories are introduced (§2.2 opener)** — one sentence noting that each top-level category has a sub-structure capturing finer distinctions in the existing literature, with a forward-reference to the appendix mapping (Wiberg/Koura → three categories). The §2.2 opener already cites @RussoWiberg2010 [p. 218] for the function/motivation distinction; this is the natural place to also signpost the sub-structure.
- [ ] **When each function is introduced in §2.2** — short pass-through naming what prior-literature concepts it absorbs. E.g., issue competition: "Within issue competition, we include what Saalfeld (2011) and Martin (2011) describe as substantive constituency representation; the activity is the same, the framing is what differs." Same move for oversight (absorbing information-gathering à la Bailer 2011, and coalition oversight à la Hoehmann 2020 / Martin 2019).
- [ ] **Reconcile the surface "exhaustively capture" claim in the bridging paragraph** with the framework opener's "unified" framing. Currently the two paragraphs use different strength language. Pick one — either commit to "exhaustive" with the signposting defense above visibly in place, or align toward "unified" / "synthesizes the dominant theoretical strands."

## 3. How to measure functions of nonlegislative activities (§3)

Section is structured: heavy intro setting up the measurement problem → `## Soft labels` → `## Label Distribution Learning` → `## Modelling`. The **content needs writing**; outline is set per the plan we agreed on.

### Section-intro (heavy opener)
- [ ] State the measurement problem at the theoretical/empirical level: nonlegislative activities can serve multiple functions simultaneously (callback to the coronation-quiche example in §1 and the bridging paragraph in §2). Single-label classification — the dominant approach in the field — discards this multifaceted use.

### Soft labels (§3.1)
- [ ] Establish the *coding* implication: forcing one label per text (CAP-style) requires coders to either pick or invent rules in multi-function cases. This destroys information that's actually present in the data.
- [ ] Describe the soft label construction: weighted distributions based on coder agreement type (main_agree=1.0, sub_agree=0.5, cross_agree=0.75, single_coder=0.75, targeting weights=0.85/0.40). Frame inter-coder disagreement as input to the soft label weights, not as a limitation.
- [ ] Reframe inter-coder disagreement: feeds into soft label weights rather than being a pure limitation.

### Label Distribution Learning (§3.2)
- [ ] Explain LDL conceptually as the learning method that operates on soft labels rather than hard labels.
- [ ] Describe the loss function (KL-divergence) and what it accomplishes: matching the predicted distribution to the soft-label distribution rather than picking a single class.
- [ ] State explicitly that the measurement *encodes* the theoretical claim — simultaneous functions are captured by the distribution, not lost to a forced single label.

### Modelling (§3.3)
- [ ] Justify the need for transformer models: function inference requires reading context, sub-text, and political register — features non-contextual models miss. State the "why is this hard" before introducing the solution.
- [ ] Keep §3.3 at the *general* level — transformer models with contextual representations and large training corpora are necessary. Specific model (NorBERT4-large) goes to §4.
- [ ] Remove footnote about needing a cluster.

## 4. Application: WPQs in the Storting (§4)

Section is structured: `## Classification scheme for WPQs` → `## Data` → `## Manual coding` → `## NorBERT`. **Content needs writing**.

- [ ] Frame the application as a replicable pipeline: coders → soft labels → LDL transformer. Emphasize portability — any language with a BERT model, any institution with text.
- [ ] Update WPQ count (47,295 not 34,649) and training data count (990 not 805).
- [ ] Describe NorBERT4-large specifically: architecture, training procedure, hyperparameters. This is where the §3.3 → §4 boundary lives.
- [ ] Report JS divergence (0.155) and MAE (0.11) instead of per-model accuracy.

## 5. Analysis: What functions are used when? (§5)

Section is now structured with function-by-function subsections: `## Coalition partner oversight` → `## Electoral cycle and issue competition` → `## Subtle obstruction patterns`. **Content needs writing**.

- [ ] Generate new distribution figures from `data/proportions_norbert4_ldl.csv`
- [ ] Re-run regressions with new predicted proportions
- [ ] Uncomment and update table/figure references
- [ ] Write up results per subsection
- [ ] Dig for surprising findings: conditions where the expected function flips, government-party MPs using WPQs in ways existing theories don't predict
- [ ] Report face validity: top-scoring texts within each category make substantive sense (verified during development)
- [ ] Address obstruction: near-zero in Norwegian WPQs — the "Subtle obstruction patterns" subsection title suggests you've found nuance even in the small empirical signal. Discuss whether the near-zero is institutional (Norway lacks incentive structures for PQ obstruction) or a measurement artifact.

## 6. Independent variables
- [ ] Gather data for H1a (coalition divergence) and H1b (committee expertise) or drop/reformulate these hypotheses

## 7. Discussion
- [ ] Write it
- [ ] Explicitly lay out expectations for systems with different institutional designs (e.g., stronger party discipline -> less personal representation, weaker question institutions -> more obstruction)
- [ ] Frame Norway as a clean validation case; generalization comes from portability of the framework and pipeline
- [ ] Connect back to the 40-year literature: what changes when we stop assuming single functions?

## 8. Validation
- [ ] Run 4-category model without obstruction (`validation/train_norbert4_no_obstruct.py`) as robustness check
- [ ] Run prediction with 4-category model (`validation/predict_norbert4_no_obstruct.py`)
- [ ] Consider validation models with different soft label weights
- [ ] Compare 5-category and 4-category predictions — do the remaining four categories shift when obstruction is removed?

## 9. Cleanup
- [ ] Fill in keywords
- [ ] Update `run_order.md` for `src/` paths and stages 6-8
- [ ] Remove commented-out old figures/tables
- [ ] Set up GitHub repo with `.gitignore` for large files (model checkpoints, raw data CSVs)
- [ ] Fix Quarto rendering to PDF (currently defaults to docx in Sublime)
- [ ] **Bib fix:** `Bryce1921` author field is `{Bryce, James Bryce}` — duplicated. Should be `{Bryce, James}` (canonical: `{Bryce, James, 1838-1922}` if matching LoC).

## 10. Appendix
- [ ] Wire in `tables/criterion_applied.qmd` via `{{< include tables/criterion_applied.qmd >}}` so `@tbl-criterion-applied` resolves from the main text. Already cross-referenced in line 152.
- [ ] **Build the Wiberg/Koura → three-categories mapping table** — explicit appendix table showing how each of the 14 micro-functions in Wiberg & Koura (1994) maps to oversight / issue competition / obstruction (with sub-categories). This is the load-bearing artefact for the exhaustiveness defense; without it, the defense in the main text is just an assertion.
- [ ] Consider whether a function-vs-motivation conceptual table is worth including (probably not; one sentence in the methods section may do all the work).
