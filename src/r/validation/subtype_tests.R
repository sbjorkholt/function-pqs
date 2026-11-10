#### CANDIDATE TESTS OF THE SUB-TYPES WITHIN ISSUE COMPETITION ####
# First look at two tests that should separate personal representation (persrep)
# from partisan campaigning (partyrep). The expected signs were written down before
# either of them was run, and both are printed whatever they show.
#
# 1. Local economic shock (Finseraas, Høyland and Søyland 2021). Oil prices fell
#    from mid-2014 and unemployment rose along the south-west coast. MPs from those
#    districts should turn to their district.
#      Expected: persrep up, partyrep down, for oil-district MPs after October 2014.
#      Design: questions from the 2009-10 to 2016-17 sessions, MP and month fixed
#      effects. Oil districts are Rogaland, Hordaland, Møre og Romsdal and the two
#      Agder counties; Rogaland alone is the stricter version.
# 2. Constituency focus (Kellermann 2016; Borghetto et al. 2020; Zittel et al. 2019).
#    MPs from small districts are closer to, and more dependent on, their district.
#      Expected: persrep falls with the number of seats in the district, partyrep
#      rises; Oslo lowest on persrep.
#      Design: between MPs, party-by-term fixed effects. Seats are the 2013
#      allocation, used for all terms.
#
# Standard errors are clustered on MP. Outcomes are the predicted shares, plus the
# partisan share of issue competition, partyrep / (persrep + partyrep).
#
# Usage:  Rscript src/r/validation/subtype_tests.R
# Output: printed only

library(tidyverse)
library(fixest)
source("src/r/label_version.R")

OIL_DISTRICTS <- c("Ro", "Ho", "MR", "VA", "AA")
SHOCK_DATE    <- as.Date("2014-10-01")
SEATS_2013 <- c(Os = 19, Ak = 17, Ho = 16, Ro = 14, ST = 10, "Øs" = 9, No = 9, Bu = 9, MR = 9,
                He = 7, Op = 7, Ve = 7, Te = 6, VA = 6, Tr = 6, NT = 5, Fi = 5, AA = 4, SF = 4)
OUTCOMES <- c("persrep", "partyrep", "partisan_share_of_issue_competition", "account", "infogather")

# na = "": Nikolai Astrup's mp_id is the literal string "NA" (see README).
questions <- read_csv("data/mp/question_covariates.csv", show_col_types = FALSE, na = "") |>
  inner_join(read_csv(version_path("proportions_norbert4xl_ldl_llm.csv"), show_col_types = FALSE), by = "id") |>
  mutate(date = as.Date(date),
         yearmonth = format(date, "%Y-%m"),
         partisan_share_of_issue_competition = partyrep / (persrep + partyrep),
         seats = SEATS_2013[county]) |>
  filter(date > as.Date("1990-01-01"))        # 21 questions have no send date

report <- function(models, term) {
  imap_dfr(models, \(model, outcome) {
    row <- coeftable(model)[term, ]
    tibble(outcome, estimate = row[1], std_error = row[2], p_value = row[4], n = nobs(model))
  }) |> mutate(across(c(estimate, std_error), \(x) round(x, 4)), p_value = round(p_value, 3))
}
fit_all <- function(data, rhs, fixed_effects) {
  set_names(OUTCOMES) |>
    map(\(y) feols(as.formula(sprintf("%s ~ %s | %s", y, rhs, fixed_effects)), data = data,
                   cluster = ~mp_id, notes = FALSE))
}

## 1. Oil-price shock -------------------------------------------------------------
cat("=== 1. Oil-price shock: oil-district MPs after October 2014 ===\n")
shock <- questions |>
  filter(session_id >= "2009-2010", session_id <= "2016-2017") |>
  mutate(oil_district = county %in% OIL_DISTRICTS, rogaland = county == "Ro",
         after = date >= SHOCK_DATE, oil_after = as.integer(oil_district & after),
         rogaland_after = as.integer(rogaland & after))
cat("questions:", nrow(shock), "| from oil districts:", sum(shock$oil_district),
    "| of which after the shock:", sum(shock$oil_after),
    "| oil-district MPs asking on both sides:",
    shock |> filter(oil_district) |> group_by(mp_id) |> filter(n_distinct(after) == 2) |> pull(mp_id) |> n_distinct(), "\n")
cat("Oil districts (expected: persrep +, partyrep -):\n")
print(report(fit_all(shock, "oil_after", "mp_id + yearmonth"), "oil_after"))
cat("Rogaland only, other oil districts left out:\n")
print(report(fit_all(filter(shock, rogaland | !oil_district), "rogaland_after", "mp_id + yearmonth"), "rogaland_after"))
cat("By session, oil districts against the rest (reference 2013-2014, the last session before the shock):\n")
by_session <- feols(persrep ~ i(session_id, oil_district, ref = "2013-2014") | mp_id + yearmonth,
                    data = shock, cluster = ~mp_id, notes = FALSE)
print(round(coeftable(by_session)[, c(1, 2, 4)], 3))

## 2. District size ------------------------------------------------------------------
cat("\n=== 2. District size, between MPs (expected: persrep falls with seats, partyrep rises) ===\n")
district <- questions |> filter(!is.na(seats)) |> mutate(party_period = paste(party, period), oslo = as.integer(county == "Os"))
cat("questions:", nrow(district), "| MPs:", n_distinct(district$mp_id), "\n")
cat("Per doubling of district seats (log2), party-by-term fixed effects:\n")
print(report(fit_all(district, "log2(seats)", "party_period"), "log2(seats)"))
cat("Same, without Oslo:\n")
print(report(fit_all(filter(district, oslo == 0), "log2(seats)", "party_period"), "log2(seats)"))
cat("Mean shares by district, smallest to largest:\n")
print(district |> group_by(county, seats) |>
        summarise(questions = n(), persrep = round(mean(persrep), 3), partyrep = round(mean(partyrep), 3), .groups = "drop") |>
        arrange(seats, county), n = 20)
