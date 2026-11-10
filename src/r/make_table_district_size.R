#### TABLES: DISTRICT SIZE AND THE ISSUE-COMPETITION SUB-TYPES ####
# Test 2, in the same format as make_table_government_status.R.
#
# Do MPs from small electoral districts use questions for personal representation,
# and MPs from large districts for partisan campaigning? The expectation follows the
# constituency-focus literature (Martin 2011; Kellermann 2016; Zittel et al. 2019;
# Borghetto et al. 2020): the fewer seats a district has, the closer an MP is to,
# and the more dependent on, the district. The expected signs were set before the
# test was run: personal representation falls with district size, partisan
# campaigning rises.
#
# District size is the number of Storting seats of the MP's district in that term
# (data/mp/district_seats.csv), entered as log2, so the coefficient is the change in
# the share per doubling of seats. MPs do not change district, so unlike the
# government-status test this compares different MPs: of the same party in the same
# term (party-by-term fixed effects), then also in the same month, then also asking
# the same ministry area. District size varies by district and term only, so
# standard errors are clustered on district (19 clusters).
#
# Main table: the two issue-competition sub-types (personal representation, partisan
#   campaigning), each under the three specifications.
# Appendix table: the remaining shares, party-by-term fixed effects only.
#
# Predictions are NorBERT4-xlarge, the same file as make_table_party_distribution.R.
#
# Output: tables/district_size_models.tex, tables/district_size_models_appendix.tex

suppressMessages({ library(tidyverse); library(fixest); library(texreg) })

source("src/r/label_version.R")
PREDICTIONS       <- version_path("proportions_norbert4xl_ldl_llm.csv")
OUT_PATH          <- "tables/district_size_models.tex"
APPENDIX_OUT_PATH <- "tables/district_size_models_appendix.tex"

MAIN_SHARE_LABELS     <- c(persrep  = "Personal-representation share",
                           partyrep = "Partisan-campaigning share")
APPENDIX_SHARE_LABELS <- c(oversight         = "Oversight",
                           issue_competition = "Issue comp.",
                           obstruct          = "Obstruction",
                           account           = "Accountability",
                           infogather        = "Information")
FIXED_EFFECTS <- c(party_term               = "party_term",
                   party_term_time          = "party_term + yearmonth",
                   party_term_time_ministry = "party_term + yearmonth + ministry_category")
FIXED_EFFECT_LABELS <- c(party_term               = "Party-term FE",
                         party_term_time          = "+ month FE",
                         party_term_time_ministry = "+ ministry FE")


### Helper functions (as in make_table_government_status.R)

extract_feols <- function(model,
                          group_labels = c(party_term        = "N party-terms",
                                           yearmonth         = "N months",
                                           ministry_category = "N ministry areas")) {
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

order_gof <- function(models, fe_order = c("N party-terms", "N months", "N ministry areas", "R$^2$")) {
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
  # Ministry area of the minister the MP addressed (not a redirected answerer)
  left_join(read_csv("data/wpqs.csv", show_col_types = FALSE, na = "",
                     col_select = c(id, minister_id = qustion_to_minister_id)),
            by = "id") |>
  left_join(read_csv("data/mp/ministry_categories.csv", show_col_types = FALSE),
            by = "minister_id") |>
  inner_join(read_csv("data/mp/district_seats.csv", show_col_types = FALSE) |> select(period, county, seats),
             by = c("period", "county")) |>
  filter(as.Date(date) > as.Date("1990-01-01")) |>     # 21 questions have no send date
  mutate(oversight         = account + infogather,
         issue_competition = persrep + partyrep,
         log2_seats        = log2(seats),
         party_term        = paste(party, period),
         yearmonth         = str_sub(as.character(date), 1, 7))

overall_mean <- questions |>
  summarise(across(c(names(MAIN_SHARE_LABELS), names(APPENDIX_SHARE_LABELS)), mean)) |>
  unlist()


### Models

district_table_model <- function(outcome, fixed_effects) {
  model <- feols(as.formula(sprintf("%s ~ log2_seats | %s", outcome, fixed_effects)),
                 data = questions, cluster = ~county, notes = FALSE)
  extract_feols(model) |>
    add_gof_rows(c("N MPs"        = n_distinct(questions$mp_id),
                   "N districts"  = n_distinct(questions$county),
                   "Mean share"   = overall_mean[[outcome]]),
                 decimal = c(FALSE, FALSE, TRUE))
}


### Tables


# _District seats (log2)_ is the base-2 logarithm of the number of Storting seats of
# the asking MP's electoral district in that term, so the estimate is the change in
# the share per doubling of district size. All models include party-by-term fixed
# effects, so the estimate compares MPs of the same party in the same term. Standard
# errors are clustered on district. The mean share is the average across all
# questions. Predicted shares are from the fine-tuned NorBERT4-xlarge model.

main_table_models <- map(names(MAIN_SHARE_LABELS), \(outcome) {
  map(FIXED_EFFECTS, \(fixed_effects) district_table_model(outcome, fixed_effects))
}) |> list_flatten()

texreg(
  main_table_models,
  fontsize = "footnotesize",
  digits = 3,
  dcolumn = TRUE,
  booktabs = TRUE,
  use.packages = FALSE,
  caption.above = TRUE,
  custom.coef.map = list("log2_seats" = "District seats (log2)"),
  caption = paste(
    "District size and the issue-competition sub-types of written questions."
  ),
  label = "tbl-district",
  custom.model.names = rep(unname(FIXED_EFFECT_LABELS), length(MAIN_SHARE_LABELS)),
  custom.header = setNames(map(seq_along(MAIN_SHARE_LABELS),
                               \(i) (i - 1) * length(FIXED_EFFECTS) + seq_along(FIXED_EFFECTS)),
                           unname(MAIN_SHARE_LABELS)),
  reorder.gof = order_gof(main_table_models),
  file = OUT_PATH
)

appendix_table_models <- map(names(APPENDIX_SHARE_LABELS), \(outcome) {
  district_table_model(outcome, FIXED_EFFECTS[["party_term"]])
})
texreg(
  appendix_table_models,
  fontsize = "footnotesize",
  digits = 3,
  dcolumn = TRUE,
  booktabs = TRUE,
  use.packages = FALSE,
  caption.above = TRUE,
  custom.coef.map = list("log2_seats" = "District seats (log2)"),
  caption = paste(
    "District size and the remaining function and sub-type shares of written questions."
  ),
  label = "tbl-district-appendix",
  custom.model.names = unname(APPENDIX_SHARE_LABELS),
  custom.header = list("Function share" = 1:3, "Sub-type share" = 4:5),
  reorder.gof = order_gof(appendix_table_models),
  file = APPENDIX_OUT_PATH
)
cat("tables written to", OUT_PATH, "and", APPENDIX_OUT_PATH, "\n")
