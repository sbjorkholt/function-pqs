#### AGREEMENT BETWEEN THE MODEL ANNOTATOR AND THE HUMAN CODERS ####
# Compares the production annotator (Opus 5, five draws, the prompt used for the
# main run) against every hand-coded question, on the 1,069 questions that carry
# human labels.
#
# Read this as a precision-improved version of the pilot comparison, not as
# independent validation. The human labels predate the current version of the
# framework, most questions were seen by one coder, and three of the coded batches
# were keyword hunts rather than random draws. Results are therefore reported
# separately by how a question was coded.
#
# Reports:
#   - exact agreement on the primary label, with Cohen's kappa
#   - whether the model's main-or-sub covers the human's primary label
#   - the same, split by coding provenance
#   - marginal distributions over the primary label
#   - divergence between the two pooled soft-label distributions
#
# Usage: Rscript src/r/score_human_llm_agreement.R

library(tidyverse)
library(jsonlite)

CATEGORIES  <- c("account", "infogather", "persrep", "partyrep", "obstruct")
MAIN_WEIGHT <- 1.0    # matches build_llm_soft_labels.R
SUB_WEIGHT  <- 0.4
source("src/r/label_version.R")
ANNOTATIONS <- version_path("labels_humancoded.jsonl")

# Same weights make_soft_labels.R uses for the human side.
human_weights <- tibble(
  coded_type = c("ra_main", "ra_sub", "researcher_main", "researcher_sub",
                 "main_partisan_targeting", "main_persrep_targeting",
                 "sub_persrep_targeting"),
  weight     = c(1.00, 0.40, 1.50, 0.60, 1.50, 1.50, 0.60)
)

coded <- read_csv("data/manual_coding/questions_coded_with_text.csv", show_col_types = FALSE) |>
  left_join(human_weights, by = "coded_type")

draws <- stream_in(file(ANNOTATIONS), verbose = FALSE) |>
  as_tibble() |>
  mutate(main = map_chr(main, \(x) if (length(x) == 0) NA_character_ else as.character(x)[1]),
         sub  = map(sub, \(x) if (is.null(x)) character(0) else as.character(x))) |>
  filter(!is.na(main))

cat("annotations:", nrow(draws), "over", n_distinct(draws$qid), "questions\n")

## Human reference ----------------------------------------------------------
# A question's primary human label is the modal primary label across its coders;
# `covered` is every category any coder used in either slot.
human <- coded |>
  group_by(id) |>
  summarise(
    human_main = { primary <- type[str_detect(coded_type, "main")]
                   if (!length(primary)) NA_character_ else names(which.max(table(primary))) },
    covered    = list(unique(type)),
    n_coders   = sum(str_detect(coded_type, "main")),
    unanimous  = { primary <- type[str_detect(coded_type, "main")]
                   length(primary) > 1 && n_distinct(primary) == 1 },
    provenance = case_when(
      any(str_detect(coded_type, "targeting"))            ~ "keyword hunt",
      sum(str_detect(coded_type, "main")) > 1 &&
        n_distinct(type[str_detect(coded_type, "main")]) == 1 ~ "coders agreed",
      sum(str_detect(coded_type, "main")) > 1             ~ "coders split",
      TRUE                                                ~ "single coder"),
    .groups = "drop") |>
  filter(!is.na(human_main))

## Per-draw agreement -------------------------------------------------------
agreement <- draws |>
  inner_join(human, by = c("qid" = "id")) |>
  mutate(exact   = main == human_main,
         covers  = pmap_lgl(list(main, sub, human_main), \(m, s, h) h %in% c(m, s)),
         n_sub   = map_int(sub, length))

cohens_kappa <- function(a, b) {
  lv <- union(unique(a), unique(b))
  observed <- mean(a == b)
  expected <- sum(map_dbl(lv, \(l) mean(a == l) * mean(b == l)))
  (observed - expected) / (1 - expected)
}

cat("\n=== agreement on the primary label ===\n")
print(agreement |>
  group_by(provenance) |>
  summarise(questions = n_distinct(qid), draws = n(),
            exact     = round(mean(exact), 3),
            kappa     = round(cohens_kappa(main, human_main), 3),
            covers_human_main = round(mean(covers), 3),
            sub_per_question  = round(mean(n_sub), 2), .groups = "drop") |>
  arrange(desc(questions)))

cat("\nall questions pooled:\n")
cat(sprintf("  exact %.3f | kappa %.3f | main-or-sub covers human main %.3f\n",
            mean(agreement$exact), cohens_kappa(agreement$main, agreement$human_main),
            mean(agreement$covers)))

cat("\n=== distribution over the primary label ===\n")
randomly_sampled <- filter(agreement, provenance != "keyword hunt")
distribution <- full_join(
  randomly_sampled |> count(category = main) |> transmute(category, model = n / sum(n)),
  randomly_sampled |> distinct(qid, human_main) |> count(category = human_main) |>
    transmute(category, human = n / sum(n)),
  by = "category") |>
  mutate(across(where(is.numeric), \(x) replace_na(x, 0)))
print(distribution |> mutate(across(where(is.numeric), \(x) round(x, 3))))
cat(sprintf("total absolute deviation (keyword hunts excluded): %.3f\n",
            sum(abs(distribution$model - distribution$human))))

## Soft-label comparison ----------------------------------------------------
# The paper's measure is the pooled distribution, not the argmax, so this is the
# comparison that matches what the labels are actually used for.
cat("\n=== pooled soft labels ===\n")
model_soft <- bind_rows(
    transmute(draws, id = qid, category = main, weight = MAIN_WEIGHT),
    draws |> select(id = qid, sub) |> unnest_longer(sub) |>
      transmute(id, category = sub, weight = SUB_WEIGHT)) |>
  filter(!is.na(category)) |>
  group_by(id, category) |> summarise(weight = sum(weight), .groups = "drop") |>
  group_by(id) |> mutate(model = weight / sum(weight)) |> ungroup() |> select(-weight)

human_soft <- coded |>
  group_by(id) |> mutate(w = weight / sum(weight)) |> ungroup() |>
  group_by(id, category = type) |> summarise(human = sum(w), .groups = "drop")

scored_ids <- human$id
paired <- full_join(model_soft, human_soft, by = c("id", "category")) |>
  filter(id %in% scored_ids) |>
  mutate(across(c(model, human), \(x) replace_na(x, 0))) |>
  complete(id, category = CATEGORIES, fill = list(model = 0, human = 0))

js_divergence <- function(p, q) {
  p <- pmax(p, 1e-12); q <- pmax(q, 1e-12); m <- (p + q) / 2
  0.5 * sum(p * log(p / m)) + 0.5 * sum(q * log(q / m))
}

per_question <- paired |> group_by(id) |>
  summarise(js = js_divergence(model, human), mae = mean(abs(model - human)), .groups = "drop") |>
  left_join(human |> select(id, provenance), by = "id") |> filter(!is.na(provenance))

print(per_question |> group_by(provenance) |>
      summarise(questions = n(), mean_js = round(mean(js), 4),
                mean_mae = round(mean(mae), 4), .groups = "drop") |>
      arrange(desc(questions)))
cat(sprintf("\nall questions: mean JS %.4f | mean MAE %.4f\n",
            mean(per_question$js), mean(per_question$mae)))

cat("\ncorpus-level marginals of the two soft-label sets:\n")
print(paired |> group_by(category) |> summarise(model = round(mean(model), 3),
                                                human = round(mean(human), 3), .groups = "drop"))
