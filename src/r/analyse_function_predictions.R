#### DOWNSTREAM TESTS ON PREDICTED FUNCTION DISTRIBUTIONS ####
# Runs the two theoretical tests against a predictions file, so any model's
# output can be checked on the same designs.
#
#   1. Government status  -- within-MP, do governing-party MPs shift from holding
#      the executive to account towards gathering information from it?
#   2. Election cycle     -- does issue competition rise as an election nears?
#
# Usage: Rscript src/r/analyse_function_predictions.R [predictions.csv]

suppressMessages({ library(tidyverse); library(fixest) })

CATEGORIES <- c("account", "infogather", "persrep", "partyrep", "obstruct")

args <- commandArgs(trailingOnly = TRUE)
source("src/r/label_version.R")
predictions_path <- if (length(args)) args[1] else version_path("proportions_norbert4xl_ldl_llm.csv")
cat("predictions:", predictions_path, "\n\n")

predictions <- read_csv(predictions_path, show_col_types = FALSE)
# na = "": Nikolai Astrup's mp_id is the literal string "NA"
covariates  <- read_csv("data/mp/question_covariates.csv", show_col_types = FALSE, na = "")

# The framework is hierarchical, so the tests are run at two levels. BETWEEN asks
# which logic a question serves; WITHIN asks how that logic is carried out, given
# that it is. The within-logic outcomes are shares of their own logic, so they are
# unaffected by how much of the question is doing anything else.
questions <- inner_join(predictions, covariates, by = "id") |>
  mutate(oversight         = account + infogather,
         issue_competition = persrep + partyrep,
         account_share_of_oversight = account / oversight,
         party_share_of_issuecomp   = partyrep / issue_competition)

BETWEEN_OUTCOMES <- c("oversight", "issue_competition", "obstruct")
WITHIN_OUTCOMES  <- c("account_share_of_oversight", "party_share_of_issuecomp")

# Runs one treatment across every level of the hierarchy plus the five raw
# categories, so a finding can be read as "which logic" against "how".
estimate_at_all_levels <- function(data, treatment, fixed_effects, cluster_by) {
  # Obstruction is a logic and a category at once, so it would otherwise appear twice.
  outcomes <- unique(c(BETWEEN_OUTCOMES, WITHIN_OUTCOMES, CATEGORIES))
  map_dfr(outcomes, \(y) {
    m <- feols(as.formula(sprintf("%s ~ %s | %s", y, treatment, fixed_effects)),
               data = data, cluster = as.formula(paste0("~", cluster_by)), notes = FALSE)
    s <- summary(m)$coeftable[grep(treatment, rownames(summary(m)$coeftable))[1], ]
    tibble(level = case_when(y %in% BETWEEN_OUTCOMES ~ "between",
                             y %in% WITHIN_OUTCOMES  ~ "within",
                             TRUE                    ~ "category"),
           outcome = y, estimate = signif(s[1], 3), std_error = signif(s[2], 3),
           p_value = signif(s[4], 3))
  })
}

cat("questions with predictions and covariates:", nrow(questions), "\n\n")


## 1. GOVERNMENT STATUS ------------------------------------------------------
# MP fixed effects, so the contrast is within the same legislator moving in and
# out of government rather than between different kinds of legislator.
cat("=== 1. in government, within MP ===\n")
print(estimate_at_all_levels(questions, "in_government", "mp_id", "mp_id"))

# The within-oversight share is a ratio, so it is noisiest where the denominator is
# small. The log-ratio is immune to that and gives the effect in odds terms.
cat("\nlog(account / infogather), same design:\n")
print(signif(summary(feols(I(log(account / infogather)) ~ in_government | mp_id,
                           data = questions, cluster = ~mp_id, notes = FALSE))$coeftable, 4))


## 2. ELECTION CYCLE ---------------------------------------------------------
# Parliament is largely inactive June-October, so a raw month count picks up the
# recess rather than the campaign. Restrict to sitting months and control for
# the calendar month.
cat("\n=== 2. months to election, within MP (sitting months only) ===\n")
cycle_data <- questions |>
  filter(!is.na(months_to_election), !month(date) %in% c(6, 7, 8, 9, 10)) |>
  mutate(calendar_month = factor(month(date)))

cycle_models <- map(c("issue_competition", CATEGORIES), \(y) {
  feols(as.formula(paste0(y, " ~ months_to_election + calendar_month | mp_id")),
        data = cycle_data, cluster = ~mp_id, notes = FALSE)
})
names(cycle_models) <- c("issue_competition", CATEGORIES)

cycle_results <- imap_dfr(cycle_models, \(m, y) {
  s <- summary(m)$coeftable["months_to_election", ]
  tibble(outcome = y, per_month = s[1], std_error = s[2], p_value = s[4],
         over_48_months = s[1] * 48)
})
print(cycle_results |> mutate(across(where(is.numeric), \(x) signif(x, 3))))
