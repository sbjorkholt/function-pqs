# Revision plan

## Core argument

The paper intervenes in a 40-year empirical literature on nonlegislative activities (McCubbins & Schwartz → Ogul → Wiberg → modern PQ research). Existing work picks a theoretical lane (oversight, representation, obstruction) and tests volume correlates within it, *assuming* explanatory dominance of one function. Volume tells you nothing about function, and single-label classification imposes the same assumption methodologically.

Two contributions:
1. **Framework**: synthesize three siloed strands into a unified scheme; functions coexist within individual questions
2. **Measurement**: LDL encodes the theoretical claim — the measurement captures simultaneous functions rather than forcing a single label

## Framing: single-case generalizability

Norway is the proof of concept, not the scope. Single-case is a strength: institutional variation across countries confounds when validating a new measurement. Generalization comes from others applying the framework and pipeline. Any language with a BERT model and any institution with text can use this approach.

## Literature positioning

- No direct competitor for multi-function classification of PQs
- Maricut-Akbik (2021, EJPR) closest — Q&A framework for oversight effectiveness — but different unit (Q-A pairs) and goal (effectiveness, not function)
- Harmening (2026, LSQ) is the closest recent precursor on multifunctionality; addressed as endpoint of lit review (see session notes below)
- LDL not previously used in political science text classification
- Existing BERT-based PQ work classifies by *topic* (Abercrombie & Batista-Navarro 2020), not function
- The assumed-explanatory-dominance critique should be front and center

## 1. Introduction

### Lines 66–83 (opening + WPQ example)
Substantively done.

- [ ] **Verify LDL prediction for qnid=81169** before relying on it as the canonical multi-function example. Want non-trivial issue-competition + obstruction probability mass.

### Contribution paragraphs (lines 85–91)
- [x] **Terminology**: line 86 says *"obstructionism"*, lines 76, 91 use *"obstruction"*. Pick one.
- [x] **Methods sentence at line 88** — expand: *"single NorBERT4 trained with Label Distribution Learning to predict the soft-label distribution across categories"*. Drop "LLM."
- [ ] **Sub-distinctions** — line 86 keeps active/reactive oversight and self/party promotion. Decide whether to preview structure or keep intro lean.
- [x] **Subject-verb at line 91**: *"our pipeline correctly identify"* → *"identifies"*.

### `[TBD!]` blocks (lines 94, 97)
- [ ] **Implications paragraph** — what changes when we stop assuming single functions?
- [ ] **Progress-of-paper paragraph** — standard end-of-intro roadmap.

### Other intro work
- [ ] Update findings (line 91) with actual estimates
- [ ] Finalize `[Under construction]` / `fixme` notes (line 65)
- [ ] Frame contribution as measurement intervention in one of the discipline's oldest empirical literatures

## 2. Theoretical framework (§2)

Structure: `# Theoretical framework` → `## Scope: (Non)legislative activities` → `## Functions of nonlegislative activities` + three function subsections. Scope section reframe **done**. R&W positioning at line 151 **done**. Lit review at 154–160 **done** (oversight / issue competition / obstruction strands). Harmening engagement at 163 **done**. Table renamed to typology **done**.

### Scope subsection (§2.1)
- [ ] **One sentence on Palonen (2018)** as nearest theoretical neighbor — ideal-type cut at politics layer vs. our procedural cut at activity layer. Skim Palonen 2024 first.
- [ ] **Caption upgrade for `fig-lanla`** — name the criterion (e.g., "Recognition procedure for classifying activities by bindingness of output").
- [ ] **Mermaid → PDF rendering** — verify clean render.
- [ ] **Filibuster scope clarification (§2.1 sentence)** — activity-type and function are independent dimensions. The obstruction lit review at line 160 already mentions the filibuster as the legislative example, but §2.1 still needs an explicit sentence noting that filibuster-as-activity is legislative under our criterion while obstruction-as-function travels to nonlegislative tools.
- [ ] **One-line acknowledgment at line 207** that the filibuster is invoked as the *conceptual origin* of obstruction-as-function, not as an in-scope case.

