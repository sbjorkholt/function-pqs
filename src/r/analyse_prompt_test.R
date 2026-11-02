#### PROMPT TEST: ANALYSIS ####
# Compares the LLM coding of the 200 cross-coded questions under the dated prompt
# (src/prompts/function_coding_prompt_20261102.md) with the main draws and with the
# two expert coders, on the criteria fixed in data/annotation/prompt_test/README.md
# before the results came in.
#
# Definitions follow the cross-coding analysis:
#   - LLM soft label: main 1, sub 0.4, summed over the five draws and normalised, as
#     in build_llm_soft_labels.R.
#   - Coder soft label: main 1, sub 0.4, normalised. h averages the coders who coded
#     the question.
#   - Gap questions: h - l > .3 on persrep, with l from the main draws (41 questions).
#   - LLM main: the modal main over the draws, ties going to the category of the
#     earliest draw.
#
# Usage:  Rscript src/r/analyse_prompt_test.R                    (first test)
#         Rscript src/r/analyse_prompt_test.R \
#           data/annotation/prompt_test/annotations_opus5_20261102b.jsonl \
#           data/annotation/prompt_test/question_comparison_b.csv   (version b)
# Output: question_comparison[_b].csv in data/annotation/prompt_test, one row per question.

library(tidyverse)
library(jsonlite)

SEED       <- 382132
REPS       <- 2000
SUB_WEIGHT <- 0.4
GAP_CUT    <- 0.3
CATEGORIES <- c("account", "infogather", "persrep", "partyrep", "obstruct")
FAMILY     <- c(account = "oversight", infogather = "oversight", persrep = "issue competition",
                partyrep = "issue competition", obstruct = "obstruction")
TEST_DIR   <- "data/annotation/prompt_test"
# Arguments: the new draws (comma-separated if several files) and the per-question output
# file. Given draws but no output file, nothing is written, so the script can be checked
# on other draws (e.g. the old ones). Without arguments it analyses the first test.
ARGS     <- commandArgs(trailingOnly = TRUE)
NEW_PATH <- if (length(ARGS) >= 1) strsplit(ARGS[1], ",")[[1]] else
  file.path(TEST_DIR, "annotations_opus5_20261102.jsonl")
OUT_CSV  <- if (length(ARGS) >= 2) ARGS[2] else if (length(ARGS) == 0)
  file.path(TEST_DIR, "question_comparison.csv") else NA

questions <- sort(read_csv("data/crosscoding/crosscoding_sample.csv", show_col_types = FALSE)$qid)

#### LLM draws ####
read_draws <- function(paths) {
  map(paths, \(path) stream_in(file(path), verbose = FALSE) |> as_tibble()) |>
    bind_rows() |>
    mutate(main = map_chr(main, \(x) if (length(x) == 0) NA_character_ else as.character(x)[1]),
           sub  = map(sub, \(x) if (is.null(x)) character(0) else as.character(x))) |>
    filter(qid %in% questions) |>
    select(qid, draw, main, sub, error)
}

old <- read_draws(sort(list.files("data/annotation", "^annotations_opus5_draw[0-9]\\.jsonl$",
                                  full.names = TRUE)))
new <- read_draws(NEW_PATH)
stopifnot(nrow(old) == 1000, nrow(new) == 1000,
          !anyDuplicated(old[c("qid", "draw")]), !anyDuplicated(new[c("qid", "draw")]))

llm_soft <- function(d) {
  d <- filter(d, !is.na(main))
  bind_rows(transmute(d, qid, category = main, weight = 1),
            d |> select(qid, sub) |> unnest_longer(sub) |> filter(!is.na(sub)) |>
              transmute(qid, category = sub, weight = SUB_WEIGHT)) |>
    group_by(qid, category) |> summarise(weight = sum(weight), .groups = "drop") |>
    complete(qid = questions, category = CATEGORIES, fill = list(weight = 0)) |>
    group_by(qid) |> mutate(p = weight / sum(weight)) |> ungroup() |>
    select(qid, category, p)
}

llm_mode <- function(d) {
  d |> filter(!is.na(main)) |>
    group_by(qid, main) |> summarise(votes = n(), first = min(draw), .groups = "drop") |>
    arrange(qid, desc(votes), first) |> distinct(qid, .keep_all = TRUE) |>
    select(qid, llm_main = main, votes)
}

soft_old <- llm_soft(old); soft_new <- llm_soft(new)
mode_old <- llm_mode(old); mode_new <- llm_mode(new)

# The old soft labels must be the training labels
train <- read_csv("data/annotation/questions_soft_labels_llm.csv", show_col_types = FALSE) |>
  filter(id %in% questions) |> select(qid = id, all_of(CATEGORIES)) |>
  pivot_longer(-qid, names_to = "category", values_to = "p_train")
stopifnot(nrow(train) == 1000,
          max(abs(inner_join(soft_old, train, by = c("qid", "category")) |>
                    with(p - p_train))) < 1e-9)

