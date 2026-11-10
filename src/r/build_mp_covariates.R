#### MP-LEVEL COVARIATES FOR THE ANALYSIS ####
# Joins the question corpus to MP attributes and cabinet composition, producing the
# independent variables step 7 needs. Sources are copied from the question_gender
# project (data/mp/), which scraped them from the Storting API.
#
# Derived here:
#   gender, age_at_question
#   in_government   -- asker's party was in cabinet on the day the question was sent
#   cabinet, cabinet_type (majority/minority), pm_party
#   months_to_election, election_year
#   asks_again_next_period -- proxy for continued service: does this MP appear in the
#     corpus in the following parliamentary period? Absence conflates retirement,
#     defeat, and simply not asking questions, so treat it as a floor.
#
# Output: data/mp/question_covariates.csv

library(tidyverse)

ELECTIONS <- as.Date(c("1997-09-15","2001-09-10","2005-09-12","2009-09-14",
                       "2013-09-09","2017-09-11","2021-09-13","2025-09-08"))

EARLIEST_SEND_DATE <- as.Date("1990-01-01")   # the corpus starts in the 1990s

mps <- read_csv("data/mp/all_mps_ministers.csv", show_col_types = FALSE) |>
  distinct(mp_id, gender, birth)

# The corpus and the cabinet file disagree on Labour's code: "A" vs "Ap". Left
# unhandled this silently marks every Labour question as opposition, across four
# cabinets. Any other divergence should stop the script rather than pass quietly.
CABINET_TO_CORPUS_PARTY <- c(Ap = "A")

cabinets <- read_csv("data/mp/cabinets.csv", show_col_types = FALSE) |>
  filter(StartYear >= 1990) |>
  transmute(cabinet = cabinet_short, cabinet_parties = CabinetPartiesNor,
            cabinet_type = CabinetType, pm_party = str_split_i(CabinetPartiesNor, "\\+", 1),
            from = as.Date(From), to = coalesce(as.Date(To), Sys.Date()))

cabinet_party_codes <- cabinets$cabinet_parties |> str_split("\\+") |> unlist() |> unique() |>
  (\(x) coalesce(CABINET_TO_CORPUS_PARTY[x], x))() |> unname() |> sort()

questions <- read_csv("data/wpqs.csv", show_col_types = FALSE,
                      col_select = c(id, question_from_id, question_from_party_id,
                                     question_from_county_id, session_id, sendt_date)) |>
  mutate(date = as.Date(sendt_date)) |>
  # The API stores a missing send date as 0001-01-01 (21 questions). Left in, they
  # get a cabinet-less date, period 0 and some 24,000 months to the next election,
  # so they are dropped with the truly missing dates.
  filter(!is.na(date), date >= EARLIEST_SEND_DATE)

# Cabinet in office on the day the question was sent
covariates <- questions |>
  left_join(mps, by = c("question_from_id" = "mp_id")) |>
  mutate(age_at_question = as.numeric(date - birth) / 365.25) |>
  left_join(cabinets, by = join_by(between(date, from, to))) |>
  mutate(
    in_government = map2_lgl(question_from_party_id, cabinet_parties, \(p, c) {
      if (is.na(c) || is.na(p)) return(FALSE)
      parties <- str_split_1(c, "\\+")
      p %in% unname(coalesce(CABINET_TO_CORPUS_PARTY[parties], parties))
    }),
    months_to_election = map_dbl(date, \(d) {
      nxt <- ELECTIONS[ELECTIONS >= d]
      if (!length(nxt)) NA_real_ else as.numeric(min(nxt) - d) / 30.44
    }),
    election_year = year(date) %in% year(ELECTIONS)
  )

# Continued service: seen again in the parliamentary period after this one.
period_of <- \(d) findInterval(d, ELECTIONS)
covariates <- covariates |>
  mutate(period = period_of(date)) |>
  group_by(question_from_id) |>
  mutate(asks_again_next_period = map_lgl(period, \(p) any(period == p + 1))) |>
  ungroup()

covariates |>
  select(id, mp_id = question_from_id, party = question_from_party_id,
         county = question_from_county_id, session_id, date, gender, age_at_question,
         in_government, cabinet, cabinet_type, pm_party,
         months_to_election, election_year, period, asks_again_next_period) |>
  write_csv("data/mp/question_covariates.csv")

stopifnot(all(cabinet_party_codes %in% unique(questions$question_from_party_id)))

cat("questions with covariates:", nrow(covariates), "\n")
cat("unmatched to an MP:", sum(is.na(covariates$gender)), "\n")
cat("unmatched to a cabinet:", sum(is.na(covariates$cabinet)), "\n")
cat("\nin government:\n"); print(count(covariates, in_government))
cat("\ncabinet type:\n"); print(count(covariates, cabinet_type))
cat("\ncontinued into the next period:\n"); print(count(covariates, asks_again_next_period))
