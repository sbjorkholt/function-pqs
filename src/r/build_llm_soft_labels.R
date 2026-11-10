#### SOFT LABELS FROM LLM ANNOTATION ####
# Pools the per-draw annotation files into one distribution per question, in the
# same format make_soft_labels.R produces, so either source can feed training.
#
# Weighting mirrors the human scheme: a `main` code counts 1.0 and a `sub` code
# 0.4, summed across draws and normalised within each question. Repeated draws
# play the role multiple coders play in the human pipeline — agreement across
# draws concentrates mass, disagreement spreads it.
#
# The even split (`Rscript src/r/build_llm_soft_labels.R even`) drops the main/sub
# ranking: each draw's tags share that draw's unit of mass equally, and the
# draws are averaged. It is the robustness spec in
# src/r/validation/weight_selection_plan.md.
#
# Output: data/annotation/<version>/soft_labels.csv (weighted, the default)
#         data/annotation/<version>/soft_labels_even.csv (even split)
#         Columns: id and the five category shares. The text is in data/annotation/questions.jsonl.
#   id, account, infogather, persrep, partyrep, obstruct, text

library(tidyverse)
library(jsonlite)

SPEC <- commandArgs(trailingOnly = TRUE)[1]
if (is.na(SPEC)) SPEC <- "weighted"
stopifnot(SPEC %in% c("weighted", "even"))

CATEGORIES  <- c("account", "infogather", "persrep", "partyrep", "obstruct")
MAIN_WEIGHT <- 1.0
SUB_WEIGHT  <- 0.4
source("src/r/label_version.R")
OUT_PATH    <- c(weighted = version_path("soft_labels.csv"),
                 even     = version_path("soft_labels_even.csv"))[[SPEC]]

# labels.jsonl holds the main run only; other runs under the same prompt (the
# hand-coded questions, the Sonnet comparison) are in their own files, so two
# annotators are never blended into one distribution.
annotations <- stream_in(file(version_path("labels.jsonl")), verbose = FALSE) |>
  as_tibble() |>
  mutate(main = map_chr(main, \(x) if (length(x) == 0) NA_character_ else as.character(x)[1]),
         sub  = map(sub, \(x) if (is.null(x)) character(0) else as.character(x)))
stopifnot(n_distinct(annotations$model) == 1)
cat("pooling", n_distinct(annotations$draw), "draws from", version_path("labels.jsonl"), "\n")

unparsed <- sum(is.na(annotations$main))
if (unparsed) warning(unparsed, " annotations had no usable main category; dropped")
annotations <- filter(annotations, !is.na(main))
stopifnot(!anyDuplicated(annotations[c("qid", "draw")]))

tags <- bind_rows(
    transmute(annotations, id = qid, draw, category = main, weight = MAIN_WEIGHT),
    annotations |> select(qid, draw, sub) |> unnest_longer(sub) |>
      transmute(id = qid, draw, category = sub, weight = SUB_WEIGHT)
  ) |>
  filter(!is.na(category))

# Each draw sums to one, so normalising within the question averages the draws
if (SPEC == "even") {
  tags <- tags |>
    distinct(id, draw, category) |>
    group_by(id, draw) |> mutate(weight = 1 / n()) |> ungroup()
}

soft_labels <- tags |>
  group_by(id, category) |> summarise(weight = sum(weight), .groups = "drop") |>
  group_by(id) |> mutate(proportion = weight / sum(weight)) |> ungroup() |>
  select(id, category, proportion) |>
  pivot_wider(names_from = category, values_from = proportion, values_fill = 0)

for (category in CATEGORIES) {
  if (!category %in% names(soft_labels)) soft_labels[[category]] <- 0
}
soft_labels <- soft_labels |> select(id, all_of(CATEGORIES))
stopifnot(all(abs(rowSums(soft_labels[CATEGORIES]) - 1) < 1e-9))

# Only questions of the main sample are training data
main_sample <- read_annotation_questions() |> filter(in_main_sample) |> pull(qid)
soft_labels <- soft_labels |> filter(id %in% main_sample)
write_csv(soft_labels, OUT_PATH)

cat("\nquestions:", nrow(soft_labels), "->", OUT_PATH, "\n")
cat("category marginals:\n"); print(round(colMeans(soft_labels[CATEGORIES]), 4))
cat("\nquestions carrying mass on n categories:\n")
print(table(rowSums(soft_labels[CATEGORIES] > 0)))
