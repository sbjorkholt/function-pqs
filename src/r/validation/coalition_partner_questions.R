#### IS THE GOVERNMENT-STATUS SHIFT COALITION MONITORING? ####
# Two designs:
#   A. Split government status by cabinet type. Coalition monitoring predicts the shift
#      where there is a partner to monitor, not under single-party cabinets. In practice
#      this cannot be tested: every single-party cabinet in the corpus is a short Labour
#      minority, and their MPs asked only a few dozen questions. It is kept to show that.
#   B. Within coalition cabinets, compare the same MP's questions to a partner party's
#      minister against questions to their own party's minister (MP x cabinet fixed
#      effects), with and without ministry fixed effects for portfolio.
#
# B is a within-MP comparison, not a causal estimate: MPs choose which minister to ask
# about what, and ministry fixed effects absorb portfolio but not topic within it.
#
# The addressed minister's party comes from data/mp/representatives_by_period.csv (built
# by src/r/build_representative_parties.R): that period's list first, then any period,
# then the party they asked questions for in the corpus.
#
# Usage: Rscript src/r/validation/coalition_partner_questions.R [predictions.csv]

suppressMessages({ library(tidyverse); library(fixest) })

ELECTIONS <- as.Date(c("1997-09-15", "2001-09-10", "2005-09-12", "2009-09-14",
                       "2013-09-09", "2017-09-11", "2021-09-13", "2025-09-08"))
PERIOD_IDS <- c("1993-97", "1997-2001", "2001-2005", "2005-2009", "2009-2013",
                "2013-2017", "2017-2021", "2021-2025", "2025-2029")
CABINET_TO_CORPUS_PARTY <- c(Ap = "A")
OUTCOMES <- c("account", "infogather", "persrep", "partyrep", "oversight", "issue_competition",
              "account_share_of_oversight", "party_share_of_issuecomp")

args <- commandArgs(trailingOnly = TRUE)
source("src/r/label_version.R")
predictions_path <- if (length(args)) args[1] else version_path("proportions_norbert4xl_ldl_llm.csv")
cat("predictions:", predictions_path, "\n")

cabinets <- read_csv("data/mp/cabinets.csv", show_col_types = FALSE) |>
  filter(StartYear >= 1990) |>
  transmute(cabinet_id = paste(cabinet_short, From), from = as.Date(From),
            to = coalesce(as.Date(To), Sys.Date()),
            cabinet_parties = map(str_split(CabinetPartiesNor, "\\+"),
                                  \(p) unname(coalesce(CABINET_TO_CORPUS_PARTY[p], p)))) |>
  mutate(coalition = lengths(cabinet_parties) > 1)

# na = "": Nikolai Astrup's mp_id is the literal string "NA", in every file below
addressed_minister <- read_csv("data/wpqs.csv", show_col_types = FALSE, na = "",
                               col_select = c(id, qustion_to_id, qustion_to_minister_id))

questions <- read_csv(predictions_path, show_col_types = FALSE) |>
  inner_join(read_csv("data/mp/question_covariates.csv", show_col_types = FALSE, na = ""), by = "id") |>
  left_join(addressed_minister, by = "id") |>
  filter(!is.na(in_government)) |>
  mutate(date = as.Date(date),
         oversight = account + infogather, issue_competition = persrep + partyrep,
         account_share_of_oversight = account / oversight,
         party_share_of_issuecomp   = partyrep / issue_competition,
         yearmonth = floor_date(date, "month"),
         period_id = PERIOD_IDS[findInterval(date, ELECTIONS) + 1]) |>
  left_join(select(cabinets, cabinet_id, cabinet_parties, coalition, from, to),
            by = join_by(between(date, from, to))) |>
  mutate(coalition_government    = as.integer(in_government & coalition),
         single_party_government = as.integer(in_government & !coalition),
         government_status = case_when(coalition_government == 1    ~ "coalition government",
                                       single_party_government == 1 ~ "single-party government",
                                       TRUE                         ~ "opposition"))


## A. CABINET TYPE ------------------------------------------------------------
cat("\nquestions by status:\n")
print(questions |> group_by(government_status) |> summarise(questions = n(), mps = n_distinct(mp_id)))

