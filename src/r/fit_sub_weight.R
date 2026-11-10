#### FIT THE SUB WEIGHT FOR THE LLM SOFT LABELS ####
# Implements src/r/validation/weight_selection_plan.md. The LLM soft label at weight w,
#   p_c(w) = (m_c + w * s_c) / sum_k (m_k + w * s_k),
# pooled over the five draws as in build_llm_soft_labels.R, is scored against
# every expert main choice in the cross-coding (martigso on 200, solvebjo on
# 103). The Brier score decides; the log score (0.01 added before normalising)
# is reported. The even split is scored next to the grid. Questions, not
# choices, are resampled, since a question coded by both experts gives two
# correlated choices.
#
# A second criterion uses the other reading of a soft label, that a question serves
# several functions at once: does the share of a function rank the questions an
# expert assigned that function to at all (main or sub) above those they did not?
# It is the ranking AUC, averaged over the four substantive categories (obstruction
# is tagged too rarely), and it needs no weight on the expert side.
#
# Input:  data/crosscoding/crosscoding_labels.csv (doccano_crosscoding.py pull)
#         data/annotation/<version>/labels.jsonl
# Output: printed, and figures/sub_weight_validation.pdf -- the Brier score over the
#         grid of weights (the second criterion is printed only). Vertical line: the
#         weight used. Shaded band: 95% bootstrap interval of the best weight.
#         Dashed line: the even split.

library(tidyverse)
library(jsonlite)

CATEGORIES  <- c("account", "infogather", "persrep", "partyrep", "obstruct")
SUBSTANTIVE <- setdiff(CATEGORIES, "obstruct")
WEIGHT_USED <- 0.4
OUT_PATH    <- "figures/sub_weight_validation.pdf"
GRID       <- seq(0, 1, by = 0.05)
REPS       <- 2000
SEED       <- 382132
SMOOTH     <- 0.01

human <- read_csv("data/crosscoding/crosscoding_labels.csv", show_col_types = FALSE) |>
  filter(labelled_by == coder, !is.na(done_at))
human_main <- human |> filter(slot == "main") |> select(coder, rowkey, qid, main = category)
human_sub  <- human |> filter(slot == "sub")  |> select(coder, rowkey, qid, category)
stopifnot(!anyDuplicated(human_main[c("coder", "rowkey")]))

questions <- sort(unique(human_main$qid))
source("src/r/label_version.R")
draws <- stream_in(file(version_path("labels.jsonl")), verbose = FALSE) |> as_tibble() |>
  select(qid, draw, main, sub) |>
  filter(qid %in% questions)
stopifnot(all(count(draws, qid)$n == 5))

draw_tags <- bind_rows(
  draws |> transmute(qid, draw, slot = "main", category = main),
  draws |> select(qid, draw, sub) |> unnest_longer(sub) |>
    filter(!is.na(sub)) |> transmute(qid, draw, slot = "sub", category = sub)
)

# Question x category matrices of main and sub votes
vote_counts <- draw_tags |>
  count(qid, slot, category) |>
  pivot_wider(names_from = slot, values_from = n, values_fill = 0) |>
  complete(qid = questions, category = CATEGORIES, fill = list(main = 0, sub = 0)) |>
  arrange(qid, match(category, CATEGORIES))
as_matrix <- \(x) matrix(x, ncol = length(CATEGORIES), byrow = TRUE, dimnames = list(questions, CATEGORIES))
m <- as_matrix(vote_counts$main)
s <- as_matrix(vote_counts$sub)

soft_at <- function(w) { x <- m + w * s; x / rowSums(x) }

even_split <- draw_tags |>
  distinct(qid, draw, category) |>
  add_count(qid, draw, name = "n_tags") |>
  group_by(qid, category) |> summarise(p = sum(1 / n_tags) / 5, .groups = "drop") |>
  complete(qid = questions, category = CATEGORIES, fill = list(p = 0)) |>
  arrange(qid, match(category, CATEGORIES))
even <- as_matrix(even_split$p)
stopifnot(all(abs(rowSums(even) - 1) < 1e-9))

# One row per expert main choice
choices <- human_main |> mutate(q = match(qid, questions), y = match(main, CATEGORIES))
stopifnot(!anyNA(choices$q), !anyNA(choices$y))

brier_of <- function(p) rowSums(p[choices$q, ]^2) - 2 * p[cbind(choices$q, choices$y)] + 1
log_of   <- function(p) {
  ps <- (p + SMOOTH) / (1 + SMOOTH * ncol(p))
  -log(ps[cbind(choices$q, choices$y)])
}

specs <- c(setNames(map(GRID, soft_at), sprintf("w = %.2f", GRID)), list("even split" = even))
brier <- sapply(specs, brier_of)   # choices x specs
logsc <- sapply(specs, log_of)
grid_cols <- seq_along(GRID)

