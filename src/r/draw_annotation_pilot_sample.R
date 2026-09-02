#### PILOT SAMPLE FOR LLM ANNOTATION ####
# Draws a random sample of hand-coded questions to validate LLM annotation against.
#
# Only sample1-4 are eligible. sample5, sample6 and persrep_top are targeted hunts
# (selected on obstruction/party cues, party-name regex, and place-name matching
# respectively), so including them would bias the comparison toward whatever the
# hunt selected on.
#
# Output: data/pilot/pilot_sample.jsonl -- one record per question with the
# text, the human main/sub codings, and how many coders saw it.

library(tidyverse)
library(jsonlite)

N_SAMPLE  <- 100
SEED      <- 382132
OUT_PATH  <- "data/pilot/pilot_sample.jsonl"

coder_files <- list.files("data/manual_coding", pattern = "\\.csv$",
                          recursive = TRUE, full.names = TRUE)
coder_files <- coder_files[grepl("sample[1-4]/", coder_files)]

codings <- map(coder_files, \(f) {
  read_csv(f, show_col_types = FALSE, name_repair = "unique_quiet") |>
    mutate(across(everything(), as.character)) |>
    select(any_of(c("coder", "main", "sub", "text")))
}) |>
  bind_rows() |>
  filter(!is.na(main), main != "", !is.na(text), nchar(text) > 50)

# One row per question, carrying every coder's judgement.
per_question <- codings |>
  group_by(text) |>
  summarise(
    n_coders   = n(),
    coders     = paste(sort(coder), collapse = ","),
    human_main = paste(main, collapse = " | "),
    human_sub  = paste(replace_na(sub, ""), collapse = " | "),
    .groups    = "drop"
  )

set.seed(SEED)
drawn <- per_question |>
  slice_sample(n = N_SAMPLE) |>
  mutate(qid = sprintf("q%03d", row_number()))

dir.create(dirname(OUT_PATH), showWarnings = FALSE, recursive = TRUE)
connection <- file(OUT_PATH, "w")
for (i in seq_len(nrow(drawn))) {
  writeLines(toJSON(as.list(drawn[i, ]), auto_unbox = TRUE), connection)
}
close(connection)

cat("eligible questions:", nrow(per_question), "\n")
cat("drawn:", nrow(drawn), "->", OUT_PATH, "\n")
cat("coders per question:\n"); print(table(drawn$n_coders))
