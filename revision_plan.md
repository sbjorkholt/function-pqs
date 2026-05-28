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
- [ ] Rewrite methodological description: one NorBERT4 model with soft labels, not four separate binary classifiers
- [ ] Don't call BERT an "LLM"
- [ ] Update findings paragraph with actual results
- [ ] Insert water bottle example (Mullin/Bradford, Senate EPW hearing June 2023, C-SPAN clip available) as ice-breaker illustrating how questioning institutions get repurposed
- [ ] Finalize the `[Under construction]` / `fixme` notes
- [ ] Frame the contribution as a measurement intervention in one of the discipline's oldest empirical literatures

## 2. Theory
- [ ] Derive categories from first principles (principal-agent, issue competition, procedural obstruction) rather than from the PQ literature specifically — the categories should feel inevitable before WPQs are mentioned
- [ ] Remove "temporary" from hypotheses
- [ ] Decide whether to keep or trim the obstruction section given empirical results (0.99% mean predicted probability, 6 argmax out of 47,295 WPQs under NorBERT4-large — essentially nonexistent in Norwegian WPQs)
- [ ] Finalize H2a (partisan campaigning) — the paper admits uncertainty about how to test it
- [ ] Engage with broader debates: delegation theory beyond McCubbins & Schwartz, Mansbridge's four types of representation, party government literature
- [ ] Make explicit that existing strands *assume* explanatory dominance rather than claiming it — they test correlates of volume within a single theoretical lane

## 3. Methods
- [ ] Frame the methods as a replicable pipeline: coders -> soft labels -> LDL transformer. Emphasize portability — any language with a BERT model, any institution with text
- [ ] Update WPQ count (47,295 not 34,649)
- [ ] Update training data count (1,069 questions)
- [ ] Describe the soft label construction: per-vote weighted distributions, weighted by annotator status (researcher > RA) and slot position (main > sub), normalized to sum to 1 per question — `ra_main=1.00`, `ra_sub=0.40`, `researcher_main=1.50`, `researcher_sub=0.60`, targeting files `main_partisan_targeting=1.50`, `main_persrep_targeting=1.50`, `sub_persrep_targeting=0.60`
- [ ] Describe the LDL approach: single 5-class model, KL-divergence loss, NorBERT4-large
- [ ] Report JS divergence (0.146) and MAE (0.14) for NorBERT4-large (xlarge: JS 0.147, MAE 0.138) instead of per-model accuracy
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

## 8. Manuscript cleanup
- [ ] Fill in keywords
- [ ] Remove commented-out old figures/tables
- [ ] Fix Quarto rendering to PDF (currently defaults to docx in Sublime)

*(Pipeline/repo tasks — `run_order.md`, `.gitignore`, GitHub setup — now live with the pipeline repo; this document tracks the manuscript only.)*
