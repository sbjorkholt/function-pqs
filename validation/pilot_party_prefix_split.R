#### DOES A VISIBLE PARTY NAME CHANGE PILOT AGREEMENT? ####
# Splits the annotator pilot by whether the question text carries the
# "Spørsmål fra [party]:" prefix.
#
# RA sample4 was exported with the asking party prefixed to every question text,
# so those coders saw party. draw_annotation_pilot_sample.R draws from sample1-4
# without stripping the prefix, and annotate_with_claude.py sends the text as-is,
# so 52 of the 100 pilot questions showed party to the LLM as well. Production
# annotation (annotation_sample.jsonl) carries no prefix, and make_train.R and
# predict_norbert4_ldl.py strip it, so only the pilot is affected.
#
# Reports, per run and prefix group:
#   - agreement with the human majority `main`, and with main-or-sub
#   - partyrep use by the LLM against partyrep use by the human coders
#   - partyrep recall and false-positive rate against the human codes
#   - total absolute deviation of the `main` distribution from the pooled human
#     one, the criterion score_annotation_pilot.R treats as decisive
#
# Not a clean experiment: the prefixed questions are all sample4, which had a
# different coder pool and more multi-coded questions than sample1-3.
#
# Usage: Rscript validation/pilot_party_prefix_split.R

library(tidyverse)
library(jsonlite)

SAMPLE_PATH <- "data/pilot/pilot_sample.jsonl"
PREFIX      <- "^Spørsmål fra [^:]+:"

norwegian_to_english <- c(
  "Ansvarliggjøring"             = "account",
  "Informasjonsinnhenting"       = "infogather",
  "Personlig representasjon"     = "persrep",
  "Partipolitisk representasjon" = "partyrep",
  "Obstruksjon"                  = "obstruct",
  "Apolitisk strategi"           = "obstruct"   # legacy label, see make_train.R
)

# Coder labels are pipe-separated across coders, with "//" for two labels in one
# slot, as in score_annotation_pilot.R.
parse_human <- function(x) {
  str_split(x, " \\| ") |>
    map(\(codes) str_split(codes, "//") |> unlist() |> str_trim()) |>
    map(\(codes) unname(norwegian_to_english[codes]) |> discard(is.na))
}

pilot <- stream_in(file(SAMPLE_PATH), verbose = FALSE) |>
  as_tibble() |>
  mutate(
    prefixed       = str_detect(text, PREFIX),
    human_mains    = parse_human(human_main),
    human_subs     = parse_human(human_sub),
    human_majority = map_chr(human_mains, \(x) {
      if (!length(x)) return(NA_character_)
      names(which.max(table(x)))
    }),
    human_partyrep = map_lgl(map2(human_mains, human_subs, c), \(x) "partyrep" %in% x)
  )

cat("pilot questions: prefixed =", sum(pilot$prefixed),
    " unprefixed =", sum(!pilot$prefixed), "\n")
cat("coders per question by group:\n")
print(table(prefixed = pilot$prefixed, n_coders = pilot$n_coders))

read_annotations <- function(path) {
  stream_in(file(path), verbose = FALSE) |>
    as_tibble() |>
    mutate(
      run  = tools::file_path_sans_ext(basename(path)) |> str_remove("^annotations_"),
      main = map_chr(main, \(x) if (length(x) == 0) NA_character_ else as.character(x)[1]),
      sub  = map(sub, \(x) if (is.null(x)) character(0) else as.character(x))
    ) |>
    select(run, qid, draw, main, sub)
}

annotations <- Sys.glob("data/pilot/annotations_*.jsonl") |>
  map(read_annotations) |>
  bind_rows() |>
  filter(!is.na(main)) |>
  left_join(select(pilot, qid, prefixed, human_mains, human_majority, human_partyrep),
            by = "qid") |>
  mutate(
    matches_majority = main == human_majority,
    matches_any      = map2_lgl(map2(main, sub, c), human_mains, \(pred, obs) any(obs %in% pred)),
    llm_partyrep     = map2_lgl(main, sub, \(m, s) "partyrep" %in% c(m, s)),
    llm_partyrep_main = main == "partyrep"
  )

round_all <- \(d) mutate(d, across(where(is.double), \(x) round(x, 3)))

cat("\n=== agreement with human coding, by prefix group ===\n")
annotations |>
  group_by(run, prefixed) |>
  summarise(questions   = n_distinct(qid),
            draws       = n(),
            main        = mean(matches_majority, na.rm = TRUE),
            main_or_sub = mean(matches_any),
            .groups     = "drop") |>
  round_all() |>
  print(n = Inf)

cat("\n=== partyrep use, LLM against human, by prefix group ===\n")
annotations |>
  group_by(run, prefixed) |>
  summarise(llm_main = mean(llm_partyrep_main),
            llm_any  = mean(llm_partyrep),
            .groups  = "drop") |>
  left_join(pilot |> group_by(prefixed) |> summarise(human_any = mean(human_partyrep)),
            by = "prefixed") |>
  round_all() |>
  print(n = Inf)

cat("\n=== partyrep recall and false positives against human codes (draw level) ===\n")
annotations |>
  group_by(run, prefixed) |>
  summarise(recall          = mean(llm_partyrep[human_partyrep]),
            false_positive  = mean(llm_partyrep[!human_partyrep]),
            .groups         = "drop") |>
  round_all() |>
  print(n = Inf)

cat("\n=== total absolute deviation of `main` from the pooled human distribution ===\n")
human_distribution <- pilot |>
  unnest_longer(human_mains) |>
  count(prefixed, category = human_mains) |>
  group_by(prefixed) |>
  mutate(human = n / sum(n)) |>
  ungroup() |>
  select(-n)

annotations |>
  count(run, prefixed, category = main) |>
  group_by(run, prefixed) |>
  mutate(llm = n / sum(n)) |>
  ungroup() |>
  select(-n) |>
  full_join(crossing(human_distribution, run = unique(annotations$run)),
            by = c("run", "prefixed", "category")) |>
  mutate(across(c(llm, human), \(x) replace_na(x, 0))) |>
  group_by(run, prefixed) |>
  summarise(deviation = sum(abs(llm - human)), .groups = "drop") |>
  pivot_wider(names_from = prefixed, values_from = deviation, names_prefix = "prefixed_") |>
  round_all() |>
  print()
