#### TABLES: LAME-DUCK EFFECTS ON QUESTION VOLUME AND THE FUNCTION MIX ####
# The lame-duck design from analyse_function_predictions.R, written out as LaTeX
# regression tables for the paper. Layout follows the texreg tables in the
# question_gender project (r/regressions/h1h2_regressions.R).
#
# Treatment follows Fiva & Nedregard (2024): `lame_duck` is 1 after the nomination
# meeting for an MP who lost a contested renomination. MP-term fixed effects absorb
# loser status and everything else constant within a term; month fixed effects absorb
# the common time path. Standard errors are clustered on MP.
#
# Main table:
#   column 1    -- replication of Fiva & Nedregard's activity result in our sample:
#                  questions per MP-month, zero months included (PPML), as in
#                  validation/compare_soft_argmax_count.R
#   columns 2-3 -- predicted oversight and issue-competition shares, one row per
#                  question (OLS)
# Appendix table: obstruction and the four sub-type shares, which are too underpowered
# for the main text.
#
# Below each share model the tables add the losers' pre-meeting mean and a
# randomisation-inference p-value stratified on post-meeting exposure
# (analyse_function_predictions.R explains the stratification). The count model gets
# no RI p-value: stratifying on post-meeting questions would condition on its outcome.
#
# Predictions are NorBERT4-xlarge, the same file as make_table_party_distribution.R.
#
# Output: tables/lameduck_models.tex, tables/lameduck_models_appendix.tex

suppressMessages({ library(tidyverse); library(fixest); library(texreg) })

PREDICTIONS    <- "data/proportions_norbert4xl_ldl_llm.csv"
OUT_PATH          <- "tables/lameduck_models.tex"
APPENDIX_OUT_PATH <- "tables/lameduck_models_appendix.tex"
ELECTION_YEARS <- c(1997, 2001, 2005, 2009, 2013, 2017, 2021, 2025)
# The election before 1997 is included so the 1997 term has a start date
ELECTION_DATES <- as.Date(c("1993-09-13", "1997-09-15", "2001-09-10", "2005-09-12", "2009-09-14",
                            "2013-09-09", "2017-09-11", "2021-09-13", "2025-09-08"))
RI_DRAWS       <- 2000
RI_SEED        <- 382132

MAIN_SHARE_LABELS     <- c(oversight         = "Oversight",
                           issue_competition = "Issue comp.")
APPENDIX_SHARE_LABELS <- c(obstruct   = "Obstruction",
                           account    = "Account.",
                           infogather = "Info.",
                           persrep    = "Personal",
                           partyrep   = "Party")
SHARE_OUTCOMES <- c(names(MAIN_SHARE_LABELS), names(APPENDIX_SHARE_LABELS))


### Helper functions (from question_gender/r/regressions/h1h2_regressions.R)

extract_feols <- function(model,
                          group_labels = c(rep_election = "N MP-terms",
                                           yearmonth    = "N months")) {
  texreg_model <- texreg::extract(
    model,
    include.nobs       = TRUE,
    include.groups     = TRUE,
    include.rsquared   = TRUE,
    include.adjrs      = FALSE,
    include.proj.stats = FALSE,
    include.deviance   = FALSE,
    include.loglik     = FALSE,
    include.pseudors   = FALSE
  )
  gof_names <- texreg_model@gof.names
  for (v in names(group_labels))
    gof_names[gof_names == paste0("Num. groups: ", v)] <- group_labels[[v]]
  texreg_model@gof.names <- gof_names
  texreg_model
}

# Appends rows to the bottom of one model's goodness-of-fit block.
add_gof_rows <- function(texreg_model, values, decimal) {
  texreg_model@gof.names   <- c(texreg_model@gof.names, names(values))
  texreg_model@gof         <- c(texreg_model@gof, unname(values))
  texreg_model@gof.decimal <- c(texreg_model@gof.decimal, decimal)
  texreg_model
}

order_gof <- function(models, fe_order = c("N MP-terms", "N months")) {
  gof_all <- Reduce(union, lapply(models, function(tr) tr@gof.names))
  ordered <- c(intersect("Num. obs.", gof_all),
               intersect(fe_order, gof_all),
               setdiff(gof_all, c("Num. obs.", fe_order)))
  match(ordered, gof_all)
}


