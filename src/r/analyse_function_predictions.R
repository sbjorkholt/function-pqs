#### DOWNSTREAM TESTS ON PREDICTED FUNCTION DISTRIBUTIONS ####
# Runs the three theoretical tests against a predictions file, so any model's
# output can be checked on the same designs.
#
#   1. Government status  -- within-MP, do governing-party MPs shift from holding
#      the executive to account towards gathering information from it?
#   2. Election cycle     -- does issue competition rise as an election nears?
#   3. Lame-duck status   -- among MPs in a contested nomination fight, do those
#      who lose reduce issue competition after the nomination meeting?
#
# The lame-duck design and its treatment coding come from Fiva & Nedregard (2023);
# mp_name_bridge.csv maps their representative names onto Storting MP ids.
#
# Usage: Rscript src/r/analyse_function_predictions.R [predictions.csv]

suppressMessages({ library(tidyverse); library(fixest) })

CATEGORIES <- c("account", "infogather", "persrep", "partyrep", "obstruct")
ELECTION_YEARS <- c(1997, 2001, 2005, 2009, 2013, 2017, 2021, 2025)
RI_DRAWS <- 2000
RI_SEED  <- 382132

args <- commandArgs(trailingOnly = TRUE)
predictions_path <- if (length(args)) args[1] else "data/proportions_norbert4_ldl_llm.csv"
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


## 3. LAME DUCK --------------------------------------------------------------
# Fiva & Nedregard's design: every MP in the candidate pool is a potential control,
# `loser` marks those who lost a contested nomination, and treatment begins at the
# nomination meeting. Date fixed effects absorb the common time path, so no free
# `post` term is estimated; MP-election fixed effects absorb everything constant
# within a term, including loser status itself.
cat("\n=== 3. lame duck ===\n")
bridge <- read_csv("data/lameduck/mp_name_bridge.csv", show_col_types = FALSE, na = "") |>
  filter(!is.na(mp_id)) |>
  transmute(mp_id, election, meeting_date = as.Date(Meeting_ed),
            loser  = as.integer(win_lose == "loser"),
            period = match(election, ELECTION_YEARS) - 1)

lameduck_data <- questions |>
  inner_join(bridge, by = c("mp_id", "period"), relationship = "many-to-one") |>
  mutate(question_date  = as.Date(date),
         treatment      = as.integer(question_date >= meeting_date),
         treatmentloser = treatment * loser,
         rep_election   = paste(mp_id, election, sep = "_"),
         yearmonth      = str_sub(as.character(question_date), 1, 7),
         months_from_meeting = as.numeric(question_date - meeting_date) / 30.44)

cat("MP-terms:", n_distinct(lameduck_data$rep_election),
    "| loser MP-terms:", n_distinct(lameduck_data$rep_election[lameduck_data$loser == 1]),
    "| treated questions:", sum(lameduck_data$treatmentloser), "\n\n")

lameduck_model <- feols(issue_competition ~ treatmentloser | yearmonth + rep_election,
                        data = lameduck_data, cluster = ~mp_id, notes = FALSE)
observed <- coef(lameduck_model)["treatmentloser"]

print(estimate_at_all_levels(lameduck_data, "treatmentloser",
                             "yearmonth + rep_election", "mp_id"))

cat("\npre-trend (losers' slope over the 24 months before their own meeting):\n")
pre_trend <- feols(issue_competition ~ loser:months_from_meeting | yearmonth + rep_election,
                   data = filter(lameduck_data, treatment == 0, months_from_meeting > -24),
                   cluster = ~mp_id, notes = FALSE)
print(signif(summary(pre_trend)$coeftable, 4))

cat("\nevent study (reference: the six months before the meeting):\n")
event_data <- lameduck_data |>
  filter(abs(months_from_meeting) <= 18) |>
  mutate(bin = cut(months_from_meeting, breaks = c(-18, -12, -6, 0, 6, 12, 18),
                   labels = c("-18:-12", "-12:-6", "-6:0", "0:6", "6:12", "12:18")))
print(signif(summary(feols(issue_competition ~ i(bin, loser, ref = "-6:0") | yearmonth + rep_election,
                           data = event_data, cluster = ~mp_id, notes = FALSE))$coeftable, 4))

# Losers stop asking questions once they are lame ducks, so a freely permuted
# treatment group gets far more post-meeting questions than the real one (mean 274
# against the observed 98). That makes the null distribution roughly half as wide
# as the estimator's real uncertainty and drives the p-value to zero regardless of
# the effect. Stratifying on post-meeting exposure keeps placebo losers comparable.
cat("\nrandomisation inference, stratified on post-meeting exposure:\n")
term_strata <- lameduck_data |>
  group_by(rep_election, loser) |>
  summarise(post = sum(treatment), .groups = "drop") |>
  mutate(stratum = cut(post, breaks = c(-1, 0, 1, 2, 5, 15, Inf)))

set.seed(RI_SEED)
permuted <- map_dbl(seq_len(RI_DRAWS), \(i) {
  reassigned <- term_strata |> group_by(stratum) |> mutate(loser = sample(loser)) |>
    ungroup() |> select(rep_election, permuted_loser = loser)
  d <- lameduck_data |> left_join(reassigned, by = "rep_election") |>
    mutate(treatmentloser = treatment * permuted_loser)
  coef(feols(issue_competition ~ treatmentloser | yearmonth + rep_election,
             data = d, notes = FALSE))["treatmentloser"]
})
cat(sprintf("observed %.4f | p = %.3f (%d of %d draws) | null SD %.4f\n",
            observed, mean(abs(permuted) >= abs(observed)),
            sum(abs(permuted) >= abs(observed)), RI_DRAWS, sd(permuted)))
