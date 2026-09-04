#### SOFT LABELS FROM LLM ANNOTATION ####
# Pools the per-draw annotation files into one distribution per question, in the
# same format make_soft_labels.R produces, so either source can feed training.
#
# Weighting mirrors the human scheme: a `main` code counts 1.0 and a `sub` code
# 0.4, summed across draws and normalised within each question. Repeated draws
# play the role multiple coders play in the human pipeline — agreement across
# draws concentrates mass, disagreement spreads it.
#
# Output: data/annotation/questions_soft_labels_llm.csv
#   id, account, infogather, persrep, partyrep, obstruct, text

library(tidyverse)
library(jsonlite)

CATEGORIES  <- c("account", "infogather", "persrep", "partyrep", "obstruct")
MAIN_WEIGHT <- 1.0
SUB_WEIGHT  <- 0.4
SAMPLE_PATH <- "data/annotation/annotation_sample.jsonl"
OUT_PATH    <- "data/annotation/questions_soft_labels_llm.csv"

# Pool one model's draws only. A bare annotations_* glob would mix models, which
# would silently blend two different annotators into one distribution.
MODEL_PREFIX <- "opus5"
annotation_files <- list.files("data/annotation",
                               pattern = sprintf("^annotations_%s_draw[0-9]+\\.jsonl$", MODEL_PREFIX),
                               full.names = TRUE)
stopifnot(length(annotation_files) > 0)
cat("pooling", length(annotation_files), "draws:\n  ",
    paste(basename(annotation_files), collapse = "\n   "), "\n")

annotations <- map(annotation_files, \(path) {
  stream_in(file(path), verbose = FALSE) |>
    as_tibble() |>
    mutate(main = map_chr(main, \(x) if (length(x) == 0) NA_character_ else as.character(x)[1]),
           sub  = map(sub, \(x) if (is.null(x)) character(0) else as.character(x)))
}) |> bind_rows()

unparsed <- sum(is.na(annotations$main))
if (unparsed) warning(unparsed, " annotations had no usable main category; dropped")
annotations <- filter(annotations, !is.na(main))

soft_labels <- bind_rows(
    transmute(annotations, id = qid, category = main, weight = MAIN_WEIGHT),
    annotations |> select(qid, sub) |> unnest_longer(sub) |>
      transmute(id = qid, category = sub, weight = SUB_WEIGHT)
  ) |>
  filter(!is.na(category)) |>
  group_by(id, category) |> summarise(weight = sum(weight), .groups = "drop") |>
  group_by(id) |> mutate(proportion = weight / sum(weight)) |> ungroup() |>
  select(id, category, proportion) |>
  pivot_wider(names_from = category, values_from = proportion, values_fill = 0)

for (category in CATEGORIES) {
  if (!category %in% names(soft_labels)) soft_labels[[category]] <- 0
}
soft_labels <- soft_labels |> select(id, all_of(CATEGORIES))
stopifnot(all(abs(rowSums(soft_labels[CATEGORIES]) - 1) < 1e-9))

question_text <- stream_in(file(SAMPLE_PATH), verbose = FALSE) |>
  as_tibble() |> select(id = qid, text)

soft_labels <- soft_labels |> left_join(question_text, by = "id") |> drop_na(text)
write_csv(soft_labels, OUT_PATH)

cat("\nquestions:", nrow(soft_labels), "->", OUT_PATH, "\n")
cat("category marginals:\n"); print(round(colMeans(soft_labels[CATEGORIES]), 4))
cat("\nquestions carrying mass on n categories:\n")
print(table(rowSums(soft_labels[CATEGORIES] > 0)))