### Data

# na = "": Nikolai Astrup's mp_id is the literal string "NA"
questions <- read_csv(PREDICTIONS, show_col_types = FALSE) |>
  inner_join(read_csv("data/mp/question_covariates.csv", show_col_types = FALSE, na = ""),
             by = "id") |>
  mutate(oversight         = account + infogather,
         issue_competition = persrep + partyrep)

bridge <- read_csv("data/lameduck/mp_name_bridge.csv", show_col_types = FALSE, na = "") |>
  filter(!is.na(mp_id)) |>
  transmute(mp_id, election, meeting_date = as.Date(Meeting_ed),
            loser  = as.integer(win_lose == "loser"),
            period = match(election, ELECTION_YEARS) - 1)

lameduck_data <- questions |>
  inner_join(bridge, by = c("mp_id", "period"), relationship = "many-to-one") |>
  mutate(after_meeting = as.integer(as.Date(date) >= meeting_date),
         lame_duck     = after_meeting * loser,
         rep_election  = paste(mp_id, election, sep = "_"),
         yearmonth     = str_sub(as.character(date), 1, 7))

# MP-month panel over each term, zero months included. There is no record here of
# when an MP was sitting, so months without questions inside the term count as zero.
# The meeting month is partly treated, so it is dropped rather than assigned.
first_corpus_month <- floor_date(min(as.Date(questions$date)), "month")
question_counts <- lameduck_data |>
  count(rep_election, yearmonth = floor_date(as.Date(date), "month"), name = "questions")

lameduck_panel <- lameduck_data |>
  distinct(rep_election, mp_id, period, meeting_date, loser) |>
  mutate(term_start = pmax(floor_date(ELECTION_DATES[period + 1], "month"), first_corpus_month),
         term_end   = floor_date(ELECTION_DATES[period + 2], "month"),
         yearmonth  = map2(term_start, term_end, \(a, b) seq(a, b, by = "month"))) |>
  unnest(yearmonth) |>
  filter(yearmonth != floor_date(meeting_date, "month")) |>
  mutate(after_meeting = as.integer(yearmonth > meeting_date),
         lame_duck     = after_meeting * loser) |>
  left_join(question_counts, by = c("rep_election", "yearmonth")) |>
  mutate(questions = coalesce(questions, 0L))


### Models

share_models <- map(set_names(SHARE_OUTCOMES), \(outcome) {
  feols(as.formula(sprintf("%s ~ lame_duck | yearmonth + rep_election", outcome)),
        data = lameduck_data, cluster = ~mp_id, notes = FALSE)
})
observed <- map_dbl(share_models, \(m) coef(m)[["lame_duck"]])

count_model <- fepois(questions ~ lame_duck | yearmonth + rep_election,
                      data = lameduck_panel, cluster = ~mp_id, notes = FALSE)

share_baseline <- lameduck_data |>
  filter(loser == 1, after_meeting == 0) |>
  summarise(across(all_of(SHARE_OUTCOMES), mean)) |>
  unlist()
count_baseline <- mean(lameduck_panel$questions[lameduck_panel$loser == 1 &
                                                lameduck_panel$after_meeting == 0])


### Randomisation inference (share models)

# Placebo losers are drawn within strata of post-meeting exposure: real losers ask
# few questions once they are lame ducks, so a free permutation would hand the
# placebo group far more treated questions and understate the null's spread.
term_strata <- lameduck_data |>
  group_by(rep_election, loser) |>
  summarise(post_meeting_questions = sum(after_meeting), .groups = "drop") |>
  mutate(stratum = cut(post_meeting_questions, breaks = c(-1, 0, 1, 2, 5, 15, Inf)))