mean_brier <- colMeans(brier)
mean_log   <- colMeans(logsc)
w_star_col <- which.min(mean_brier[grid_cols])
w_star     <- GRID[w_star_col]
col_04     <- which(abs(GRID - 0.4) < 1e-9)
col_even   <- length(specs)

# Per-question sums, so the bootstrap resamples questions
brier_q <- rowsum(brier, choices$q, reorder = TRUE)
n_q     <- as.vector(rowsum(rep(1, nrow(choices)), choices$q, reorder = TRUE))

set.seed(SEED)
boot <- replicate(REPS, {
  idx <- sample(nrow(brier_q), replace = TRUE)
  mb  <- unname(colSums(brier_q[idx, , drop = FALSE]) / sum(n_q[idx]))
  c(w_star = GRID[which.min(mb[grid_cols])],
    d_04   = mb[col_04]   - mb[w_star_col],
    d_even = mb[col_even] - mb[w_star_col])
})
ci <- \(x) quantile(x, c(.025, .975), names = FALSE)

cat(sprintf("expert main choices: %d on %d questions (martigso %d, solvebjo %d)\n\n",
            nrow(choices), length(unique(choices$q)),
            sum(choices$coder == "martigso"), sum(choices$coder == "solvebjo")))
cat("mean score against the expert's main (lower is better)\n")
cat(sprintf("  %-11s %7s %9s\n", "spec", "Brier", "log score"))
for (j in seq_along(specs)) {
  flag <- c(if (j == w_star_col) "w*", if (j == col_04) "current",
            if (j == which.min(mean_log[grid_cols])) "best log")
  cat(sprintf("  %-11s %7.4f %9.4f  %s\n", names(specs)[j], mean_brier[j], mean_log[j],
              paste(flag, collapse = ", ")))
}
cat(sprintf("\nw* = %.2f, 95%% bootstrap interval %.2f to %.2f (%d resamples of questions)\n",
            w_star, ci(boot["w_star", ])[1], ci(boot["w_star", ])[2], REPS))
cat(sprintf("Brier at 0.4 minus at w*:         %.4f (95%% CI %.4f to %.4f)\n",
            mean_brier[col_04] - mean_brier[w_star_col], ci(boot["d_04", ])[1], ci(boot["d_04", ])[2]))
cat(sprintf("Brier at even split minus at w*:  %.4f (95%% CI %.4f to %.4f)\n",
            mean_brier[col_even] - mean_brier[w_star_col], ci(boot["d_even", ])[1], ci(boot["d_even", ])[2]))

# Cross-fitting on two halves of the questions
set.seed(SEED + 3)
fold <- sample(rep(1:2, length.out = length(questions)))
oof <- map_dfr(1:2, \(k) {
  fit_rows <- fold[choices$q] == k
  w_k      <- which.min(colMeans(brier[fit_rows, grid_cols, drop = FALSE]))
  tibble(fold = k, w_fit = GRID[w_k], n_scored = sum(!fit_rows), brier_out = sum(brier[!fit_rows, w_k]))
})
cat("\ncross-fitting (seed 382132 + 3)\n")
cat(sprintf("  fit on half %d: w = %.2f\n", oof$fold, oof$w_fit), sep = "")
cat(sprintf("  out-of-fold Brier %.4f vs in-sample at w* %.4f and at 0.4 %.4f\n",
            sum(oof$brier_out) / sum(oof$n_scored), mean_brier[w_star_col], mean_brier[col_04]))

cat("\nw* by target coder (sensitivity, not part of the rule)\n")
for (cd in c("martigso", "solvebjo")) {
  rows <- choices$coder == cd
  mb <- colMeans(brier[rows, , drop = FALSE])
  cat(sprintf("  %-9s n=%3d  w* = %.2f  Brier at w* %.4f, at 0.4 %.4f, even split %.4f\n", cd, sum(rows),
              GRID[which.min(mb[grid_cols])], min(mb[grid_cols]), mb[col_04], mb[col_even]))
}

# Human-only check: r_sub / r_main on the questions both coders finished. r_main
# is the share of questions where B's main is A's main, r_sub the share of A's
# subs that B codes as main.
overlap <- intersect(human_main$rowkey[human_main$coder == "martigso"],
                     human_main$rowkey[human_main$coder == "solvebjo"])
shared_mains <- human_main |>
  filter(rowkey %in% overlap) |>
  select(coder, rowkey, main) |>
  pivot_wider(names_from = coder, values_from = main)