### Function-categories subsection (§2.2)
- [ ] Derive categories from first principles (principal-agent, issue competition, procedural obstruction) rather than from PQ literature
- [ ] Remove "temporary" from hypotheses
- [ ] Decide whether to keep/trim obstruction given empirical results (0.16% mean predicted prob, 18 argmax / 47k WPQs)
- [ ] Finalize H2a (partisan campaigning)
- [ ] Engage broader debates: delegation theory beyond McCubbins & Schwartz, Mansbridge's four types of representation, party government literature
- [ ] Make explicit that existing strands *assume* explanatory dominance rather than claim it

### Defending the framework against exhaustiveness pushback
- [ ] **§2.2 opener** — one sentence noting each top-level category has sub-structure capturing finer distinctions, with forward-reference to appendix mapping (Wiberg/Koura → three categories).
- [ ] **When each function is introduced** — short pass-through naming what prior-literature concepts it absorbs (issue competition absorbs Saalfeld 2011 / Martin 2011 substantive constituency representation; oversight absorbs Bailer 2011 information-gathering and Hoehmann 2020 / Martin 2019 coalition oversight).
- [ ] **Reconcile "exhaustively capture" vs. "unified"** language between bridging paragraph and framework opener. Pick one.

### Residual fixes in §2.2 lit review
- [ ] Line 160: "different forms for which obstruction may take" → "different forms obstruction may take" (drop "for which")
- [ ] Line 160: "U.S Senate" → "U.S. Senate"
- [ ] **Table obstruction row**: type "Cost-imposing" + label "Obstruction" leaves the label uninformative (just repeats function name). Change label to "Response-cost imposition" or similar to keep symmetry with other rows.
- [ ] Add new citations to `refs.bib`: Louwerse 2019 (*Political Studies*), Sieberer et al. 2020 (*EJPR*) if not already present, Bell 2018 if not already present, Harmening 2026 (LSQ).

## 3. How to measure functions of nonlegislative activities (§3)

Structure set: heavy intro → `## Soft labels` → `## Label Distribution Learning` → `## Modelling`. **Content needs writing.**

### Section-intro
- [ ] State measurement problem: nonlegislative activities serve multiple functions simultaneously. Single-label classification discards this.

### Soft labels (§3.1)
- [ ] CAP-style single-label coding requires coders to pick or invent rules in multi-function cases — destroys information.
- [ ] Describe soft label construction (main_agree=1.0, sub_agree=0.5, cross_agree=0.75, single_coder=0.75, targeting weights=0.85/0.40). Frame inter-coder disagreement as input, not limitation.

### Label Distribution Learning (§3.2)
- [ ] Explain LDL as learning method on soft labels.
- [ ] Loss function (KL-divergence) and what it accomplishes.
- [ ] Measurement *encodes* the theoretical claim.

### Modelling (§3.3)
- [ ] Justify transformers: function inference requires context, sub-text, political register.
- [ ] Keep §3.3 general — specific model (NorBERT4-large) goes to §4.
- [ ] Remove footnote about needing a cluster.

## 4. Application: WPQs in the Storting (§4)

Structure: `## Classification scheme for WPQs` → `## Data` → `## Manual coding` → `## NorBERT`. **Content needs writing.**

- [ ] Frame as replicable pipeline; emphasize portability.
- [ ] Update WPQ count (47,295 not 34,649) and training data count (990 not 805).
- [ ] Describe NorBERT4-large: architecture, training, hyperparameters.
- [ ] Report JS divergence (0.155) and MAE (0.11) instead of per-model accuracy.

## 5. Analysis: What functions are used when? (§5)

Structure set: `## Coalition partner oversight` → `## Electoral cycle and issue competition` → `## Subtle obstruction patterns`. **Content needs writing.**

- [ ] Generate new distribution figures from `data/proportions_norbert4_ldl.csv`
- [ ] Re-run regressions with new predicted proportions
- [ ] Uncomment and update table/figure references
- [ ] Write up results per subsection
- [ ] Dig for surprising findings (function flips, government-party WPQs not predicted by existing theories)
- [ ] Report face validity
- [ ] Address near-zero obstruction: institutional or measurement artifact?