set.seed(RI_SEED)
permuted <- map(seq_len(RI_DRAWS), \(i) {
  reassigned <- term_strata |> group_by(stratum) |> mutate(loser = sample(loser)) |>
    ungroup() |> select(rep_election, permuted_loser = loser)
  placebo_data <- lameduck_data |> left_join(reassigned, by = "rep_election") |>
    mutate(lame_duck = after_meeting * permuted_loser)
  placebo_models <- feols(.[SHARE_OUTCOMES] ~ lame_duck | yearmonth + rep_election,
                          data = placebo_data, notes = FALSE)
  as.data.frame(coef(placebo_models))$lame_duck
}) |> do.call(what = rbind)

ri_p_value <- colMeans(abs(permuted) >= matrix(abs(observed), RI_DRAWS, length(SHARE_OUTCOMES),
                                               byrow = TRUE)) |>
  set_names(SHARE_OUTCOMES)


### Tables

lameduck_terms <- \(data) n_distinct(data$rep_election[data$lame_duck == 1])

share_table_model <- function(outcome) {
  extract_feols(share_models[[outcome]]) |>
    add_gof_rows(c("Lame-duck MP-terms"        = lameduck_terms(lameduck_data),
                   "Lame-duck observations"    = sum(lameduck_data$lame_duck),
                   "Pre-meeting mean (losers)" = share_baseline[[outcome]],
                   "RI $p$-value"              = ri_p_value[[outcome]]),
                 decimal = c(FALSE, FALSE, TRUE, TRUE))
}
count_table_model <- extract_feols(count_model) |>
  add_gof_rows(c("Lame-duck MP-terms"        = lameduck_terms(lameduck_panel),
                 "Lame-duck observations"    = sum(lameduck_panel$lame_duck),
                 "Pre-meeting mean (losers)" = count_baseline),
               decimal = c(FALSE, FALSE, TRUE))

# _Lame duck_ is one after the nomination meeting for an incumbent who lost
# a contested renomination, following the design of Fiva and Nedregård (2024).
# All models include fixed effects on MP-term and calendar month, with standard
# errors clustered on MP. The pre-meeting mean is the losers' average before their
# nomination meeting. RI $p$-values come from", format(RI_DRAWS, big.mark = ","
# placebo assignments of loser status, stratified on the number of post-meeting
# questions. Predicted shares are from the fine-tuned NorBERT4-xlarge model


main_table_models <- c(list(count_table_model),
                       map(names(MAIN_SHARE_LABELS), share_table_model))
texreg(
  main_table_models,
  fontsize = "footnotesize",
  digits = 3,
  dcolumn = TRUE,
  booktabs = TRUE,
  use.packages = FALSE,
  caption.above = TRUE,
  custom.coef.map = list("lame_duck" = "Lame duck"),
  caption = paste(
    "Lame-duck effects on the volume and function mix of written questions.",
    "Column 1 replicates Fiva and Nedregård's (2024) activity result in our sample.",
    "Columns 2--3 are linear models of",
    "a question's predicted share of each function, with questions as observations."
  ),
  label = "tbl-lameduck",
  custom.model.names = c("Questions", unname(MAIN_SHARE_LABELS)),
  custom.header = list("Replication (F\\&N)" = 1, "Function share" = 2:3),
  # The count model has no R^2, so name it here or it sinks below the custom rows
  reorder.gof = order_gof(main_table_models, fe_order = c("N MP-terms", "N months", "R$^2$")),
  file = OUT_PATH
)

appendix_table_models <- map(names(APPENDIX_SHARE_LABELS), share_table_model)
texreg(
  appendix_table_models,
  fontsize = "footnotesize",
  digits = 3,
  dcolumn = TRUE,
  booktabs = TRUE,
  use.packages = FALSE,
  caption.above = TRUE,
  custom.coef.map = list("lame_duck" = "Lame duck"),
  caption = paste(
    "Lame-duck effects on the obstruction share and the four sub-type shares of
    written questions." 
  ),
  label = "tbl-lameduck-subtypes",
  custom.model.names = unname(APPENDIX_SHARE_LABELS),
  custom.header = list("Function share" = 1, "Sub-type share" = 2:5),
  reorder.gof = order_gof(appendix_table_models),
  file = APPENDIX_OUT_PATH
)
cat("tables written to", OUT_PATH, "and", APPENDIX_OUT_PATH, "\n")
