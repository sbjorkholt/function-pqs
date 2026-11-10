#### PER-CATEGORY AGREEMENT ON THE CROSS-CODED QUESTIONS ####
# How well do the LLM soft labels and the NorBERT predictions match the blind
# expert coding, category by category? Asked because two tests of partisan
# campaigning came out flat (manifesto salience, election cycle): is partyrep
# measured badly, or is the measure fine and the expectation wrong?
#
# The 200 questions were held out from NorBERT training, so the predictions are
# out of sample. Soft labels are main 1, sub 0.4, normalised, as in
# build_llm_soft_labels.R; the expert label averages the coders who coded the
# question (martigso on 200, solvebjo on 103).
#
# For each category:
#   mean share            -- level bias against the experts
#   correlation           -- Pearson, of the soft shares across questions
#   ranking (AUC)         -- chance that a question an expert gave this main label
#                            gets a higher share than one they did not (0.5 = chance)
#   main-label agreement  -- precision and recall of the argmax against expert mains
# The expert-vs-expert rows on the 103 double-coded questions are the ceiling.
#
# Output: printed only

library(tidyverse)
library(jsonlite)

CATEGORIES <- c("account", "infogather", "persrep", "partyrep", "obstruct")
SUB_WEIGHT <- 0.4
source("src/r/label_version.R")
PREDICTIONS_PATH <- version_path("proportions_norbert4xl_ldl_llm.csv")

soft_label <- function(tags, keys) {   # tags: one row per (keys, slot, category)
  tags |>
    mutate(weight = if_else(slot == "main", 1, SUB_WEIGHT)) |>
    group_by(across(all_of(c(keys, "category")))) |>
    summarise(weight = sum(weight), .groups = "drop") |>
    pivot_wider(names_from = category, values_from = weight, values_fill = 0) |>
    pivot_longer(-all_of(keys), names_to = "category", values_to = "weight") |>
    complete(nesting(!!!syms(keys)), category = CATEGORIES, fill = list(weight = 0)) |>
    group_by(across(all_of(keys))) |>
    mutate(share = weight / sum(weight)) |>
    ungroup() |>
    select(-weight)
}

## Experts ---------------------------------------------------------------------
expert_tags <- read_csv("data/crosscoding/crosscoding_labels.csv", show_col_types = FALSE) |>
  filter(labelled_by == coder, !is.na(done_at)) |>
  select(coder, qid, slot, category)
expert_by_coder <- soft_label(expert_tags, c("coder", "qid"))
expert <- expert_by_coder |> group_by(qid, category) |> summarise(expert = mean(share), .groups = "drop")
expert_main <- expert_tags |> filter(slot == "main") |> distinct(coder, qid, category) |> mutate(is_main = TRUE)

## LLM draws and NorBERT -------------------------------------------------------
llm_draws <- stream_in(file(version_path("labels.jsonl")), verbose = FALSE) |> as_tibble() |>
  select(qid, draw, main, sub) |>
  filter(qid %in% expert$qid)
llm_tags <- bind_rows(
  llm_draws |> transmute(qid, slot = "main", category = main),
  llm_draws |> select(qid, sub) |> unnest_longer(sub) |> transmute(qid, slot = "sub", category = sub)
) |> filter(category %in% CATEGORIES)
llm <- soft_label(llm_tags, "qid") |> rename(llm = share)

norbert <- read_csv(PREDICTIONS_PATH, show_col_types = FALSE) |>
  inner_join(read_csv("data/crosscoding/crosscoding_sample.csv", show_col_types = FALSE,
                      col_select = c(qid, id)), by = "id") |>
  pivot_longer(all_of(CATEGORIES), names_to = "category", values_to = "norbert") |>
  select(qid, category, norbert)

shares <- expert |> left_join(llm, by = c("qid", "category")) |> left_join(norbert, by = c("qid", "category"))
stopifnot(!anyNA(shares$norbert), n_distinct(shares$qid) == 200)
cat("questions:", n_distinct(shares$qid), "| with LLM draws:", n_distinct(llm$qid), "\n")

## Scores ----------------------------------------------------------------------
auc <- function(score, positive) {
  if (!any(positive) || all(positive)) return(NA_real_)
  ranks <- rank(score)
  (sum(ranks[positive]) - sum(positive) * (sum(positive) + 1) / 2) / (sum(positive) * sum(!positive))
}
# One row per expert main choice, so a question coded by both experts counts twice
choices <- expand_grid(distinct(expert_tags, coder, qid), category = CATEGORIES) |>
  left_join(expert_main, by = c("coder", "qid", "category")) |>
  mutate(is_main = replace_na(is_main, FALSE)) |>
  left_join(shares, by = c("qid", "category")) |>
  group_by(coder, qid) |>
  mutate(llm_argmax = llm == max(llm), norbert_argmax = norbert == max(norbert)) |>
  ungroup()

cat("\n=== Mean share: level bias ===\n")
print(shares |> group_by(category) |>
        summarise(expert = mean(expert), llm = mean(llm, na.rm = TRUE), norbert = mean(norbert)) |>
        mutate(across(where(is.numeric), \(x) round(x, 3))))

cat("\n=== Correlation of soft shares with the experts ===\n")
print(shares |> group_by(category) |>
        summarise(llm = cor(expert, llm, use = "complete.obs"), norbert = cor(expert, norbert)) |>
        mutate(across(where(is.numeric), \(x) round(x, 2))))

cat("\n=== Against expert main labels: ranking (AUC), precision and recall of the argmax ===\n")
print(choices |> group_by(category) |>
        summarise(expert_mains      = sum(is_main),
                  llm_auc           = auc(llm, is_main),
                  norbert_auc       = auc(norbert, is_main),
                  llm_precision     = sum(llm_argmax & is_main) / sum(llm_argmax),
                  llm_recall        = sum(llm_argmax & is_main) / sum(is_main),
                  norbert_precision = sum(norbert_argmax & is_main) / sum(norbert_argmax),
                  norbert_recall    = sum(norbert_argmax & is_main) / sum(is_main)) |>
        mutate(across(where(is.double), \(x) round(x, 2))), width = 200)

cat("\n=== Ceiling: the two experts against each other (double-coded questions) ===\n")
both <- expert_by_coder |> pivot_wider(names_from = coder, values_from = share) |> drop_na()
mains_wide <- expert_tags |> filter(slot == "main") |> distinct(coder, qid, category) |>
  pivot_wider(names_from = coder, values_from = category) |> drop_na()
cat("questions:", nrow(mains_wide), "| same main label:", round(mean(mains_wide$martigso == mains_wide$solvebjo), 2), "\n")
print(both |> group_by(category) |>
        summarise(correlation = cor(martigso, solvebjo), martigso = mean(martigso), solvebjo = mean(solvebjo)) |>
        left_join(map_dfr(CATEGORIES, \(cat_) tibble(
          category = cat_,
          mains_martigso = sum(mains_wide$martigso == cat_), mains_solvebjo = sum(mains_wide$solvebjo == cat_),
          both_main = sum(mains_wide$martigso == cat_ & mains_wide$solvebjo == cat_))), by = "category") |>
        mutate(across(where(is.double), \(x) round(x, 2))), width = 200)

cat("\n=== Where expert partyrep mains end up (argmax of each measure) ===\n")
partyrep_qids <- expert_main |> filter(category == "partyrep") |> distinct(qid)
print(shares |> semi_join(partyrep_qids, by = "qid") |>
        group_by(qid) |>
        summarise(llm_top = category[which.max(llm)], norbert_top = category[which.max(norbert)]) |>
        count(llm_top, norbert_top, sort = TRUE))