#### Expert coding ####
labels <- read_csv("data/crosscoding/crosscoding_labels.csv", show_col_types = FALSE) |>
  filter(labelled_by == coder, !is.na(done_at))
human_main <- labels |> filter(slot == "main") |> select(coder, qid, main = category)
stopifnot(!anyDuplicated(human_main[c("coder", "qid")]),
          all(human_main$main %in% CATEGORIES), all(human_main$qid %in% questions))

human_soft <- labels |>
  distinct(coder, qid, slot, category) |>
  mutate(weight = if_else(slot == "main", 1, SUB_WEIGHT)) |>
  group_by(coder, qid, category) |> summarise(weight = sum(weight), .groups = "drop") |>
  complete(nesting(coder, qid), category = CATEGORIES, fill = list(weight = 0)) |>
  group_by(coder, qid) |> mutate(p = weight / sum(weight)) |> ungroup()
h <- human_soft |> group_by(qid, category) |> summarise(h = mean(p), .groups = "drop")

#### Gap questions ####
persrep <- h |> filter(category == "persrep") |> select(qid, h) |>
  left_join(soft_old |> filter(category == "persrep") |> select(qid, l_old = p), by = "qid") |>
  left_join(soft_new |> filter(category == "persrep") |> select(qid, l_new = p), by = "qid")
gap_qids <- persrep |> filter(h - l_old > GAP_CUT) |> pull(qid)
stopifnot(length(gap_qids) == 41)
group_of <- function(qid) if_else(qid %in% gap_qids, "gap (41)", "other (159)")

#### Helpers ####
kappa <- function(a, b) {
  tab <- table(factor(a, CATEGORIES), factor(b, CATEGORIES))
  po <- sum(diag(tab)) / sum(tab)
  pe <- sum(rowSums(tab) * colSums(tab)) / sum(tab)^2
  (po - pe) / (1 - pe)
}

agreement <- function(mode, version) {
  d <- human_main |> inner_join(mode, by = "qid") |> mutate(group = group_of(qid))
  bind_rows(d, mutate(d, group = "all (200)")) |>
    group_by(coder, group) |>
    summarise(n = n(), agree = sum(main == llm_main), kappa = kappa(main, llm_main),
              coder_persrep = sum(main == "persrep"),
              both_persrep = sum(main == "persrep" & llm_main == "persrep"), .groups = "drop") |>
    mutate(version = version)
}

#### Criterion 1: the persrep gap ####
cat("\nFailed draws: old", sum(is.na(old$main)), "| new", sum(is.na(new$main)), "\n")

cat("\n== 1. Persrep gap (human soft minus LLM soft, mean over questions) ==\n")
gap_tab <- persrep |>
  mutate(group = group_of(qid)) |>
  bind_rows(mutate(persrep, group = "all (200)")) |>
  group_by(group) |>
  summarise(n = n(), human = mean(h), llm_old = mean(l_old), llm_new = mean(l_new),
            gap_old = mean(h - l_old), gap_new = mean(h - l_new), .groups = "drop")
print(gap_tab |> mutate(across(where(is.double), \(x) round(x, 3))), width = Inf)

set.seed(SEED)
boot_gap <- replicate(REPS, {
  i <- sample(nrow(persrep), replace = TRUE)
  with(persrep[i, ], mean(l_new - l_old))
})
cat(sprintf("Change in LLM persrep on all 200: %+.3f (95%% CI %+.3f to %+.3f)\n",
            mean(persrep$l_new - persrep$l_old), quantile(boot_gap, .025), quantile(boot_gap, .975)))
cat("Note: the 41 were selected on the old draws, so part of any shrinkage there is",
    "regression to the mean. The all-200 rows carry no selection.\n")

agree <- bind_rows(agreement(mode_old, "old"), agreement(mode_new, "new"))
cat("\nLLM modal main = persrep in the gap questions: old",
    sum(mode_old$llm_main[mode_old$qid %in% gap_qids] == "persrep"), "| new",
    sum(mode_new$llm_main[mode_new$qid %in% gap_qids] == "persrep"), "of 41\n")
cat("Persrep main agreement in the gap questions (coder persrep main and LLM persrep main):\n")
print(agree |> filter(group == "gap (41)") |>
        select(coder, version, n, coder_persrep, both_persrep, agree) |>
        arrange(coder, desc(version)) |> as.data.frame())

#### Criterion 2: agreement elsewhere ####
cat("\n== 2. Main agreement and kappa against each coder ==\n")
print(agree |>
        select(coder, group, version, n, agree, kappa) |>
        pivot_wider(names_from = version, values_from = c(agree, kappa)) |>
        select(coder, group, n, agree_old, agree_new, kappa_old, kappa_new) |>
        mutate(across(starts_with("kappa"), \(x) round(x, 3))) |>
        arrange(coder, group) |> as.data.frame())