pair_counts <- function(a, b) {
  sub_hits <- human_sub |>
    filter(coder == a, rowkey %in% overlap) |>
    left_join(shared_mains |> select(rowkey, b_main = all_of(b)), by = "rowkey") |>
    group_by(rowkey) |> summarise(n_sub = n(), sub_hit = sum(category == b_main))
  shared_mains |>
    transmute(rowkey, main_hit = .data[[a]] == .data[[b]]) |>
    left_join(sub_hits, by = "rowkey") |>
    mutate(across(c(n_sub, sub_hit), \(x) coalesce(x, 0L)))
}
ratio <- \(d) (sum(d$sub_hit) / sum(d$n_sub)) / mean(d$main_hit)

cat(sprintf("\nhuman-only check on the %d shared questions (r_sub / r_main)\n", length(overlap)))
pairs    <- list(c("martigso", "solvebjo"), c("solvebjo", "martigso"))
per_pair <- map(pairs, \(p) pair_counts(p[1], p[2]))
set.seed(SEED)
boot_idx <- replicate(REPS, sample(length(overlap), replace = TRUE), simplify = FALSE)
for (i in seq_along(pairs)) {
  d <- per_pair[[i]]
  b <- map_dbl(boot_idx, \(idx) ratio(d[idx, ]))
  cat(sprintf("  A = %-8s B = %-8s r_main %.2f (%d/%d)  r_sub %.2f (%d/%d)  ratio %.2f (95%% CI %.2f to %.2f)\n",
              pairs[[i]][1], pairs[[i]][2], mean(d$main_hit), sum(d$main_hit), nrow(d),
              sum(d$sub_hit) / sum(d$n_sub), sum(d$sub_hit), sum(d$n_sub), ratio(d), ci(b)[1], ci(b)[2]))
}
b <- map_dbl(boot_idx, \(idx) ratio(bind_rows(per_pair[[1]][idx, ], per_pair[[2]][idx, ])))
cat(sprintf("  both directions pooled                       ratio %.2f (95%% CI %.2f to %.2f)\n",
            ratio(bind_rows(per_pair)), ci(b)[1], ci(b)[2]))


### Second criterion: any expert tag ------------------------------------------------

# One row per expert x question x substantive category: did the expert assign it?
expert_tagged <- distinct(human_main, coder, qid) |>
  crossing(category = SUBSTANTIVE) |>
  left_join(human |> filter(!is.na(category)) |> distinct(coder, qid, category) |> mutate(tagged = TRUE),
            by = c("coder", "qid", "category")) |>
  mutate(tagged = coalesce(tagged, FALSE), q = match(qid, questions))

# Chance that a tagged question gets a higher share than an untagged one
ranking_auc <- function(share, tagged) {
  (sum(rank(share)[tagged]) - sum(tagged) * (sum(tagged) + 1) / 2) / (sum(tagged) * sum(!tagged))
}
any_tag_auc_of <- function(p) {
  mean(map_dbl(SUBSTANTIVE, \(category) {
    rows <- expert_tagged$category == category
    ranking_auc(p[cbind(expert_tagged$q[rows], match(category, CATEGORIES))], expert_tagged$tagged[rows])
  }))
}
any_tag_auc <- sapply(specs, any_tag_auc_of)

cat("\nranking of questions an expert assigned the function to, main or sub (AUC, higher is better)\n")
for (j in seq_along(specs)) {
  flag <- c(if (j == which.max(any_tag_auc[grid_cols])) "best", if (j == col_04) "current")
  cat(sprintf("  %-11s %6.3f  %s\n", names(specs)[j], any_tag_auc[j], paste(flag, collapse = ", ")))
}


### Figure ---------------------------------------------------------------------------
# The first criterion only, in greyscale and without a legend; the caption has to
# say what the lines are.

curve <- tibble(weight = GRID, brier = mean_brier[grid_cols])

ggplot(curve, aes(weight, brier)) +
  annotate("rect", xmin = ci(boot["w_star", ])[1], xmax = ci(boot["w_star", ])[2],
           ymin = -Inf, ymax = Inf, fill = "grey88") +
  geom_hline(yintercept = mean_brier[col_even], linetype = "dashed", linewidth = 0.5, colour = "grey40") +
  geom_vline(xintercept = WEIGHT_USED, linewidth = 0.5, colour = "grey40") +
  geom_line(linewidth = 0.8, colour = "black") +
  scale_x_continuous(breaks = seq(0, 1, by = 0.2)) +
  scale_y_continuous(limits = c(NA, 0.8)) +     # so the top gridline (0.8) shows
  labs(x = "Weight of a sub label relative to a main label",
       y = "Brier score") +
  theme_minimal(base_size = 12) +
  theme(panel.grid.minor = element_blank())
ggsave(OUT_PATH, width = 7, height = 4, device = cairo_pdf)
cat("\nfigure written to", OUT_PATH, "\n")
