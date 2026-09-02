#### SCORING LLM ANNOTATION AGAINST HUMAN CODING ####
# Compares one or more LLM annotation runs against the hand-coded pilot sample.
#
# Reports, per run:
#   - agreement with the human majority `main`, and with main-or-sub
#   - the marginal distribution over `main`, and its total deviation from the human one
#   - how stable the labels are across repeated draws
#   - pooled soft labels and their multifunctionality
#
# The distribution row matters more than the agreement row. The human labels date
# from an earlier version of the framework and 60% of the sample was seen by a
# single coder, so agreement partly measures drift; the marginal distribution is
# what propagates into every proportion the paper reports.
#
# Usage: Rscript src/r/score_annotation_pilot.R data/pilot/annotations_*.jsonl

library(tidyverse)
library(jsonlite)

CATEGORIES <- c("account", "infogather", "persrep", "partyrep", "obstruct")
MAIN_WEIGHT <- 1.0   # per draw, matching the coded_type weights in make_soft_labels.R
SUB_WEIGHT  <- 0.4
SAMPLE_PATH <- "data/pilot/pilot_sample.jsonl"

norwegian_to_english <- c(
  "Ansvarliggjøring"             = "account",
  "Informasjonsinnhenting"       = "infogather",
  "Personlig representasjon"     = "persrep",
  "Partipolitisk representasjon" = "partyrep",
  "Obstruksjon"                  = "obstruct",
  "Apolitisk strategi"           = "obstruct"   # legacy label, see make_train.R
)

annotation_files <- commandArgs(trailingOnly = TRUE)
if (!length(annotation_files)) stop("Supply one or more annotation JSONL files.")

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

annotations <- map(annotation_files, read_annotations) |> bind_rows() |> filter(!is.na(main))

pilot <- stream_in(file(SAMPLE_PATH), verbose = FALSE) |> as_tibble() |> select(qid, human_main)
annotations <- left_join(annotations, pilot, by = "qid")

# Coder labels are pipe-separated across coders, and one RA sometimes put two
# categories in a single `main` slot separated by "//" (make_train.R splits the
# same way). Flatten both, then drop anything unrecognised.
human_mains <- annotations$human_main |>
  str_split(" \\| ") |>
  map(\(x) str_split(x, "//") |> unlist() |> str_trim()) |>
  map(\(x) unname(norwegian_to_english[x])) |>
  map(\(x) x[!is.na(x)])

human_majority <- map_chr(human_mains, \(x) {
  if (!length(x)) return(NA_character_)
  counts <- table(x)
  names(counts)[which.max(counts)]
})

annotations <- annotations |>
  mutate(
    matches_majority = main == human_majority,
    matches_any      = map2_lgl(map2(main, sub, c), human_mains, \(pred, obs) any(obs %in% pred)),
    n_sub            = map_int(sub, length)
  )

cat("=== agreement with human coding ===\n")
annotations |>
  group_by(run) |>
  summarise(draws = n(),
            main        = round(mean(matches_majority), 3),
            main_or_sub = round(mean(matches_any), 3),
            sub_per_q   = round(mean(n_sub), 2)) |>
  print()

cat("\n=== distribution over `main` ===\n")
# The human target pools every coder's label across the sampled questions, rather
# than a per-question majority: with 60% of questions single-coded, majorities are
# often one person's view, and ties between two coders break arbitrarily. Pooling
# keeps minority judgements and makes the target a property of the sample rather
# than of how many draws each model happened to make.
human_distribution <- pilot |>
  distinct(qid, human_main) |>
  pull(human_main) |>
  str_split(" \\| ") |>
  map(\(x) str_split(x, "//") |> unlist() |> str_trim()) |>
  unlist() |>
  (\(x) unname(norwegian_to_english[x]))() |>
  discard(is.na) |>
  tibble(category = _) |>
  count(category) |> mutate(human = n / sum(n)) |> select(-n)

distribution <- annotations |>
  count(run, category = main) |>
  group_by(run) |> mutate(share = n / sum(n)) |> ungroup() |>
  select(-n) |>
  pivot_wider(names_from = run, values_from = share, values_fill = 0) |>
  right_join(human_distribution, by = "category") |>
  mutate(across(everything(), \(x) if (is.numeric(x)) replace_na(x, 0) else x))
print(distribution |> mutate(across(where(is.numeric), \(x) round(x, 3))))

cat("\ntotal absolute deviation from the human distribution:\n")
for (run in setdiff(names(distribution), c("category", "human"))) {
  cat(sprintf("  %-12s %.3f\n", run, sum(abs(distribution[[run]] - distribution$human))))
}

cat("\n=== stability across repeated draws ===\n")
annotations |>
  group_by(run, qid) |>
  summarise(main_variants     = n_distinct(main),
            full_variants     = n_distinct(map2_chr(main, sub, \(m, s) paste(sort(c(m, s)), collapse = "+"))),
            draws             = n(), .groups = "drop") |>
  group_by(run) |>
  summarise(questions          = n(),
            same_main          = sum(main_variants == 1),
            same_main_and_sub  = sum(full_variants == 1)) |>
  print()

cat("\n=== pooled soft labels ===\n")
soft_labels <- annotations |>
  { \(d) bind_rows(
      transmute(d, run, qid, category = main, weight = MAIN_WEIGHT),
      d |> select(run, qid, sub) |> unnest_longer(sub) |>
           transmute(run, qid, category = sub, weight = SUB_WEIGHT)) }() |>
  filter(!is.na(category)) |>
  group_by(run, qid, category) |> summarise(weight = sum(weight), .groups = "drop") |>
  group_by(run, qid) |> mutate(proportion = weight / sum(weight)) |> ungroup()

normalised_entropy <- function(p) { p <- pmax(p, 1e-12); -sum(p * log(p)) / log(length(p)) }

for (this_run in unique(soft_labels$run)) {
  wide <- soft_labels |> filter(run == this_run) |>
    select(qid, category, proportion) |>
    pivot_wider(names_from = category, values_from = proportion, values_fill = 0)
  for (category in CATEGORIES) if (!category %in% names(wide)) wide[[category]] <- 0
  marginals <- colMeans(wide[CATEGORIES])
  entropy   <- apply(wide[CATEGORIES], 1, normalised_entropy)
  cat(sprintf("%-12s %s | entropy %.3f | categories per question: %s\n", this_run,
      paste(sprintf("%s=%.3f", CATEGORIES, marginals), collapse = " "),
      mean(entropy),
      paste(names(table(rowSums(wide[CATEGORIES] > 0))),
            table(rowSums(wide[CATEGORIES] > 0)), sep = ":", collapse = " ")))
}