transitions <- mode_old |> select(qid, old = llm_main) |>
  inner_join(mode_new |> select(qid, new = llm_main), by = "qid") |>
  mutate(group = group_of(qid))
cat("\nLLM modal main, old (rows) to new (columns), other 159:\n")
print(with(filter(transitions, group == "other (159)"),
           table(old = factor(old, CATEGORIES), new = factor(new, CATEGORIES))))
cat("\nLLM modal main, old (rows) to new (columns), gap 41:\n")
print(with(filter(transitions, group == "gap (41)"),
           table(old = factor(old, CATEGORIES), new = factor(new, CATEGORIES))))

#### Criterion 3: Brier against the expert mains ####
cat("\n== 3. Brier score against every expert main choice (lower is better) ==\n")
choices <- human_main |> mutate(q = match(qid, questions), y = match(main, CATEGORIES))
as_matrix <- function(soft) {
  soft |> arrange(match(qid, questions), match(category, CATEGORIES)) |>
    pull(p) |> matrix(ncol = length(CATEGORIES), byrow = TRUE, dimnames = list(questions, CATEGORIES))
}
p_old <- as_matrix(soft_old); p_new <- as_matrix(soft_new)
brier_of <- function(p) rowSums(p[choices$q, ]^2) - 2 * p[cbind(choices$q, choices$y)] + 1
brier <- cbind(old = brier_of(p_old), new = brier_of(p_new))
brier_q <- rowsum(brier, choices$q)
n_q <- as.vector(rowsum(rep(1, nrow(choices)), choices$q))
boot_brier <- replicate(REPS, {
  i <- sample(nrow(brier_q), replace = TRUE)
  m <- colSums(brier_q[i, , drop = FALSE]) / sum(n_q[i])
  unname(m["new"] - m["old"])
})
cat(sprintf("old %.4f | new %.4f | new - old %+.4f (95%% CI %+.4f to %+.4f), %d choices on %d questions\n",
            mean(brier[, "old"]), mean(brier[, "new"]), mean(brier[, "new"] - brier[, "old"]),
            quantile(boot_brier, .025), quantile(boot_brier, .975), nrow(choices), nrow(brier_q)))
for (who in c("martigso", "solvebjo")) {
  k <- choices$coder == who
  cat(sprintf("  %s: old %.4f | new %.4f\n", who, mean(brier[k, "old"]), mean(brier[k, "new"])))
}

#### Descriptives: category and family shares ####
cat("\n== Soft label shares, mean over the 200 questions ==\n")
shares <- bind_rows(rename(h, p = h) |> mutate(source = "experts"),
                    mutate(soft_old, source = "llm_old"), mutate(soft_new, source = "llm_new")) |>
  group_by(source, category) |> summarise(p = mean(p), .groups = "drop") |>
  pivot_wider(names_from = source, values_from = p) |>
  select(category, experts, llm_old, llm_new)
print(bind_rows(shares,
                shares |> group_by(category = paste0("[", FAMILY[category], "]")) |>
                  summarise(across(everything(), sum))) |>
        mutate(across(where(is.double), \(x) round(x, 3))) |> as.data.frame())
mains <- bind_rows(count(mode_old, category = llm_main) |> mutate(source = "llm_old"),
                   count(mode_new, category = llm_main) |> mutate(source = "llm_new"),
                   count(filter(human_main, coder == "martigso"), category = main) |>
                     mutate(source = "martigso")) |>
  pivot_wider(names_from = source, values_from = n, values_fill = 0) |>
  select(category, martigso, llm_old, llm_new)
cat("\nMain labels on all 200 (LLM modal main):\n")
print(as.data.frame(mains))

#### Per-question file ####
coder_mains <- human_main |> pivot_wider(names_from = coder, values_from = main, names_prefix = "main_")
comparison <- tibble(qid = questions, group = group_of(questions)) |>
  left_join(coder_mains, by = "qid") |>
  left_join(mode_old |> select(qid, llm_main_old = llm_main, votes_old = votes), by = "qid") |>
  left_join(mode_new |> select(qid, llm_main_new = llm_main, votes_new = votes), by = "qid") |>
  left_join(persrep |> transmute(qid, persrep_experts = h, persrep_llm_old = l_old,
                                 persrep_llm_new = l_new), by = "qid") |>
  left_join(soft_old |> filter(category == "account") |> select(qid, account_llm_old = p), by = "qid") |>
  left_join(soft_new |> filter(category == "account") |> select(qid, account_llm_new = p), by = "qid") |>
  left_join(h |> filter(category == "account") |> select(qid, account_experts = h), by = "qid") |>
  mutate(across(where(is.double), \(x) round(x, 4)))
if (!is.na(OUT_CSV)) {
  write_csv(comparison, OUT_CSV, na = "")
  cat("\nwrote", OUT_CSV, "\n")
}
