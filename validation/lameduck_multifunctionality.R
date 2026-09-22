#### DO LAME DUCKS' QUESTIONS BECOME LESS MULTIFUNCTIONAL? ####
# The lame-duck design from analyse_function_predictions.R, with multifunctionality as the
# outcome instead of any one function:
#   entropy_categories -- normalised entropy over the five categories (0 = one function, 1 = even mix)
#   entropy_top_level  -- normalised entropy over oversight / issue competition / obstruction
#   mass_off_dominant  -- 1 minus the largest category share
#
# Entropy moves mechanically whenever the average mix moves, so the effect is set against a
# benchmark: tilt every one of the losers' pre-meeting questions by the same multiplicative
# weights until their mean matches the estimated shift in composition, and record the change
# in entropy that produces. An effect beyond the benchmark would mean questions became more
# concentrated, not just re-tilted.
#
# Entropy of a predicted distribution mixes real multifunctionality with model uncertainty.
# Both vary question by question, so the variance decomposition at the end cannot separate them.
#
# Usage: Rscript validation/lameduck_multifunctionality.R [predictions.csv]

suppressMessages({ library(tidyverse); library(fixest) })

CATEGORIES <- c("account", "infogather", "persrep", "partyrep", "obstruct")
TOP_LEVEL  <- c("oversight", "issue_competition", "obstruction")
ELECTION_YEARS <- c(1997, 2001, 2005, 2009, 2013, 2017, 2021, 2025)
ENTROPY_OUTCOMES <- c("entropy_categories", "entropy_top_level", "mass_off_dominant")
RI_DRAWS <- 1000
RI_SEED  <- 382132

args <- commandArgs(trailingOnly = TRUE)
predictions_path <- if (length(args)) args[1] else "data/proportions_norbert4_ldl_llm.csv"
cat("predictions:", predictions_path, "\n")

normalised_entropy <- function(shares) {
  -rowSums(ifelse(shares > 0, shares * log(shares), 0)) / log(ncol(shares))
}
to_top_level <- function(category_shares) {
  cbind(oversight = category_shares[, "account"] + category_shares[, "infogather"],
        issue_competition = category_shares[, "persrep"] + category_shares[, "partyrep"],
        obstruction = category_shares[, "obstruct"])
}

# na = "": Nikolai Astrup's mp_id is the literal string "NA"
questions <- read_csv(predictions_path, show_col_types = FALSE) |>
  inner_join(read_csv("data/mp/question_covariates.csv", show_col_types = FALSE, na = ""), by = "id")
category_shares <- as.matrix(questions[CATEGORIES])
questions <- questions |>
  mutate(entropy_categories = normalised_entropy(category_shares),
         entropy_top_level  = normalised_entropy(to_top_level(category_shares)),
         mass_off_dominant  = 1 - apply(category_shares, 1, max),
         oversight = account + infogather, issue_competition = persrep + partyrep,
         obstruction = obstruct)

bridge <- read_csv("data/lameduck/mp_name_bridge.csv", show_col_types = FALSE, na = "") |>
  filter(!is.na(mp_id)) |>
  transmute(mp_id, election, meeting_date = as.Date(Meeting_ed),
            loser = as.integer(win_lose == "loser"),
            period = match(election, ELECTION_YEARS) - 1)

lameduck <- questions |>
  inner_join(bridge, by = c("mp_id", "period"), relationship = "many-to-one") |>
  mutate(question_date  = as.Date(date),
         treatment      = as.integer(question_date >= meeting_date),
         treatmentloser = treatment * loser,
         rep_election   = paste(mp_id, election, sep = "_"),
         yearmonth      = floor_date(question_date, "month"),
         months_from_meeting = as.numeric(question_date - meeting_date) / 30.44)
losers_before <- filter(lameduck, loser == 1, treatment == 0)

lameduck_estimate <- function(outcome) {
  model <- feols(as.formula(sprintf("%s ~ treatmentloser | yearmonth + rep_election", outcome)),
                 data = lameduck, cluster = ~mp_id, notes = FALSE)
  row <- summary(model)$coeftable[1, ]
  tibble(outcome, estimate = row[1], std_error = row[2], p_value = row[4])
}

# Tilt each question's distribution by common multiplicative weights (raking) until the
# mean matches `target_mean`; return the implied change in mean entropy.
mechanical_entropy_change <- function(shares, target_mean) {
  weights <- rep(1, ncol(shares))
  for (i in 1:500) {
    tilted  <- sweep(shares, 2, weights, `*`)
    tilted  <- tilted / rowSums(tilted)
    weights <- weights * target_mean / colMeans(tilted)
  }
  mean(normalised_entropy(tilted)) - mean(normalised_entropy(shares))
}
shifted_mean <- function(shares, shift) {
  target <- pmax(colMeans(shares) + shift, 1e-6)
  target / sum(target)
}

