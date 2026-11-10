#### LABEL VERSION ####
# Everything that depends on the annotation prompt lives in one folder per prompt
# version, data/annotation/<version>/:
#   prompt.md                              the prompt
#   labels.jsonl                           LLM labels: qid, draw, main, sub (all draws)
#   labels_humancoded.jsonl, ...           other annotation runs under the same prompt
#   batches/                               the batch records of those runs
#   soft_labels.csv                        pooled soft labels: id and the five shares
#   norbert4*_ldl_llm/                     trained models
#   proportions_norbert4*_ldl_llm.csv      corpus predictions
#   rounds/<n>/                            prompt.md and labels.jsonl of each test round
#
# The question texts are stored once, in data/annotation/questions.jsonl (qid, text,
# session_id, and which sample a question belongs to). Label files carry ids only.
#
# Scripts source this file and build paths with version_path(), so one setting
# switches the whole pipeline. To run a script on another version:
#   LABEL_VERSION=v2 Rscript src/r/build_llm_soft_labels.R
# The same default is set in src/python/label_version.py and src/run_model_comparison.sh.

LABEL_VERSION  <- Sys.getenv("LABEL_VERSION", unset = "v1")
QUESTIONS_PATH <- "data/annotation/questions.jsonl"
version_path   <- function(...) file.path("data", "annotation", LABEL_VERSION, ...)

read_annotation_questions <- function() {
  tibble::as_tibble(jsonlite::stream_in(file(QUESTIONS_PATH), verbose = FALSE))
}

# Puts one sample into the questions file. `flag` is the sample's membership column
# (in_main_sample or in_human_coded_sample); any other columns of `sample_rows`
# beyond qid, text and session_id belong to that sample and are replaced with it.
# Questions that end up in no sample are dropped.
write_annotation_sample <- function(sample_rows, flag) {
  shared <- c("qid", "text", "session_id")
  own_columns <- c(flag, setdiff(names(sample_rows), shared))
  existing <- if (file.exists(QUESTIONS_PATH)) read_annotation_questions() else
    tibble::tibble(qid = character(), text = character(), session_id = character())
  merged <- dplyr::full_join(dplyr::select(existing, -dplyr::any_of(own_columns)),
                             dplyr::mutate(sample_rows, "{flag}" := TRUE), by = shared) |>
    dplyr::mutate(dplyr::across(dplyr::starts_with("in_"), \(x) tidyr::replace_na(x, FALSE))) |>
    dplyr::filter(dplyr::if_any(dplyr::starts_with("in_")))
  # The same question must carry the same text in every sample
  stopifnot(!anyDuplicated(merged$qid))
  jsonlite::stream_out(merged, file(QUESTIONS_PATH), verbose = FALSE)
}
