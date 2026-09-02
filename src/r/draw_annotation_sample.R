#### RANDOM SAMPLE FOR LLM ANNOTATION ####
# Draws the questions for the main annotation run: a simple random sample of the
# corpus, with no targeting of any kind. Every earlier hand-coded batch was either
# a hunt or an ad-hoc sample; this is the first properly random draw.
#
# Text is normalised exactly as make_train.R normalises training text (`<br/>`
# stripped, whitespace squished). That matters twice over: the pilot that
# validated the prompt contained no `<br/>` at all while 77% of the raw corpus
# does, and the NorBERT model is trained on normalised text.
#
# Output: data/annotation/annotation_sample.jsonl -- qid (composite file_id,
# joining to the rest of the pipeline) and text.

library(tidyverse)
library(jsonlite)

N_SAMPLE <- 2000
SEED     <- 382132
OUT_PATH <- "data/annotation/annotation_sample.jsonl"

# Same normalisation as make_train.R, so the annotator sees the training text.
normalize_text <- function(x) {
  x <- str_replace_all(x, "<br\\s*/?>", " ")
  x <- str_replace_all(x, "Tidligere innsendt spørsmål gjentas:", " ")
  x <- str_replace_all(x, "Spørsmål fra [^:]+:", " ")
  x <- str_squish(x)
  x <- gsub("NA$", "", x)
  str_squish(x)
}

corpus <- read_csv("data/wpqs.csv", show_col_types = FALSE,
                   col_select = c(id, question_from_id, session_id, text)) |>
  mutate(qid  = paste0(id, "_", question_from_id),
         text = normalize_text(text)) |>
  filter(!is.na(text), nchar(text) > 50)

cat("corpus after filtering:", nrow(corpus), "of 47295\n")
stopifnot(!any(duplicated(corpus$qid)))

set.seed(SEED)
drawn <- corpus |> slice_sample(n = N_SAMPLE)

# Flag overlap with the existing hand-coded set — those questions allow a direct
# human-vs-LLM comparison on identical text.
hand_coded <- read_csv("data/questions_soft_labels.csv", show_col_types = FALSE)$id
drawn <- drawn |> mutate(hand_coded = qid %in% hand_coded)

dir.create(dirname(OUT_PATH), showWarnings = FALSE, recursive = TRUE)
connection <- file(OUT_PATH, "w")
for (i in seq_len(nrow(drawn))) {
  writeLines(toJSON(list(qid  = drawn$qid[i],
                         text = drawn$text[i],
                         session_id = drawn$session_id[i],
                         hand_coded = drawn$hand_coded[i]), auto_unbox = TRUE),
             connection)
}
close(connection)

cat("drawn:", nrow(drawn), "->", OUT_PATH, "\n")
cat("overlapping the hand-coded set:", sum(drawn$hand_coded), "\n")
cat("sessions covered:", n_distinct(drawn$session_id), "\n")
cat("text length (chars): median", median(nchar(drawn$text)),
    " p99", round(quantile(nchar(drawn$text), 0.99)),
    " max", max(nchar(drawn$text)), "\n")