category_before  <- as.matrix(losers_before[CATEGORIES])
top_level_before <- to_top_level(category_before)
category_shift   <- map_dbl(CATEGORIES, \(y) lameduck_estimate(y)$estimate)
top_level_shift  <- map_dbl(TOP_LEVEL,  \(y) lameduck_estimate(y)$estimate)
uniform_tilt_benchmark <- c(
  entropy_categories = mechanical_entropy_change(category_before, shifted_mean(category_before, category_shift)),
  entropy_top_level  = mechanical_entropy_change(top_level_before, shifted_mean(top_level_before, top_level_shift)),
  mass_off_dominant  = NA)

cat("\n=== LAME DUCK: multifunctionality ===\n")
cat("MP-terms:", n_distinct(lameduck$rep_election), "| treated questions:", sum(lameduck$treatmentloser), "\n")
map_dfr(ENTROPY_OUTCOMES, \(y) lameduck_estimate(y) |> mutate(baseline = mean(losers_before[[y]]))) |>
  mutate(uniform_tilt_benchmark = uniform_tilt_benchmark[outcome],
         relative = estimate / baseline,
         across(where(is.double), \(x) signif(x, 3))) |>
  print(width = Inf)

cat("\npre-trend (losers' slope over the 24 months before their meeting):\n")
for (y in c("entropy_categories", "entropy_top_level")) {
  m <- feols(as.formula(sprintf("%s ~ loser:months_from_meeting | yearmonth + rep_election", y)),
             data = filter(lameduck, treatment == 0, months_from_meeting > -24),
             cluster = ~mp_id, notes = FALSE)
  cat(sprintf("  %-20s slope %8.5f (SE %.5f, p = %.2f)\n", y, coef(m), se(m), pvalue(m)))
}

cat("\nevent study, entropy_categories (reference: the six months before the meeting):\n")
event_data <- lameduck |>
  filter(abs(months_from_meeting) <= 18) |>
  mutate(bin = cut(months_from_meeting, breaks = c(-18, -12, -6, 0, 6, 12, 18),
                   labels = c("-18:-12", "-12:-6", "-6:0", "0:6", "6:12", "12:18")))
print(signif(summary(feols(entropy_categories ~ i(bin, loser, ref = "-6:0") | yearmonth + rep_election,
                           data = event_data, cluster = ~mp_id, notes = FALSE))$coeftable, 3))

term_strata <- lameduck |>
  group_by(rep_election, loser) |>
  summarise(post = sum(treatment), .groups = "drop") |>
  mutate(stratum = cut(post, breaks = c(-1, 0, 1, 2, 5, 15, Inf)))
observed <- as.data.frame(coef(feols(.[ENTROPY_OUTCOMES] ~ treatmentloser | yearmonth + rep_election,
                                     data = lameduck, notes = FALSE)))
set.seed(RI_SEED)
permuted <- map_dfr(seq_len(RI_DRAWS), \(i) {
  reassigned <- term_strata |> group_by(stratum) |> mutate(loser = sample(loser)) |>
    ungroup() |> select(rep_election, permuted_loser = loser)
  d <- lameduck |> left_join(reassigned, by = "rep_election") |>
    mutate(treatmentloser = treatment * permuted_loser)
  as.data.frame(coef(feols(.[ENTROPY_OUTCOMES] ~ treatmentloser | yearmonth + rep_election,
                           data = d, notes = FALSE)))
})
cat("\nrandomisation inference (", RI_DRAWS, " stratified draws):\n", sep = "")
walk(ENTROPY_OUTCOMES, \(y) {
  obs  <- observed$treatmentloser[observed$lhs == y]
  null <- permuted$treatmentloser[permuted$lhs == y]
  cat(sprintf("  %-20s observed %8.4f | p = %.3f\n", y, obs, mean(abs(null) >= abs(obs))))
})

# Where multifunctionality varies, across the whole corpus: between MPs, between sessions,
# and whether government status moves it (compare the lame-duck interval against this)
cat("\n=== corpus: where does multifunctionality vary? ===\n")
cat("entropy_categories: mean", round(mean(questions$entropy_categories), 3),
    "| SD", round(sd(questions$entropy_categories), 3), "\n")
cat("share of variance between MPs:",
    round(r2(feols(entropy_categories ~ 1 | mp_id, questions, notes = FALSE), "r2"), 3),
    "| between sessions:",
    round(r2(feols(entropy_categories ~ 1 | session_id, questions, notes = FALSE), "r2"), 3), "\n")
government_model <- feols(entropy_categories ~ in_government | mp_id,
                          data = filter(questions, !is.na(in_government)), cluster = ~mp_id, notes = FALSE)
cat(sprintf("government status, within MP: %.4f (SE %.4f, p = %.2g)\n",
            coef(government_model), se(government_model), pvalue(government_model)))
