#### DOES THE MEASURE CHANGE THE ANSWER? SOFT SHARES VS SINGLE LABELS VS COUNTS ####
# Reruns the lame-duck and government-status designs from analyse_function_predictions.R
# with the outcome built three ways:
#   soft    -- the predicted share of each function (the paper's measure)
#   argmax  -- a single label per question, as a single-label classifier would give it,
#              forced at the category level (5-way) and at the top level (3-way)
#   count   -- questions per MP-month (volume), in total and by function (PPML)
#
# The argmax is taken from the soft predictions themselves, so it agrees with them on
# direction almost by construction; what it can distort is size. Counts can reverse the
# reading, because volume and composition move separately.
#
# The count panels are approximate. There is no record here of when an MP was sitting,
# so months without questions inside the window count as zero.
#
# Usage: Rscript validation/compare_soft_argmax_count.R [predictions.csv]

suppressMessages({ library(tidyverse); library(fixest) })

CATEGORIES <- c("account", "infogather", "persrep", "partyrep", "obstruct")
ELECTION_YEARS <- c(1997, 2001, 2005, 2009, 2013, 2017, 2021, 2025)
# The election before 1997 is included so the 1997 term has a start date
ELECTION_DATES <- as.Date(c("1993-09-13", "1997-09-15", "2001-09-10", "2005-09-12", "2009-09-14",
                            "2013-09-09", "2017-09-11", "2021-09-13", "2025-09-08"))
CABINET_TO_CORPUS_PARTY <- c(Ap = "A")
RI_DRAWS <- 1000
RI_SEED  <- 382132

args <- commandArgs(trailingOnly = TRUE)
predictions_path <- if (length(args)) args[1] else "data/proportions_norbert4_ldl_llm.csv"
cat("predictions:", predictions_path, "\n")

# na = "": Nikolai Astrup's mp_id is the literal string "NA"
questions <- read_csv(predictions_path, show_col_types = FALSE) |>
  inner_join(read_csv("data/mp/question_covariates.csv", show_col_types = FALSE, na = ""), by = "id") |>
  mutate(oversight         = account + infogather,
         issue_competition = persrep + partyrep,
         yearmonth         = floor_date(as.Date(date), "month"))

category_shares  <- as.matrix(questions[CATEGORIES])
top_level_shares <- cbind(oversight = questions$oversight,
                          issue_competition = questions$issue_competition,
                          obstruction = questions$obstruct)
questions <- questions |>
  mutate(argmax_category  = CATEGORIES[max.col(category_shares, ties.method = "first")],
         argmax_top_level = colnames(top_level_shares)[max.col(top_level_shares, ties.method = "first")],
         ic_argmax_category  = as.integer(argmax_category %in% c("persrep", "partyrep")),
         ic_argmax_top_level = as.integer(argmax_top_level == "issue_competition"),
         ov_argmax_category  = as.integer(argmax_category %in% c("account", "infogather")),
         ov_argmax_top_level = as.integer(argmax_top_level == "oversight"),
         account_argmax    = as.integer(argmax_category == "account"),
         infogather_argmax = as.integer(argmax_category == "infogather"),
         persrep_argmax    = as.integer(argmax_category == "persrep"),
         partyrep_argmax   = as.integer(argmax_category == "partyrep"))

estimate <- function(data, outcome, treatment, fixed_effects, estimator = feols) {
  model <- estimator(as.formula(sprintf("%s ~ %s | %s", outcome, treatment, fixed_effects)),
                     data = data, cluster = ~mp_id, notes = FALSE)
  row <- summary(model)$coeftable[1, ]
  tibble(outcome, estimate = row[1], std_error = row[2], p_value = row[4], n = nobs(model))
}

# Share and single-label effects, with the effect relative to the untreated mean
print_share_results <- function(results) {
  print(results |> mutate(relative = round(estimate / baseline, 2),
                          across(c(estimate, std_error, baseline), \(x) signif(x, 3)),
                          p_value = signif(p_value, 2)), n = Inf, width = Inf)
}

# PPML estimates are log changes; report them as percent changes too
print_count_results <- function(results) {
  print(results |> mutate(percent_change = round(100 * (exp(estimate) - 1)),
                          across(c(estimate, std_error), \(x) signif(x, 3)),
                          p_value = signif(p_value, 2)), n = Inf, width = Inf)
}


