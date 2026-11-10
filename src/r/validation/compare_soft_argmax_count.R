#### DOES THE MEASURE CHANGE THE ANSWER? SOFT SHARES VS SINGLE LABELS VS COUNTS ####
# Reruns the government-status design from analyse_function_predictions.R with the
# outcome built three ways:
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
# Usage: Rscript src/r/validation/compare_soft_argmax_count.R [predictions.csv]

suppressMessages({ library(tidyverse); library(fixest) })

CATEGORIES <- c("account", "infogather", "persrep", "partyrep", "obstruct")
CABINET_TO_CORPUS_PARTY <- c(Ap = "A")

args <- commandArgs(trailingOnly = TRUE)
source("src/r/label_version.R")
predictions_path <- if (length(args)) args[1] else version_path("proportions_norbert4xl_ldl_llm.csv")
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
