#### LAME-DUCK CODING SAMPLE ####
# Builds the sample for a blind expert check of the lame-duck test
# (make_table_lameduck.R): does human coding show the same shift from issue
# competition to oversight after a lost renomination as the NorBERT predictions?
# The cross-coding found that the LLM labels move weight from personal
# representation into oversight, the direction of the lame-duck effect, and the
# 200 held-out questions contain no lame-duck questions, so the check needs its
# own sample.
#
# The sample is every lame-duck question (a loser's question on or after the
# nomination meeting; 98, as in the table) and, for each of the 19 MP-terms they
# come from, as many of the same MP's questions from before the meeting in that
# term, drawn at random. The before/after contrast is therefore within MP-term,
# as in the model. Questions already in the cross-coding sample are left out of
# the draw, so no question is coded twice. Treatment coding follows
# analyse_function_predictions.R exactly.
#
# Coders see the question text only, normalised as the LLM and NorBERT saw it,
# each in their own seeded order. Rowkeys are assigned after a shuffle, so they
# carry no information about treatment. The codebook is the cross-coding one.
#
# Usage: Rscript src/r/draw_lameduck_sample.R [path to wpqs.csv]  (default data/wpqs.csv)
# The corpus file's md5 goes into the draw log, so the copy used can be checked
# against the frozen one.
#
# Outputs: data/lameduck_coding/lameduck_sample.csv -- rowkey, qid, id, mp_id,
#            session_id, date, rep_election, meeting_date, lame_duck,
#            months_from_meeting, in_llm_sample, n_chars, text. Never shown to coders.
#          data/lameduck_coding/coder_order.csv -- coder, seed, position, rowkey
#          data/lameduck_coding/codebook.md -- copy of data/crosscoding/codebook.md
#          data/lameduck_coding/draw_log.txt

library(tidyverse)
library(jsonlite)

SEED        <- 382132
DRAW_SEED   <- SEED + 20   # pre-meeting questions
ROWKEY_SEED <- SEED + 21
# One seed per coder, fixed by name, so adding a coder never reshuffles the others.
CODERS      <- c(martigso = SEED + 22, solvebjo = SEED + 23)
ELECTION_YEARS <- c(1997, 2001, 2005, 2009, 2013, 2017, 2021, 2025)   # as in analyse_function_predictions.R
OUT_DIR     <- "data/lameduck_coding"
CORPUS_PATH <- commandArgs(trailingOnly = TRUE)[1]
if (is.na(CORPUS_PATH)) CORPUS_PATH <- "data/wpqs.csv"

# Same normalisation as draw_annotation_sample.R and make_train.R
normalize_text <- function(x) {
  x <- str_replace_all(x, "<br\\s*/?>", " ")
  x <- str_replace_all(x, "Tidligere innsendt spørsmål gjentas:", " ")
  x <- str_replace_all(x, "Spørsmål fra [^:]+:", " ")
  x <- str_squish(x)
  x <- gsub("NA$", "", x)
  str_squish(x)
}

# na = "": Nikolai Astrup's mp_id is the literal string "NA" (see README).
covariates <- read_csv("data/mp/question_covariates.csv", show_col_types = FALSE, na = "")
bridge <- read_csv("data/lameduck/mp_name_bridge.csv", show_col_types = FALSE, na = "") |>
  filter(!is.na(mp_id)) |>
  transmute(mp_id, election, meeting_date = as.Date(Meeting_ed),
            loser  = as.integer(win_lose == "loser"),
            period = match(election, ELECTION_YEARS) - 1)

losers <- covariates |>
  inner_join(bridge, by = c("mp_id", "period"), relationship = "many-to-one") |>
  filter(loser == 1) |>
  mutate(question_date = as.Date(date),
         lame_duck     = as.integer(question_date >= meeting_date),
         rep_election  = paste(mp_id, election, sep = "_"),
         months_from_meeting = as.numeric(question_date - meeting_date) / 30.44)

lame_ducks <- filter(losers, lame_duck == 1)
n_per_term <- count(lame_ducks, rep_election, name = "n_lame_duck")

crosscoded <- read_csv("data/crosscoding/crosscoding_sample.csv", show_col_types = FALSE)$id
pool <- losers |>
  filter(lame_duck == 0, !id %in% crosscoded) |>
  inner_join(n_per_term, by = "rep_election") |>
  arrange(rep_election, id)
stopifnot(all(count(pool, rep_election)$n >= n_per_term$n_lame_duck[match(count(pool, rep_election)$rep_election,
                                                                          n_per_term$rep_election)]))

set.seed(DRAW_SEED)
before <- pool |>
  group_by(rep_election) |>
  filter(sample(n()) <= first(n_lame_duck)) |>
  ungroup() |>
  select(-n_lame_duck)

corpus <- read_csv(CORPUS_PATH, show_col_types = FALSE, na = "",
                   col_select = c(id, question_from_id, text)) |>
  mutate(text = normalize_text(text))
llm_sample <- stream_in(file("data/annotation/annotation_sample.jsonl"), verbose = FALSE)$qid

set.seed(ROWKEY_SEED)
sample_df <- bind_rows(lame_ducks, before) |>
  inner_join(corpus, by = "id") |>
  slice_sample(prop = 1) |>
  transmute(rowkey = sprintf("ld%03d", row_number()),
            qid    = paste0(id, "_", question_from_id),
            id, mp_id, session_id, date = as.character(question_date), rep_election,
            meeting_date = as.character(meeting_date), lame_duck,
            months_from_meeting = round(months_from_meeting, 2),
            in_llm_sample = qid %in% llm_sample,
            n_chars = nchar(text), text)

stopifnot(nrow(sample_df) == 2 * nrow(lame_ducks), !anyDuplicated(sample_df$qid),
          all(str_remove(sample_df$qid, "^[0-9]+_") == sample_df$mp_id),
          !any(sample_df$id %in% crosscoded), all(nchar(sample_df$text) > 0))

coder_order <- imap(CODERS, \(seed, coder) {
  set.seed(seed)
  tibble(coder, seed, position = seq_len(nrow(sample_df)), rowkey = sample(sample_df$rowkey))
}) |>
  list_rbind()

dir.create(OUT_DIR, showWarnings = FALSE)
write_csv(sample_df, file.path(OUT_DIR, "lameduck_sample.csv"), na = "")
write_csv(coder_order, file.path(OUT_DIR, "coder_order.csv"))
invisible(file.copy("data/crosscoding/codebook.md", file.path(OUT_DIR, "codebook.md"), overwrite = TRUE))

log <- c(sprintf("drawn: %s", format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z")),
         sprintf("corpus: %s md5 %s", CORPUS_PATH, unname(tools::md5sum(CORPUS_PATH))),
         sprintf("MP-terms: %d | lame-duck questions: %d | before the meeting: %d",
                 n_distinct(sample_df$rep_election), sum(sample_df$lame_duck), sum(sample_df$lame_duck == 0)),
         sprintf("left out as already cross-coded: %d", sum(losers$id %in% crosscoded & losers$lame_duck == 0 &
                                                             losers$rep_election %in% n_per_term$rep_election)),
         sprintf("also in the LLM annotation sample: %d", sum(sample_df$in_llm_sample)),
         sprintf("text length (chars): median %d, total %d", as.integer(median(sample_df$n_chars)), sum(sample_df$n_chars)))
write_lines(log, file.path(OUT_DIR, "draw_log.txt"))
cat(log, sep = "\n")
