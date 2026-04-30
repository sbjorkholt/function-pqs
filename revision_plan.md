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

### Lines 78–95 (opening + WPQ example)
- [x] Mechanical pass on line 78 (drop-word, idiom, agenda-setting hyphenation, monitoring-tool ambiguity), line 81 (gap paragraph), line 86 (parallelism), line 88 (comma), line 91 (which read), line 95 (obstruction reading grounded). Most of this is in.
- [x] Replace water-bottle plan with qnid=81169 (Bastholm → Borch coronation-quiche WPQ). Now in at lines 91–95.
- [x] Citation fix for the placeholder `[@REF]` on line 81 — now `[@Bryce1921;@Martin2020]`.
- [ ] **Verify LDL prediction for qnid=81169 before relying on it as the canonical multi-function example.** Want non-trivial issue-competition + obstruction probability mass; if it argmaxes to oversight, pick another in-corpus example.
- [ ] **Finish the bridge sentence at line 95** ("Consequently, assuming uniform functions in nonlegislative activities can ...") — the example doesn't pay off without an explicit connection to single-label classification's failure and what the LDL measurement does about it.

### Contribution paragraph (line 98 onward)
- [ ] Rebuild as **three paragraphs** rather than the current one: (a) framework as general (synthesis of three siloed strands; measurement intervention in 40-year literature; closes by signaling WPQ illustration); (b) classes paragraph (oversight / issue competition / obstruction, one sentence each, no sub-distinctions); (c) methods paragraph (LDL on Norwegian WPQs; the measurement contribution).
- [ ] Don't lose the **measurement contribution** — current draft frames "Our contribution is two-fold" but only really articulates the framework. Both contributions should be named once before either is unpacked.
- [ ] Keep sub-distinctions (active/reactive oversight; self/party promotion) **out** of the intro classes paragraph; they belong in the theory section.
- [ ] Methods paragraph (currently line 101): replace "four binary classifiers / LLM" with **single NorBERT4 trained with Label Distribution Learning** to predict soft-label distribution across categories. Drop "LLM" — BERT isn't an LLM in the sense readers will assume.

### Other intro work
- [ ] Update findings paragraph with actual results once analysis is rerun
- [ ] Finalize the `[Under construction]` / `fixme` notes
- [ ] Frame the contribution as a measurement intervention in one of the discipline's oldest empirical literatures
- [x] Hyphenation policy: closed form ("nonlegislative") chosen and largely applied; spot-check for stragglers and skip closed-form changes inside direct quotations

## 2. Theory

### Legislative / nonlegislative scoping section
Substantive reframe largely **done**: operational-criterion framing in place; figure dual-swap done; prose realigned with figure; contribution claim ("we propose an operational criterion to fill this gap") in line 118; anmodningsvedtak limit case in line 152 with discretion-breaks-chain principle generalized; ¶154 bridging paragraph with structural-binding logic and concession to legislative multifaceting; Bryce epigraph cut; Talbert genealogy positioned correctly. What remains:

- [ ] **Cite Russo & Wiberg 2010 alongside Talbert/Kepplinger/GP** as the most adjacent prior operational move (they operationalize question subtypes; we operationalize the prior boundary). Currently absent from the section.
- [ ] **One sentence on Palonen (2018, *Parliaments, Estates & Representation*)** as the nearest theoretical neighbor — ideal-type cut at the politics layer vs. our procedural cut at the activity layer. Optional but strengthens APSR breadth signal. Skim Palonen 2024 (Redlich/Westminster procedure) before citing in case the newer paper does something operational.
- [ ] **Caption upgrade for `fig-lanla`** — current "Map for how to classify legislative and nonlegislative activities" is flat. Use a caption that names the criterion (e.g., "Recognition procedure for classifying activities by the bindingness of their output").
- [ ] **Section title decision** — "(Non)legislative activities" is functional but doesn't signal that the section *contributes* an operational criterion. Consider "Operationalizing the legislative/nonlegislative distinction" or similar.
- [ ] **Mermaid → PDF rendering** — `out-width: 60%` and `fig-width: 4` are set; verify the figure actually renders cleanly to PDF (Chromium/Playwright on system, or `mermaid-format: png`).
- [ ] **Three remaining mechanical fixes**: ¶114 "long tradition *for* studying" → "*of* studying"; ¶152 "...where legislators propose petition resolutions, is one example" — drop the comma before "is"; ¶152 "@tbl-criterion-applied in the Appendix list a non-exhaustive list" — subject-verb ("lists") and the doubled "list" reads redundant.

### Function categories
- [ ] Derive categories from first principles (principal-agent, issue competition, procedural obstruction) rather than from the PQ literature specifically — the categories should feel inevitable before WPQs are mentioned
- [ ] Remove "temporary" from hypotheses
- [ ] Decide whether to keep or trim the obstruction section given empirical results (0.16% mean predicted probability, 18 argmax out of 47k WPQs — essentially nonexistent in Norwegian WPQs)
- [ ] Finalize H2a (partisan campaigning) — the paper admits uncertainty about how to test it
- [ ] Engage with broader debates: delegation theory beyond McCubbins & Schwartz, Mansbridge's four types of representation, party government literature
- [ ] Make explicit that existing strands *assume* explanatory dominance rather than claiming it — they test correlates of volume within a single theoretical lane