## 6. Independent variables
- [ ] Gather data for H1a (coalition divergence) and H1b (committee expertise) or drop/reformulate

## 7. Discussion
- [ ] Write it
- [ ] Lay out expectations for systems with different institutional designs
- [ ] Frame Norway as clean validation case
- [ ] Connect back to the 40-year literature

## 8. Validation
- [ ] Run 4-category model without obstruction (`validation/train_norbert4_no_obstruct.py`)
- [ ] Run prediction with 4-category model (`validation/predict_norbert4_no_obstruct.py`)
- [ ] Consider validation with different soft label weights
- [ ] Compare 5-category and 4-category predictions

## 9. Cleanup
- [ ] Fill in keywords
- [ ] Update `run_order.md` for `src/` paths and stages 6-8
- [ ] Remove commented-out old figures/tables
- [ ] Set up GitHub repo with `.gitignore` for large files
- [ ] Fix Quarto rendering to PDF (currently defaults to docx in Sublime)
- [ ] **Bib fix:** `Bryce1921` author field `{Bryce, James Bryce}` → `{Bryce, James}` (canonical: `{Bryce, James, 1838-1922}`).

## 10. Appendix
- [ ] Wire in `tables/criterion_applied.qmd` via `{{< include tables/criterion_applied.qmd >}}` so `@tbl-criterion-applied` resolves.
- [ ] **Build Wiberg/Koura → three-categories mapping table** — load-bearing artifact for the exhaustiveness defense.
- [ ] Function-vs-motivation conceptual table — probably not needed; one sentence does the work.

---

## Session decisions: 2026-05-02

### R&W positioning at line 151 (done)
- Treat function as system-level relationship (R&W definition); explicitly distinct from motivation/intent
- Frame our work as **extension** of R&W, not departure: R&W reject one-procedure-one-function at the procedure level; we push the rejection to the instance level (a single instance can serve multiple functions)
- "Hold the nonlegislative activity constant" → variation across systems *and* within
- Footnote on terminology: R&W use *procedure*; we use *activity* to widen scope to the institutional setting

### Terminology: "procedure" vs. "institutional setting" vs. "arena"
- **"Procedure"** = R&W's term, technically narrower (rule-bound process). Use when in direct dialogue with R&W.
- **"Institutional setting"** / **"institution"** = broader; encompasses rules + conventions + venue. Default term elsewhere. Matches vocabulary of Søyland 2022 (CEUR DiPaDA paper).
- **"Arena"** = Scandinavian usage is loose and works for the broader meaning, but reads spatially in Anglo legislative studies. Avoid as primary term in international-audience paper; OK for occasional variation.

### Harmening (2026, LSQ) engagement (drafted at line 163)
- **Where**: as the *endpoint* of the literature review, not directly after 151. The arc (oversight strand → representation/issue ownership → obstruction → Harmening as the strongest recent multifunctionality move) culminates in him.
- **How** (non-hostile): credit him for recognizing multifunctionality, then mark daylight via:
  1. **Function vs. motivation**: Harmening slides into motivational/intent language ("opposition MPs employ geo-PQs to criticize"); we hold function as system-level, independent of MP intent. *(Reserved for issue competition section.)*
  2. **Scope**: he studies geo-PQs (sub-type of one type of nonlegislative activity); our framework is portable across nonlegislative activities.
  3. **Operationalization**: his binary critical/non-critical mapping collapses multifunctionality back into single-label-per-question; multifunctionality lives only at MP-level aggregation. We measure multiple co-existing functions per instance via LDL. *(Drafted at line 163.)*
  4. **Typology**: his control/representation dichotomy excludes issue competition and obstruction.
- Don't bury him; don't trash him. Position as the immediate precursor we extend past.