## LAME DUCK ------------------------------------------------------------------
bridge <- read_csv("data/lameduck/mp_name_bridge.csv", show_col_types = FALSE, na = "") |>
  filter(!is.na(mp_id)) |>
  transmute(mp_id, election, meeting_date = as.Date(Meeting_ed),
            loser = as.integer(win_lose == "loser"),
            period = match(election, ELECTION_YEARS) - 1)

lameduck <- questions |>
  inner_join(bridge, by = c("mp_id", "period"), relationship = "many-to-one") |>
  mutate(treatment = as.integer(as.Date(date) >= meeting_date),
         treatmentloser = treatment * loser,
         rep_election = paste(mp_id, election, sep = "_"))

loser_baseline <- \(y) mean(lameduck[[y]][lameduck$loser == 1 & lameduck$treatment == 0])

cat("\n=== LAME DUCK: question level (share or single-label indicator) ===\n")
cat("MP-terms:", n_distinct(lameduck$rep_election), "| treated questions:", sum(lameduck$treatmentloser), "\n")
c("issue_competition", "ic_argmax_category", "ic_argmax_top_level",
  "oversight", "ov_argmax_category", "ov_argmax_top_level",
  "persrep", "persrep_argmax", "partyrep", "partyrep_argmax",
  "account", "account_argmax", "infogather", "infogather_argmax") |>
  map_dfr(\(y) estimate(lameduck, y, "treatmentloser", "yearmonth + rep_election") |>
            mutate(baseline = loser_baseline(y))) |>
  print_share_results()

# Randomisation inference under the same stratified permutations for all three measures,
# as in analyse_function_predictions.R
term_strata <- lameduck |>
  group_by(rep_election, loser) |>
  summarise(post = sum(treatment), .groups = "drop") |>
  mutate(stratum = cut(post, breaks = c(-1, 0, 1, 2, 5, 15, Inf)))
ri_outcomes <- c("issue_competition", "ic_argmax_category", "ic_argmax_top_level")
observed <- as.data.frame(coef(feols(.[ri_outcomes] ~ treatmentloser | yearmonth + rep_election,
                                     data = lameduck, notes = FALSE)))
set.seed(RI_SEED)
permuted <- map_dfr(seq_len(RI_DRAWS), \(i) {
  reassigned <- term_strata |> group_by(stratum) |> mutate(loser = sample(loser)) |>
    ungroup() |> select(rep_election, permuted_loser = loser)
  d <- lameduck |> left_join(reassigned, by = "rep_election") |>
    mutate(treatmentloser = treatment * permuted_loser)
  as.data.frame(coef(feols(.[ri_outcomes] ~ treatmentloser | yearmonth + rep_election,
                           data = d, notes = FALSE)))
})
cat("\nrandomisation inference (", RI_DRAWS, " stratified draws):\n", sep = "")
walk(ri_outcomes, \(y) {
  obs  <- observed$treatmentloser[observed$lhs == y]
  null <- permuted$treatmentloser[permuted$lhs == y]
  cat(sprintf("  %-20s observed %7.4f | p = %.3f | null SD %.4f\n",
              y, obs, mean(abs(null) >= abs(obs)), sd(null)))
})

# MP-month panel over each term, zero months included. The meeting month is partly
# treated, so it is dropped rather than assigned.
first_corpus_month <- floor_date(min(as.Date(questions$date)), "month")
lameduck_panel <- lameduck |>
  distinct(rep_election, mp_id, period, meeting_date, loser) |>
  mutate(term_start = pmax(floor_date(ELECTION_DATES[period + 1], "month"), first_corpus_month),
         term_end   = floor_date(ELECTION_DATES[period + 2], "month"),
         yearmonth  = map2(term_start, term_end, \(a, b) seq(a, b, by = "month"))) |>
  unnest(yearmonth) |>
  filter(yearmonth != floor_date(meeting_date, "month")) |>
  mutate(treatmentloser = as.integer(yearmonth > meeting_date) * loser) |>
  left_join(lameduck |>
              group_by(rep_election, yearmonth) |>
              summarise(questions = n(),
                        ic_argmax_questions   = sum(ic_argmax_category),
                        ov_argmax_questions   = sum(ov_argmax_category),
                        ic_weighted_questions = sum(issue_competition),
                        ov_weighted_questions = sum(oversight), .groups = "drop"),
            by = c("rep_election", "yearmonth")) |>
  mutate(across(ends_with("questions"), \(x) coalesce(x, 0)))

