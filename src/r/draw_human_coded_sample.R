#### HUMAN-CODED QUESTIONS FOR AGREEMENT MEASUREMENT ####
# Every question that carries a hand-coded label, prepared for annotation with the
# production prompt so that model-coder agreement can be measured on more than the
# 45 questions that happened to fall in the main random draw.
#
# This measures agreement more precisely; it does not improve the reference
# standard. The labels predate the current version of the framework, 60% of them
# come from a single coder, and three of the coded batches were keyword hunts
# rather than random draws. `coded_type` is carried through so agreement can be
# reported separately for each.
#
# Text is normalised exactly as draw_annotation_sample.R normalises it.
#
# Output: the hand-coded sample in data/annotation/questions.jsonl (in_human_coded_sample)

library(tidyverse)
library(jsonlite)

source("src/r/label_version.R")
OUT_PATH <- QUESTIONS_PATH

normalize_text <- function(x) {
  x <- str_replace_all(x, "<br\\s*/?>", " ")
  x <- str_replace_all(x, "Tidligere innsendt spørsmål gjentas:", " ")
  x <- str_replace_all(x, "Spørsmål fra [^:]+:", " ")
  x <- str_squish(x)
  x <- gsub("NA$", "", x)
  str_squish(x)
}

coded <- read_csv("data/manual_coding/questions_coded_with_text.csv", show_col_types = FALSE)

# One row per question: which coding batches touched it, and how many labels it has.
questions <- coded |>
  group_by(id) |>
  summarise(coded_types = paste(sort(unique(coded_type)), collapse = "+"),
            n_labels    = n(), .groups = "drop")

corpus <- read_csv("data/wpqs.csv", show_col_types = FALSE,
                   col_select = c(id, question_from_id, session_id, text)) |>
  mutate(qid = paste0(id, "_", question_from_id))

sample_out <- questions |>
  inner_join(corpus, by = c("id" = "qid")) |>
  transmute(qid = id, text = normalize_text(text), session_id,
            coded_types, n_labels) |>
  filter(!is.na(text), nchar(text) > 50)

cat("hand-coded questions:", nrow(questions),
    "| matched to corpus text:", nrow(sample_out), "\n")
cat("\nby coding batch:\n"); print(count(sample_out, coded_types, sort = TRUE), n = 20)

already <- read_annotation_questions() |> filter(in_main_sample) |> pull(qid)
cat("\nalready annotated in the main run:", sum(sample_out$qid %in% already), "\n")

write_annotation_sample(sample_out, "in_human_coded_sample")
cat("wrote", OUT_PATH, "\n")
