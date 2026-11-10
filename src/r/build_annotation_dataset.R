#### ALL FUNCTION ANNOTATIONS IN ONE FILE ####
# Collects every annotation of a question's functions, human and LLM, into one
# JSON Lines file with one line per question and its annotations nested under it.
# Nothing is filtered, deduplicated or weighted: rows that downstream scripts drop
# (unmatched texts, sample6, failed LLM calls, double mains) are kept and marked,
# so any selection is made by the user of the file. Field definitions and the
# rounds are documented in data/annotation/function_annotations.md.
#
# Sources:
#   sample1-6         data/manual_coding/sample{1-6}/*.csv (RA and researcher hand coding)
#   partisan_campaign data/manual_coding/coded_partisan_campaign.rds (solvebjo)
#   persrep_top       data/manual_coding/persrep_top.csv (martigso)
#   llm_baseline      data/pilot/baseline_claude_coding.csv
#   llm_pilot         data/pilot/annotations_claude-*.jsonl
#   llm_prompt_v4     data/pilot/prompt_iterations/v4_theory_rewrite_sonnet.jsonl
#   llm_main          data/annotation/<version>/labels.jsonl
#   crosscoding       data/crosscoding/crosscoding_labels.csv (doccano_crosscoding.py pull)
# Prompt iterations v1-v3 hold no labels (every main is null) and are left out.
#
# Questions are identified by the composite qid used in the rest of the pipeline.
# The hand-coded files carry legacy or broken ids (all of sample4 shares one), so
# they are matched on text as in make_train.R, by the first 200, 100 or 50
# characters of the normalised text. The lookup holds every question whose qid
# and corpus text are known without data/wpqs.csv: the LLM sample, the
# cross-coding sample and make_train.R's matched output. Where data/wpqs.csv is
# present, the full corpus is added after these, so it only resolves texts they
# cannot (the LLM baseline, whose ids are legacy ids).
#
# Output: data/annotation/function_annotations.jsonl

library(tidyverse)
library(jsonlite)

OUT_PATH    <- "data/annotation/function_annotations.jsonl"
CORPUS_PATH <- "data/wpqs.csv"
RESEARCHERS <- c("martigso", "solvebjo")
CODES <- c("Ansvarliggjøring"             = "account",
           "Informasjonsinnhenting"       = "infogather",
           "Personlig representasjon"     = "persrep",
           "Partipolitisk representasjon" = "partyrep",
           "Obstruksjon"                  = "obstruct",
           "Apolitisk strategi"           = "obstruct")   # legacy name in sample1-6
ROUNDS <- c("sample1", "sample2", "sample3", "sample4", "sample5", "sample6",
            "partisan_campaign", "persrep_top", "llm_baseline", "llm_pilot",
            "llm_prompt_v4", "llm_main", "crosscoding")

# Same normalisation as make_train.R and draw_annotation_sample.R
normalize_text <- function(x) {
  x <- str_replace_all(x, "<br\\s*/?>", " ")
  x <- str_replace_all(x, "Tidligere innsendt spørsmål gjentas:", " ")
  x <- str_replace_all(x, "Spørsmål fra [^:]+:", " ")
  x <- str_squish(x)
  x <- gsub("NA$", "", x)
  str_squish(x)
}

# "A//B" in Norwegian -> c("a", "b") in codes; NA -> character(0)
split_labels <- function(x, sep = "//", codes = CODES) {
  map(x, \(v) {
    if (is.na(v) || str_squish(v) == "") return(character(0))
    parts <- str_squish(str_split_1(v, fixed(sep)))
    out <- if (is.null(codes)) parts else unname(codes[parts])
    if (anyNA(out)) stop("unknown label: ", v)
    out
  })
}

source("src/r/label_version.R")
read_jsonl <- \(path) stream_in(file(path), verbose = FALSE) |> as_tibble() |> mutate(source_row = row_number())


####################### Question lookup ############################################

lookup <- bind_rows(
    read_jsonl(QUESTIONS_PATH) |> select(qid, text),
    read_csv("data/crosscoding/crosscoding_sample.csv", show_col_types = FALSE) |> select(qid, text),
    read_csv("data/manual_coding/questions_coded_with_text.csv", show_col_types = FALSE) |> select(qid = id, text)
  ) |>
  mutate(text = normalize_text(text)) |>
  distinct(qid, .keep_all = TRUE)    # the sources agree on the text of every shared qid

