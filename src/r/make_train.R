## NEEDS REVIEW!!!
#### TRAINING DATA CONSTRUCTION ####
# Sources (in order of confidence):
#   1. RA coders  -- data/manual_coding/sample{1-4}/*.csv
#   2. Solveig    -- data/manual_coding/coded_partisan_campaign.rds
#   3. Martin     -- data/manual_coding/persrep_top.csv
# IDs are matched/updated to new NSporsmalId format via data/wpqs.csv
# Output: data/manual_coding/questions_coded_with_text.csv

library(tidyverse)

norwegian_to_english <- c(
  "Ansvarliggjøring"             = "account",
  "Informasjonsinnhenting"       = "infogather",
  "Personlig representasjon"     = "persrep",
  "Partipolitisk representasjon" = "partyrep",
  "Obstruksjon"                  = "obstruct",
  # Legacy label for obstruct, used in sample1-6 coding files. Kept so the
  # existing hand-coded data still maps; new coding uses "Obstruksjon".
  "Apolitisk strategi"           = "obstruct"
)

# Normalize text for matching: strip HTML <br/> tags, resubmission prefix, etc.
normalize_text <- function(x) {
  x <- str_replace_all(x, "<br\\s*/?>", " ")
  x <- str_replace_all(x, "Tidligere innsendt spørsmål gjentas:", " ")
  x <- str_replace_all(x, "Spørsmål fra [^:]+:", " ")
  x <- str_squish(x)
  x <- gsub("NA$", "", x)
  str_squish(x)
}

# Full WPQ corpus with new composite ID
wpq_corpus <- read_csv("data/wpqs.csv", show_col_types = FALSE) |>
  mutate(
    text     = normalize_text(text),
    file_id  = paste0(id, "_", question_from_id),
    start200 = substr(text, 1, 200),
    start100 = substr(text, 1, 100),
    start50  = substr(text, 1, 50)
  )

# Update old composite IDs (e.g. "15514_HHL") to new format ("546_HHL")
update_legacy_id <- function(old_composite) {
  old_numeric <- as.integer(gsub("_.*", "", old_composite))
  initials    <- gsub("^[0-9]+_", "", old_composite)
  new_numeric <- wpq_corpus$id[match(old_numeric, wpq_corpus$legacy_id)]
  ifelse(is.na(new_numeric), NA_character_, paste0(new_numeric, "_", initials))
}

# Text-match coder texts against wpq_corpus; returns new file_id or NA
match_text_to_file_id <- function(texts) {
  texts <- normalize_text(texts)
  matched_ids <- rep(NA_character_, length(texts))

  for (n_chars in c(200, 100, 50)) {
    unmatched  <- which(is.na(matched_ids))
    if (length(unmatched) == 0) break
    col        <- paste0("start", n_chars)
    text_start <- substr(texts[unmatched], 1, n_chars)
    corpus_hit <- match(text_start, wpq_corpus[[col]])
    matched_ids[unmatched] <- wpq_corpus$file_id[corpus_hit]
  }

  matched_ids
}


####################### Source 1: RA coders #######################################

coder_files <- list.files("data/manual_coding",
                           pattern  = ".csv",
                           recursive = TRUE,
                           full.names = TRUE)
coder_files <- coder_files[grepl("sample[1-5]/", coder_files)]

coder_raw <- map(coder_files, \(f) {
  read_csv(f, show_col_types = FALSE, name_repair = "unique_quiet") |>
    select(any_of(c("coder", "main", "sub", "text")))
}) |>
  bind_rows() |>
  filter(!(is.na(main) & is.na(sub))) |>
  mutate(text_clean = normalize_text(text))

coder_raw$file_id <- match_text_to_file_id(coder_raw$text_clean)

# All coder labels in long format; slot_type distinguishes main from sub assignments
coder_labels_long <- coder_raw |>
  separate_wider_delim(main, names_sep = "", delim = "//", too_few = "align_start") |>
  separate_wider_delim(sub,  names_sep = "", delim = "//", too_few = "align_start") |>
  pivot_longer(c(main1, main2, sub1, sub2, sub3),
               names_to = "label_slot", values_to = "category") |>
  drop_na(category) |>
  mutate(slot_type = if_else(str_starts(label_slot, "main"), "main", "sub"))

# Per-coder per-category vote — main slots get higher weight than sub slots in
# make_soft_labels.R, and multi-coder evidence accumulates via vote summation.
# Dedup within (coder, question, category) keeping the heaviest slot (main > sub)
# so a single coder mentioning the same category as both main and sub counts once.
researcher_coders <- c("martigso", "solvebjo")

coded_ra <- coder_labels_long |>
  arrange(coder, text_clean, category, slot_type) |>   # "main" sorts before "sub"
  distinct(coder, text_clean, file_id, category, .keep_all = TRUE) |>
  rename(id = file_id, type = category) |>
  mutate(
    type          = norwegian_to_english[type],
    is_researcher = coder %in% researcher_coders,
    coded_type    = case_when(
      slot_type == "main" &  is_researcher ~ "researcher_main",
      slot_type == "sub"  &  is_researcher ~ "researcher_sub",
      slot_type == "main"                  ~ "ra_main",
      slot_type == "sub"                   ~ "ra_sub"
    )
  ) |>
  drop_na(type, id) |>
  select(id, type, coded_type, coder)


####################### Source 2: Solveig's coding ###############################

coded_solveig <- readRDS("data/manual_coding/coded_partisan_campaign.rds") |>
  mutate(
    id   = update_legacy_id(paste0(id, "_", mp_id)),
    type = "partyrep",
    coded_type = "main_partisan_targeting",
    coder      = "solvebjo"
  ) |>
  drop_na(id) |>
  select(id, type, coded_type, coder)


####################### Source 3: Martin's coding ################################

coded_martin <- read_csv("data/manual_coding/persrep_top.csv",
                         show_col_types = FALSE) |>
  separate(persrep, into = c("main", "sub"), sep = "/", fill = "right") |>
  mutate(across(c(main, sub), str_squish)) |>
  pivot_longer(c(main, sub), names_to = "label_slot", values_to = "type") |>
  filter(!is.na(type) & type != "") |>
  mutate(
    coded_type = if_else(label_slot == "main", "main_persrep_targeting", "sub_persrep_targeting"),
    id    = update_legacy_id(file_id),
    coder = "martigso"
  ) |>
  drop_na(id) |>
  select(id, type, coded_type, coder)


####################### Combine and save ##########################################

# Combine sources. Dedup per (id, type, coder) so a single person can only
# contribute one row per question-category — prevents double-counting when a
# researcher voted via both sample data and their separate targeted file.
# When tied, keep the row with the highest source-weight (priority order below).
coded_type_priority <- c(
  ra_main = 1, ra_sub = 0.4,
  researcher_main = 1.5, researcher_sub = 0.6,
  main_partisan_targeting = 1.5,
  main_persrep_targeting = 1.5, sub_persrep_targeting = 0.6
)

questions_coded <- bind_rows(coded_ra, coded_solveig, coded_martin) |>
  mutate(.priority = coded_type_priority[coded_type]) |>
  arrange(id, type, coder, desc(.priority)) |>
  distinct(id, type, coder, .keep_all = TRUE) |>
  select(id, type, coded_type)

# Join text for model training
questions_coded_with_text <- questions_coded |>
  left_join(wpq_corpus |> select(file_id, text), by = c("id" = "file_id")) |>
  filter(!is.na(text))

write_csv(questions_coded_with_text, "data/manual_coding/questions_coded_with_text.csv")
