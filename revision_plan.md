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
- [ ] **Replace planned water-bottle example with an in-corpus Norwegian WPQ.** Candidate: qnid=81169 — Bastholm (MDG) → Borch (Sp), coronation-quiche question. Illustrates issue competition + obstruction simultaneously; no institutional/modality mismatch with the paper's case; previews the multi-function measurement claim. The terse "Ja." answer is itself a punchline showing the WPQ wasn't really an information request.
- [ ] **Before featuring qnid=81169:** verify the LDL model's predicted distribution for it. Want non-trivial issue-competition + obstruction probability mass; if it argmaxes to oversight, pick another in-corpus example.
- [ ] Sharpen the gap claim at line 81 to match the abstract's "explanatory dominance" framing — current "uniform or investigated in isolation" is the dull version
- [ ] Mechanical fixes at line 81: "functions activities" → "functions of activities"; doubled "different different"; placeholder `[@REF]`; subject-verb agreement on "the functions of legislator participation has"
- [ ] Mechanical fix in abstract (line 47): "to participate in where the output is not a binding policy" — missing word ("activities") after "in"
- [ ] Eliminate "however"-doubling in adjacent sentences in the gap paragraph
- [ ] Strengthen closing punchline of the gap paragraph: claim is that single-label classification *misrepresents* multi-function behavior, not just that legislators "can" use multiple functions
- [ ] Finalize the `[Under construction]` / `fixme` notes
- [ ] Frame the contribution as a measurement intervention in one of the discipline's oldest empirical literatures
- [ ] Decide hyphenation policy: title and abstract use "nonlegislative" (closed), body uses "non-legislative" (hyphenated). Pick closed form (Chicago/APSR style; trends in recent comparative parliamentary work) and global-replace, sparing direct quotations

## 2. Theory

### Legislative / nonlegislative scoping section
- [ ] **Reframe as "operational criterion," not "definition."** Drop "definition" language throughout. Cleaner contribution claim, smaller reviewer attack surface — what we propose is a recognition procedure (the decision tree), not an essence claim.
- [ ] **Apply the dual-swap to fix the residual circularity.** Both nodes of the figure should anchor in "binding policy output":
  - Node 1: "Is the output of the activity binding policy?" (already updated)
  - Node 2: "Does the activity feed into the production of binding policy output?" (replaces "is it part of a legislative process," which still smuggled in the term being defined)
- [ ] **Realign prose with the figure.** Current line 124 narrative still describes the OLD nodes ("procedural necessity" / "part of legislative process"); text and figure now contradict. Rewrite the walkthrough to match the binding-output formulation.
- [ ] **Reframe the contribution claim.** Search confirmed (Russo & Wiberg 2010; Wiberg & Koura 1994; Talbert; Kepplinger; GP; Palonen 2018, 2024; Maricut-Akbik 2021) that no portable operational criterion exists for the legislative/nonlegislative boundary at the activity level. Stop framing the section as synthesis; frame it as filling a gap. Suggested move: prior treatments either stipulate the boundary informally (Talbert, Kepplinger, GP) or operationalize *within* nonlegislative activities (Russo & Wiberg 2010 on question subtypes); none provide a portable boundary criterion. We propose one.
- [ ] **Cite Russo & Wiberg 2010 alongside Talbert/Kepplinger/GP** as the most adjacent prior operational move (they operationalize question subtypes; we operationalize the prior boundary).
- [ ] **One sentence on Palonen (2018, *Parliaments, Estates & Representation*)** as the nearest theoretical neighbor — ideal-type cut at the politics layer (representation/legislation/deliberation) vs. our procedural cut at the activity layer. Optional but strengthens APSR breadth signal. Skim Palonen 2024 (Redlich/Westminster procedure) before citing in case the newer paper does something operational.
- [ ] **Add the substantive "why this matters" paragraph** that's currently missing: bindingness of output constrains MPs' discretion to repurpose the activity; the three-function vocabulary (oversight/issue competition/obstruction) presupposes activities where that discretion exists. This converts the section from definitional housekeeping into a load-bearing theoretical move and explains why the framework doesn't apply to legislative debates.
- [ ] **Cut the Bryce 1921 epigraph and the decline-of-parliaments throat-clearing** at the section opening (lines 111–119). One motivating sentence is enough.
- [ ] **Compress the upsides paragraph** (lines 155–156) — keep all three (grey-area handling, dynamism, cross-system portability), but the third is now the *strongest* under the binding-output framing rather than the weakest. Lead with it.
- [ ] **Caption upgrade for the figure** — current "Conceptual map" is bland. Use a caption that names the criterion: "Classifying activities by the bindingness of their output" or similar.
- [ ] **Mermaid sizing** — set `out-width: 60%` and `fig-width: 4` as chunk options on the mermaid block so the diagram is narrower than the text column. Confirm mermaid → PDF works (Chromium/Playwright; consider `mermaid-format: png`).

### Function categories
- [ ] Derive categories from first principles (principal-agent, issue competition, procedural obstruction) rather than from the PQ literature specifically — the categories should feel inevitable before WPQs are mentioned
- [ ] Remove "temporary" from hypotheses
- [ ] Decide whether to keep or trim the obstruction section given empirical results (0.16% mean predicted probability, 18 argmax out of 47k WPQs — essentially nonexistent in Norwegian WPQs)
- [ ] Finalize H2a (partisan campaigning) — the paper admits uncertainty about how to test it
- [ ] Engage with broader debates: delegation theory beyond McCubbins & Schwartz, Mansbridge's four types of representation, party government literature
- [ ] Make explicit that existing strands *assume* explanatory dominance rather than claiming it — they test correlates of volume within a single theoretical lane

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