if (file.exists(CORPUS_PATH)) {
  lookup <- read_csv(CORPUS_PATH, show_col_types = FALSE, col_select = c(id, question_from_id, text)) |>
    transmute(qid = paste0(id, "_", question_from_id), text = normalize_text(text)) |>
    (\(corpus) bind_rows(lookup, corpus))() |>
    distinct(qid, .keep_all = TRUE)
} else {
  message(CORPUS_PATH, " not found: texts outside the known samples stay unmatched")
}

match_qid <- function(texts) {
  texts <- normalize_text(texts)
  qid   <- rep(NA_character_, length(texts))
  how   <- rep("unmatched", length(texts))
  for (n_chars in c(200, 100, 50)) {
    todo <- which(is.na(qid))
    hit  <- match(substr(texts[todo], 1, n_chars), substr(lookup$text, 1, n_chars))
    qid[todo] <- lookup$qid[hit]
    how[todo[!is.na(hit)]] <- paste0("text_", n_chars)
  }
  tibble(qid = qid, qid_match = how, text_norm = texts)
}

# Every annotation row has these fields, NA where they do not apply
empty <- tibble(round = character(), annotator = character(), annotator_type = character(),
                model = character(), prompt = character(), draw = integer(),
                main = list(), sub = list(), main_raw = character(), sub_raw = character(),
                error = character(), coded_at = character(), batch_id = character(),
                position = integer(), source_file = character(), source_row = integer(),
                source_id = character(), qid = character(), qid_match = character(),
                text_norm = character())


####################### Human hand coding, sample1-6 ###############################

hand_files <- list.files("data/manual_coding", pattern = "\\.csv$", recursive = TRUE, full.names = TRUE)
hand_files <- hand_files[grepl("/sample[0-9]+/", hand_files)]

hand <- map(hand_files, \(path) {
  read_csv(path, col_types = cols(.default = col_character()), name_repair = "unique_quiet") |>
    transmute(source_id = id, round = sample, annotator = coder, main_raw = main, sub_raw = sub, text,
              source_row = row_number(), position = row_number(), source_file = path)
}) |>
  bind_rows() |>
  filter(!is.na(main_raw) | !is.na(sub_raw)) |>   # uncoded template rows are not annotations
  mutate(main = split_labels(main_raw), sub = split_labels(sub_raw),
         annotator_type = if_else(annotator %in% RESEARCHERS, "researcher", "research_assistant"))
hand <- bind_cols(hand, match_qid(hand$text)) |> select(-text)


####################### Targeted coding ############################################

partisan <- readRDS("data/manual_coding/coded_partisan_campaign.rds") |>
  as_tibble() |>
  mutate(source_row = row_number()) |>
  filter(partisan_campaigning == 1) |>
  transmute(round = "partisan_campaign", annotator = "solvebjo", annotator_type = "researcher",
            main = list("partyrep"), sub = list(character(0)),
            source_file = "data/manual_coding/coded_partisan_campaign.rds",
            source_row, source_id = file_id, text)
partisan <- bind_cols(partisan, match_qid(partisan$text)) |> select(-text)

persrep <- read_csv("data/manual_coding/persrep_top.csv", show_col_types = FALSE) |>
  mutate(source_row = row_number()) |>
  filter(!is.na(persrep)) |>
  separate(persrep, into = c("main_raw", "sub_raw"), sep = "/", fill = "right", remove = FALSE) |>
  transmute(round = "persrep_top", annotator = "martigso", annotator_type = "researcher",
            main_raw = str_squish(main_raw), sub_raw = str_squish(sub_raw),
            main = split_labels(main_raw, codes = NULL), sub = split_labels(sub_raw, codes = NULL),
            source_file = "data/manual_coding/persrep_top.csv", source_row, source_id = file_id, text)
persrep <- bind_cols(persrep, match_qid(persrep$text)) |> select(-text)


####################### LLM annotation #############################################

baseline <- read_csv("data/pilot/baseline_claude_coding.csv",
                     col_types = cols(.default = col_character()), name_repair = "unique_quiet") |>
  transmute(round = "llm_baseline", annotator = coder, annotator_type = "llm",
            main_raw = main, sub_raw = sub, main = split_labels(main), sub = split_labels(sub),
            source_file = "data/pilot/baseline_claude_coding.csv", source_row = row_number(),
            position = row_number(), source_id = id, text)
baseline <- bind_cols(baseline, match_qid(baseline$text)) |> select(-text)

pilot_qids <- read_jsonl("data/pilot/pilot_sample.jsonl") |>
  select(source_id = qid, text) |>
  (\(d) bind_cols(d, match_qid(d$text)))() |>
  select(-text)