### Defending the framework against exhaustiveness pushback
The framework's three top-level categories (oversight / issue competition / obstruction) absorb the main critiques (Wiberg/Koura's 14 functions, constituency representation, information-gathering, coalition oversight) via sub-structure and the function-vs-motivation distinction. The defense exists; it just needs to be **visible** at the moments reviewers will look. Three signposts:

- [ ] **In the bridging paragraph or where the three categories are introduced** — one sentence noting that each top-level category has a sub-structure capturing finer distinctions in the existing literature, with a forward-reference to the appendix mapping (Wiberg/Koura → three categories).
- [ ] **When each function is introduced in the framework section** — short pass-through naming what prior-literature concepts it absorbs. E.g., issue competition: "Within issue competition, we include what Saalfeld (2011) and Martin (2011) describe as substantive constituency representation; the activity is the same, the framing is what differs." Same move for oversight (absorbing information-gathering à la Bailer 2011, and coalition oversight à la Hoehmann 2020 / Martin 2019).
- [ ] **Methodological note distinguishing function from motivation** — single sentence somewhere prominent: "Our framework classifies activities by their institutional function, not by legislator motivation; an MP whose private goal is to inform their own work nonetheless engages in oversight when asking the executive." Preempts the Bailer-style attack and sharpens the conceptual move.
- [ ] **Soften the surface "exhaustively capture" claim** in ¶154 to "synthesizes the dominant theoretical strands; additional functions can be incorporated without disrupting the LDL measurement." Keeps the contribution intact while removing the headline attack surface. Pair with the signposting above so the defensive substance is visible without depending on the strong word.

## 3. Methods
- [ ] Frame the methods as a replicable pipeline: coders -> soft labels -> LDL transformer. Emphasize portability — any language with a BERT model, any institution with text
- [ ] Update WPQ count (47,295 not 34,649)
- [ ] Update training data count (990 not 805)
- [ ] Describe the soft label construction: weighted distributions based on coder agreement type (main_agree=1.0, sub_agree=0.5, cross_agree=0.75, single_coder=0.75, targeting weights=0.85/0.40)
- [ ] Describe the LDL approach: single 5-class model, KL-divergence loss, NorBERT4-large
- [ ] Report JS divergence (0.155) and MAE (0.11) instead of per-model accuracy
- [ ] Remove footnote about needing a cluster
- [ ] Reframe inter-coder disagreement: feeds into soft label weights rather than being a pure limitation
- [ ] Explain that the measurement *encodes* the theoretical claim — simultaneous functions are captured by the distribution, not lost to a forced single label

## 4. Analysis
- [ ] Generate new distribution figures from `data/proportions_norbert4_ldl.csv`
- [ ] Re-run regressions with new predicted proportions
- [ ] Uncomment and update table/figure references
- [ ] Write up results with new estimates
- [ ] Dig for surprising findings: conditions where the expected function flips, government-party MPs using WPQs in ways existing theories don't predict
- [ ] Report face validity: top-scoring texts within each category make substantive sense (verified during development)
- [ ] Address obstruction: near-zero in Norwegian WPQs — discuss whether this is institutional (Norway lacks incentive structures for PQ obstruction) or a measurement artifact

## 5. Independent variables
- [ ] Gather data for H1a (coalition divergence) and H1b (committee expertise) or drop/reformulate these hypotheses

## 6. Discussion
- [ ] Write it
- [ ] Explicitly lay out expectations for systems with different institutional designs (e.g., stronger party discipline -> less personal representation, weaker question institutions -> more obstruction)
- [ ] Frame Norway as a clean validation case; generalization comes from portability of the framework and pipeline
- [ ] Connect back to the 40-year literature: what changes when we stop assuming single functions?

## 7. Validation
- [ ] Run 4-category model without obstruction (`validation/train_norbert4_no_obstruct.py`) as robustness check
- [ ] Run prediction with 4-category model (`validation/predict_norbert4_no_obstruct.py`)
- [ ] Consider validation models with different soft label weights
- [ ] Compare 5-category and 4-category predictions — do the remaining four categories shift when obstruction is removed?

## 8. Cleanup
- [ ] Fill in keywords
- [ ] Update `run_order.md` for `src/` paths and stages 6-8
- [ ] Remove commented-out old figures/tables
- [ ] Set up GitHub repo with `.gitignore` for large files (model checkpoints, raw data CSVs)
- [ ] Fix Quarto rendering to PDF (currently defaults to docx in Sublime)
- [ ] **Bib fix:** `Bryce1921` author field is `{Bryce, James Bryce}` — duplicated. Should be `{Bryce, James}` (canonical: `{Bryce, James, 1838-1922}` if matching LoC).

## 9. Appendix
- [ ] Wire in `tables/criterion_applied.qmd` via `{{< include tables/criterion_applied.qmd >}}` so `@tbl-criterion-applied` resolves from the main text. Already cross-referenced in line 152.
- [ ] **Build the Wiberg/Koura → three-categories mapping table** — explicit appendix table showing how each of the 14 micro-functions in Wiberg & Koura (1994) maps to oversight / issue competition / obstruction (with sub-categories). This is the load-bearing artefact for the exhaustiveness defense; without it, the defense in the main text is just an assertion.
- [ ] Consider whether a function-vs-motivation conceptual table is worth including (probably not; one sentence in the methods section may do all the work).
