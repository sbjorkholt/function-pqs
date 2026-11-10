#### CROSS-CODING SAMPLE ####
# Builds the sample for the fresh blind double-coding in `@fig-pipeline`: the
# questions the NorBERT models held out from training. Only there can human codes
# be compared both with the LLM soft labels and with out-of-sample predictions.
#
# Coders see the question text only, exactly as the LLM saw it. Each coder gets
# the questions in their own seeded order, so that fatigue and drift do not fall
# on the same questions for every coder. The codebook is the SYSTEM section of
# the prompt the LLM draws used, without the JSON output instructions, which are
# about the model's reply format rather than the coding.
#
# Inputs:  data/crosscoding/heldout_ids.csv  (src/python/reconstruct_eval_split.py)
#          data/annotation/questions.jsonl
#          data/annotation/<version>/prompt.md
# Outputs: data/crosscoding/crosscoding_sample.csv -- rowkey, qid, id, mp_id,
#            session_id, hand_coded, n_chars, text. Never shown to coders.
#          data/crosscoding/coder_order.csv -- coder, seed, position, rowkey
#          data/crosscoding/codebook.md

library(tidyverse)
library(jsonlite)

SEED    <- 382132
# One seed per coder, fixed by name, so adding a coder never reshuffles the others.
CODERS  <- c(martigso = SEED + 1, solvebjo = SEED + 2)
OUT_DIR <- "data/crosscoding"
source("src/r/label_version.R")
PROMPT  <- version_path("prompt.md")

heldout <- read_csv(file.path(OUT_DIR, "heldout_ids.csv"), show_col_types = FALSE)

annotation_sample <- read_annotation_questions() |>
  filter(in_main_sample) |>
  select(qid, text, session_id, hand_coded)

# rowkey follows the order the split drew the questions in, which is random, so
# it carries no information about the question. It is plain ASCII, unlike qid.
crosscoding <- heldout |>
  mutate(rowkey = sprintf("cc%03d", row_number())) |>
  inner_join(annotation_sample, by = c("id" = "qid")) |>
  transmute(rowkey,
            qid        = id,
            id         = as.integer(str_extract(qid, "^[0-9]+")),
            mp_id      = str_remove(qid, "^[0-9]+_"),
            session_id, hand_coded,
            n_chars    = nchar(text),
            text)

stopifnot(nrow(crosscoding) == nrow(heldout), !anyDuplicated(crosscoding$qid))

coder_order <- imap(CODERS, \(seed, coder) {
  set.seed(seed)
  tibble(coder, seed, position = seq_len(nrow(crosscoding)),
         rowkey = sample(crosscoding$rowkey))
}) |>
  list_rbind()

codebook <- read_file(PROMPT) |>
  str_extract("(?s)## SYSTEM\\s*(.*?)\\s*### Output", group = 1) |>
  str_remove_all("<!-- SHUFFLE -->\\n")
stopifnot(!is.na(codebook), str_detect(codebook, "### Assignment"))

# na = "": Nikolai Astrup's mp_id is the literal string "NA" (see README).
write_csv(crosscoding, file.path(OUT_DIR, "crosscoding_sample.csv"), na = "")
write_csv(coder_order, file.path(OUT_DIR, "coder_order.csv"))
write_file(paste0(codebook, "\n"), file.path(OUT_DIR, "codebook.md"))

cat("questions:", nrow(crosscoding), "| sessions:", n_distinct(crosscoding$session_id),
    "| also hand-coded in Round 1:", sum(crosscoding$hand_coded), "\n")
cat("text length (chars): median", median(crosscoding$n_chars),
    " total", sum(crosscoding$n_chars), "\n")
cat("coders:", paste(names(CODERS), collapse = ", "), "\n")