# Model id as in the file; the v4 prompt run has none recorded
read_llm <- function(path, round) {
  read_jsonl(path) |>
    mutate(model = as.character(model),
           main  = map(main, \(x) as.character(na.omit(unlist(x)))),   # failed calls: empty main
           sub   = map(sub,  \(x) as.character(na.omit(unlist(x)))),
           error = if ("error" %in% names(pick(everything()))) as.character(error) else NA_character_) |>
    transmute(round, annotator = coalesce(model, "unknown"), annotator_type = "llm", model,
              draw = as.integer(draw), main, sub, error, source_file = path, source_row, source_id = qid)
}

pilot <- c(list.files("data/pilot", pattern = "^annotations_claude-.*\\.jsonl$", full.names = TRUE)) |>
  map(\(path) read_llm(path, "llm_pilot")) |>
  bind_rows() |>
  bind_rows(read_llm("data/pilot/prompt_iterations/v4_theory_rewrite_sonnet.jsonl", "llm_prompt_v4")) |>
  left_join(pilot_qids, by = "source_id")

# One batch record per submitted batch; each says which draws it covered
batch_of_draw <- list.files(version_path("batches"), pattern = "^labels_draw[0-9]+\\.batch\\.json$|^labels\\.batch\\.json$",
                            full.names = TRUE) |>
  map_dfr(\(path) {
    batch <- fromJSON(path)
    tibble(draw = batch$draw_start + seq_len(batch$draws) - 1L,
           batch_id = batch$batch_id, coded_at = batch$submitted_at)
  })
llm_main <- read_llm(version_path("labels.jsonl"), "llm_main") |>
  mutate(prompt = version_path("prompt.md")) |>
  left_join(batch_of_draw, by = "draw") |>
  left_join(lookup |> select(qid, text_norm = text), by = c("source_id" = "qid")) |>
  mutate(qid = source_id, qid_match = "given")


####################### Cross-coding ###############################################

crosscoding <- read_csv("data/crosscoding/crosscoding_labels.csv", show_col_types = FALSE,
                        col_types = cols(.default = col_character())) |>
  mutate(label = str_remove(label_raw, "^(main|sub): "), source_row = row_number()) |>
  group_by(coder, rowkey, qid, position, done_at) |>
  summarise(main_raw = paste(label[slot == "main"], collapse = "//"),
            sub_raw  = paste(label[slot == "sub"],  collapse = "//"),
            main = list(category[slot == "main"]), sub = list(category[slot == "sub"]),
            source_row = min(source_row), .groups = "drop") |>
  transmute(round = "crosscoding", annotator = coder, annotator_type = "researcher",
            main, sub, main_raw = na_if(main_raw, ""), sub_raw = na_if(sub_raw, ""),
            coded_at = done_at, position = as.integer(position),
            source_file = "data/crosscoding/crosscoding_labels.csv", source_row, source_id = rowkey,
            qid, qid_match = "given") |>
  left_join(lookup |> select(qid, text_norm = text), by = "qid")


####################### Combine and write ##########################################

annotations <- bind_rows(empty, hand, partisan, persrep, baseline, pilot, llm_main, crosscoding) |>
  mutate(position = as.integer(position), source_row = as.integer(source_row),
         annotation_id = paste0(str_remove(str_remove(source_file, "^data/"), "\\.[a-z]+$"), ":", source_row),
         round = factor(round, ROUNDS)) |>
  arrange(round, source_file, source_row) |>
  mutate(round = as.character(round))
stopifnot(!anyDuplicated(annotations$annotation_id), all(annotations$round %in% ROUNDS),
          all(unlist(annotations$main) %in% CODES), all(unlist(annotations$sub) %in% CODES))

# Text per question: the corpus text from the lookup, or the normalised text
# the annotator saw when no qid was found
questions <- annotations |>
  left_join(lookup |> select(qid, corpus_text = text), by = "qid") |>
  mutate(text = coalesce(corpus_text, text_norm),
         key  = coalesce(qid, paste0("unmatched:", text))) |>
  select(-corpus_text, -text_norm) |>
  relocate(annotation_id) |>
  nest(annotations = -c(key, qid, text)) |>
  arrange(is.na(qid), qid, text) |>
  select(-key)

stream_out(questions, file(OUT_PATH, encoding = "UTF-8"), na = "null", digits = NA, verbose = FALSE)


####################### Report #####################################################

cat("questions:", nrow(questions), "(", sum(is.na(questions$qid)), "without qid ) ->", OUT_PATH, "\n")
cat("annotations:", nrow(annotations), "\n\n")
annotations |>
  count(round, annotator_type, qid_match) |>
  pivot_wider(names_from = qid_match, values_from = n, values_fill = 0) |>
  print(n = Inf)