cat("\n=== LAME DUCK: MP-month counts (PPML) ===\n")
cat("MP-months:", nrow(lameduck_panel), "\n")
c("questions", "ic_argmax_questions", "ov_argmax_questions",
  "ic_weighted_questions", "ov_weighted_questions") |>
  map_dfr(\(y) estimate(lameduck_panel, y, "treatmentloser", "yearmonth + rep_election", fepois)) |>
  print_count_results()


## GOVERNMENT STATUS ----------------------------------------------------------
government <- questions |> filter(!is.na(in_government))
opposition_baseline <- \(y) mean(government[[y]][!government$in_government])

government_outcomes <- c("account", "account_argmax", "infogather", "infogather_argmax",
                         "oversight", "ov_argmax_category", "ov_argmax_top_level",
                         "issue_competition", "ic_argmax_category", "ic_argmax_top_level")

# MP fixed effects as in analyse_function_predictions.R, then with month fixed effects too
for (fixed_effects in c("mp_id", "mp_id + yearmonth")) {
  cat("\n=== GOVERNMENT STATUS: question level, FE:", fixed_effects, "===\n")
  map_dfr(government_outcomes, \(y) estimate(government, y, "in_government", fixed_effects) |>
            mutate(baseline = opposition_baseline(y))) |>
    print_share_results()
}

# MP-month panel: months between an MP's first and last question in each period, zeros
# filled. Government status comes from the MP's party and the cabinet in office mid-month.
# Month fixed effects are needed here, since question volume grew steeply over the corpus.
cabinets <- read_csv("data/mp/cabinets.csv", show_col_types = FALSE) |>
  filter(StartYear >= 1990) |>
  transmute(cabinet_parties = CabinetPartiesNor, from = as.Date(From),
            to = coalesce(as.Date(To), Sys.Date()))

government_panel <- government |>
  group_by(mp_id, period) |>
  summarise(party = names(which.max(table(party))),
            first_month = min(yearmonth), last_month = max(yearmonth), .groups = "drop") |>
  mutate(yearmonth = map2(first_month, last_month, \(a, b) seq(a, b, by = "month"))) |>
  unnest(yearmonth) |>
  mutate(mid_month = yearmonth + 14) |>
  left_join(cabinets, by = join_by(between(mid_month, from, to))) |>
  mutate(in_government = map2_lgl(party, cabinet_parties, \(p, c) {
    if (is.na(c)) return(FALSE)
    parties <- str_split_1(c, "\\+")
    p %in% unname(coalesce(CABINET_TO_CORPUS_PARTY[parties], parties))
  })) |>
  left_join(government |>
              group_by(mp_id, period, yearmonth) |>
              summarise(questions = n(),
                        account_argmax_questions      = sum(account_argmax),
                        infogather_argmax_questions   = sum(infogather_argmax),
                        ic_argmax_questions           = sum(ic_argmax_category),
                        account_weighted_questions    = sum(account),
                        infogather_weighted_questions = sum(infogather),
                        ic_weighted_questions         = sum(issue_competition), .groups = "drop"),
            by = c("mp_id", "period", "yearmonth")) |>
  mutate(across(ends_with("questions"), \(x) coalesce(x, 0)))

cat("\n=== GOVERNMENT STATUS: MP-month counts (PPML, FE: mp_id + yearmonth) ===\n")
cat("MP-months:", nrow(government_panel),
    "| share in government:", round(mean(government_panel$in_government), 3), "\n")
c("questions", "account_argmax_questions", "infogather_argmax_questions", "ic_argmax_questions",
  "account_weighted_questions", "infogather_weighted_questions", "ic_weighted_questions") |>
  map_dfr(\(y) estimate(government_panel, y, "in_government", "mp_id + yearmonth", fepois)) |>
  print_count_results()
