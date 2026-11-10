# Selecting the sub weight for the LLM soft labels

Drafted 2026-10-30, during cross-coding and before any fit. The commit timestamp of this file is the record that the rule came before the result.

## What is being chosen

The LLM soft labels (`src/r/build_llm_soft_labels.R`) pool five draws per question. A main code counts 1.0 and a sub code counts `SUB_WEIGHT` = 0.4, summed and normalised within the question. For category *c*, with *m_c* the number of draws coding *c* as main and *s_c* the number coding it as sub,

    p_c(w) = (m_c + w * s_c) / sum_k (m_k + w * s_k)

Only the ratio between the two weights matters after normalisation, so the main weight stays at 1.0 and *w* is the single parameter. The value 0.4 was carried over from the human coding scheme and has no empirical basis for these labels.

## Target

We read a soft label as the distribution of readings a competent coder would give the question. The weight is therefore chosen so that *p(w)* best predicts which category an independent expert codes as main. Human sub codes are not part of the target, because a human soft label would itself depend on *w*.

## Data

- The cross-coding sample, the 200 questions held out from NorBERT training (`data/crosscoding/crosscoding_sample.csv`).
- Every main choice from both coders on questions ticked done with exactly one main. That is martigso on all 200 and solvebjo on the first 103 of her order, about 300 choices on 200 questions. Rule violations are fixed in doccano before the fit, not dropped.
- The LLM draws are `data/annotation/annotations_opus5_draw[0-9].jsonl`, the same draws as in training.

## Rule

1. **Criterion.** The primary criterion is the mean Brier score of *p(w)* against the expert's main choice, summed over the five categories. It is a proper scoring rule, and it needs no smoothing for categories no draw mentions. The secondary criterion is the mean log score after adding 0.01 to every category before normalising. It is reported but does not decide.
2. **Grid.** *w* runs from 0 to 1 in steps of 0.05. Here 0 means main codes only and 1 means mains and subs count equally.
3. **Estimate.** *w\** is the grid value with the lowest mean Brier score over all main choices. Its 95% interval comes from 2,000 bootstrap resamples of questions (not of choices), since questions coded by both coders give two correlated choices.
4. **Decision.** *w\** replaces 0.4 whether or not its interval includes 0.4.
5. **Cross-fitting.** The 200 questions are split into two halves by a fixed seed (382132 + 3). *w* is estimated on each half and scored on the other, and the out-of-fold scores are reported. This shows how much the in-sample fit flatters itself. The value used downstream is still *w\** from all 200.

## Check from the human data alone

On the questions both coders finished, for each ordered pair of coders (A, B):

- *r_main* = share of questions where B's main equals A's main.
- *r_sub* = share of A's sub categories that B codes as main.

For a single coder's soft label, *r_sub / r_main* estimates *w* without the LLM. It is reported next to *w\** with a bootstrap interval over questions. It does not enter the decision.

## After the choice

1. Set `SUB_WEIGHT` to *w\** in `src/r/build_llm_soft_labels.R` and rebuild the soft labels. The scoring scripts that hard-code 0.4 for LLM labels (`src/r/score_annotation_pilot.R`, `src/r/score_human_llm_agreement.R`) follow the same value.
2. Retrain NorBERT4 and NorBERT4-XL with the same held-out split (`src/python/reconstruct_eval_split.py`), hyperparameters and seeds as the 0.4 models, then predict the full corpus.
3. Rerun every downstream analysis at *w\** and report it next to the existing 0.4 results and an even-split specification. In the even split every tag counts the same. Each draw's tags share that draw's unit of mass equally (one main and two subs give 1/3 each), and the five draws are averaged. This drops the main/sub ranking, which is where the two coders disagreed most (main = main on 62% of shared questions, against 94% across main and sub). It needs a per-draw option in `src/r/build_llm_soft_labels.R`, which today pools weights across draws before normalising. No other values of *w* are run downstream unless they are added to this file before the fit.

## Order of work

1. Commit this file.
2. Finish the cross-coding (martigso to 200). Only aggregate agreement figures are looked at until then. No quantity that treats *w* as free has been or will be computed before this point.
3. Compute the fit and the human-only check in one script, written to read the committed rule.
4. Retrain and rerun as above.