### Lit review paragraphs at 154–160 (done)
- Reframed "no agreement" as "scattered emphasis"
- Information gathering and accountability now grouped under a single oversight paragraph (correctly reflecting the framework's collapse of these into sub-types)
- Added obstruction strand at line 160: cites Wawro 2010 (filibuster as conceptual origin), Louwerse & Otjes 2019 (response-cost imposition by Dutch populists, closest empirical analogue), Sieberer et al. 2020 (institutional response to obstruction), Bell 2018 (descriptive cross-national overview)
- Honest framing: empirical obstruction-via-nonlegislative-activities literature is genuinely thin, and the paper fills a real gap

### Generalizability paragraph at line 186 (pending)
Add a paragraph noting that adjacent literatures have made parallel function-flavored arguments without unified vocabulary:
- Speeches: Proksch & Slapin (2012, 2015), Slapin et al. (2018 *APSR* on grandstanding), Fernandes/Debus/Bäck (2021 *EJPR* "Unpacking the politics of legislative debates")
- PMBs: Bräuninger, Brunner & Däubler (2012 *EJPR*), Däubler (2016 *LSQ*), Cavari et al. (2023)
- Committee hearings: Lewallen (2020 book), Ban, Park & You (2023 *APSR*); also Mickler 2018 *JLS*, Strøm 1998 *JLS*, Mattson & Strøm 1995 (in Döring volume) for oversight/PA framing
- Obstruction: Sieberer et al. (2020 *EJPR*) — already cited at line 160
- Thin strands worth flagging as gaps: interpellations as distinct from PQs, petitions, motions/resolutions

Key analytical claim: the *word* "function" is largely absent from these strands — they use "purposes," "signalling," "position-taking," "agenda-setting." Our framework provides terminological consolidation.

- [ ] Verify which of these are already in `refs.bib` before adding (Proksch & Slapin 2015, Slapin 2018, Bäck/Debus pieces likely already there).

### Table redesign (done, partial)
- Renamed caption from "Overarching classification scheme" to "Typology of nonlegislative activity functions" — "typology" allows multi-membership; "classification" implied single-label assignment that contradicts the measurement claim
- Removed citation column from the table to keep it scannable; full theoretical/empirical mapping pushed to the appendix table (still to be built)
- **Pending**: obstruction row is uninformative as currently written (type "Cost-imposing" / label "Obstruction" — label just repeats function name). Change label to "Response-cost imposition" or similar to maintain the more-specific-than-type pattern of other rows.

## Session decisions: 2026-05-03

### Filibuster as boundary case (decided, partially implemented)
- The filibuster fails the policy-production criterion (it prevents policy) but passes the "used in legislative process" criterion (extended plenary debate). Two definitions in the paper point opposite directions.
- **Decision**: option 1 — bite the bullet. Activity-type and function are independent dimensions. The filibuster is a *legislative* activity-type; the *obstruction* function it inspired travels to nonlegislative activities (WPQs). One sentence in §2.1 + one-line at line 207 to mark this.
- **Status**: line 160 in the lit review now treats filibuster as the legislative origin of obstruction empirics, which handles part of this. The §2.1 explicit clarification and line 207 acknowledgment are still pending (see §2.1 to-dos).

### Erskine May / Bell circular obstruction definition
- The classic Erskine May definition ("uses parliamentary procedures for the purpose of obstructing") is partially circular but has non-trivial content (within rules; uses procedural tools; intent-based).
- The intent-based core means obstruction is genuinely hard to measure directly. The paper's indirect approach (degraded substantive content as proxy) can be framed as the best available operationalization given a definitional constraint that's been baked in for 180 years — turn the limitation into a contribution.

### New citations added or to add
Already added at line 160: `@Wawro2010`, `@Louwerse2019`, `@Sieberer2020`, `@Bell2018`. Verify all are present in `refs.bib` with correct fields.

For the generalizability paragraph (still pending):
- Mickler 2018 *JLS* "Committee Autonomy in Parliamentary Systems" (DOI: 10.1080/13572334.2017.1359941)
- Strøm 1998 *JLS* "Parliamentary Committees in European Democracies" (DOI: 10.1080/13572339808420538)
- Mattson & Strøm 1995 in Döring (ed.) *Parliaments and Majority Rule in Western Europe*, pp. 249–307