for (fixed_effects in c("mp_id", "mp_id + yearmonth")) {
  cat("\n=== A. government status by cabinet type, FE:", fixed_effects, "(reference: opposition) ===\n")
  map_dfr(OUTCOMES, \(y) {
    m <- feols(as.formula(sprintf("%s ~ coalition_government + single_party_government | %s", y, fixed_effects)),
               data = questions, cluster = ~mp_id, notes = FALSE)
    b <- coef(m)
    v <- vcov(m)
    difference_se <- sqrt(v[1, 1] + v[2, 2] - 2 * v[1, 2])
    tibble(outcome = y,
           coalition = b[["coalition_government"]], coalition_se = sqrt(v[1, 1]),
           single_party = b[["single_party_government"]], single_party_se = sqrt(v[2, 2]),
           difference_p = 2 * pnorm(-abs((b[[1]] - b[[2]]) / difference_se)))
  }) |> mutate(across(where(is.double), \(x) signif(x, 3))) |> print(width = Inf)
}


## B. PARTNER VS OWN MINISTER -------------------------------------------------
representatives <- read_csv("data/mp/representatives_by_period.csv", show_col_types = FALSE, na = "")
party_in_period  <- representatives |> distinct(mp_id, period_id, .keep_all = TRUE) |>
  select(qustion_to_id = mp_id, period_id, party_in_period = party_id)
party_any_period <- representatives |> count(mp_id, party_id) |>
  slice_max(n, n = 1, by = mp_id, with_ties = FALSE) |>
  select(qustion_to_id = mp_id, party_any_period = party_id)
party_as_asker   <- questions |> count(mp_id, party) |>
  slice_max(n, n = 1, by = mp_id, with_ties = FALSE) |>
  select(qustion_to_id = mp_id, party_as_asker = party)

coalition_questions <- questions |>
  filter(coalition_government == 1) |>
  left_join(party_in_period, by = c("qustion_to_id", "period_id")) |>
  left_join(party_any_period, by = "qustion_to_id") |>
  left_join(party_as_asker, by = "qustion_to_id") |>
  mutate(minister_party = coalesce(party_in_period, party_any_period, party_as_asker),
         minister_in_cabinet = map2_lgl(minister_party, cabinet_parties, \(p, c) !is.na(p) && p %in% c),
         partner_minister = as.integer(minister_party != party))

cat("\n=== B. partner vs own minister, coalition-government MPs only ===\n")
cat("coalition-government questions:", nrow(coalition_questions),
    "| minister party known:", round(mean(!is.na(coalition_questions$minister_party)), 3),
    "| known and in cabinet:", round(mean(coalition_questions$minister_in_cabinet), 3), "\n")
partner_data <- filter(coalition_questions, minister_in_cabinet)
cat("questions to partner ministers:", sum(partner_data$partner_minister),
    "| to own-party ministers:", sum(1 - partner_data$partner_minister),
    "| MPs:", n_distinct(partner_data$mp_id), "\n\nmean shares by target:\n")
print(partner_data |>
        group_by(target = if_else(partner_minister == 1, "partner minister", "own minister")) |>
        summarise(n = n(), across(c(account, infogather, persrep, partyrep, obstruct), \(x) round(mean(x), 3))))

for (fixed_effects in c("mp_id^cabinet_id", "mp_id^cabinet_id + qustion_to_minister_id")) {
  cat("\nFE:", fixed_effects, "\n")
  map_dfr(OUTCOMES, \(y) {
    m <- feols(as.formula(sprintf("%s ~ partner_minister | %s", y, fixed_effects)),
               data = partner_data, cluster = ~mp_id, notes = FALSE)
    row <- summary(m)$coeftable[1, ]
    tibble(outcome = y, estimate = row[1], std_error = row[2], p_value = row[4],
           own_minister_mean = mean(partner_data[[y]][partner_data$partner_minister == 0], na.rm = TRUE))
  }) |>
    mutate(across(c(estimate, std_error, own_minister_mean), \(x) signif(x, 3)), p_value = signif(p_value, 2)) |>
    print(width = Inf)
}
