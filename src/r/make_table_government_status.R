#### TABLES: GOVERNMENT STATUS AND THE FUNCTION MIX ####
# Test 1 from analyse_function_predictions.R, written out as LaTeX regression tables
# for the paper, in the same format as make_table_lameduck.R.
#
# Within MP, do governing-party MPs shift from holding the executive to account
# towards gathering information from it? `in_government` is TRUE when the asking MP's
# party was in cabinet on the day the question was sent. MP fixed effects mean the
# contrast is the same legislator in and out of government. Standard errors are
# clustered on MP.
#
# Main table: the two oversight sub-types (accountability, information gathering),
#   each with MP fixed effects (the specification in analyse_function_predictions.R),
#   with calendar-month fixed effects added, since government status changes with
#   time, and with ministry-area fixed effects added on top. Governing-party MPs may
#   ask only about some portfolios (the participation threshold in Bjørkholt & Søyland
#   2025), so the last column holds the addressed ministry constant. Ministry areas
#   come from data/mp/ministry_categories.csv (build_ministry_categories.R).
# Appendix table: the remaining shares (oversight, issue competition, obstruction,
#   personal and party representation), MP fixed effects only.
#
# Predictions are NorBERT4-xlarge, the same file as make_table_party_distribution.R.
#
# Output: tables/government_status_models.tex, tables/government_status_models_appendix.tex

suppressMessages({ library(tidyverse); library(fixest); library(texreg) })

PREDICTIONS       <- "data/proportions_norbert4xl_ldl_llm.csv"
OUT_PATH          <- "tables/government_status_models.tex"
APPENDIX_OUT_PATH <- "tables/government_status_models_appendix.tex"

MAIN_SHARE_LABELS     <- c(account    = "Accountability share",
                           infogather = "Information-gathering share")
APPENDIX_SHARE_LABELS <- c(oversight         = "Oversight",
                           issue_competition = "Issue comp.",
                           obstruct          = "Obstruction",
                           persrep           = "Personal",
                           partyrep          = "Party")
FIXED_EFFECTS <- c(mp               = "mp_id",
                   mp_time          = "mp_id + yearmonth",
                   mp_time_ministry = "mp_id + yearmonth + ministry_category")
FIXED_EFFECT_LABELS <- c(mp               = "MP FE",
                         mp_time          = "+ month FE",
                         mp_time_ministry = "+ ministry FE")


### Helper functions (from question_gender/r/regressions/h1h2_regressions.R)

extract_feols <- function(model,
                          group_labels = c(mp_id             = "N MPs",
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

order_gof <- function(models, fe_order = c("N MPs", "N months", "N ministry areas", "R$^2$")) {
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
  filter(!is.na(in_government)) |>
  mutate(oversight         = account + infogather,
         issue_competition = persrep + partyrep,
         yearmonth         = str_sub(as.character(date), 1, 7))

# Only MPs observed on both sides identify the within-MP contrast
mps_switching_status <- questions |>
  group_by(mp_id) |>
  summarise(both_sides = n_distinct(in_government) == 2) |>
  pull(both_sides) |>
  sum()

opposition_mean <- questions |>
  filter(!in_government) |>
  summarise(across(c(names(MAIN_SHARE_LABELS), names(APPENDIX_SHARE_LABELS)), mean)) |>
  unlist()


### Models

government_table_model <- function(outcome, fixed_effects) {
  model <- feols(as.formula(sprintf("%s ~ in_government | %s", outcome, fixed_effects)),
                 data = questions, cluster = ~mp_id, notes = FALSE)
  extract_feols(model) |>
    add_gof_rows(c("MPs switching status"      = mps_switching_status,
                   "Questions from government" = sum(questions$in_government),
                   "Opposition mean"           = opposition_mean[[outcome]]),
                 decimal = c(FALSE, FALSE, TRUE))
}


### Tables


# _In government_ is one when the asking MP's party was in cabinet on the day
# the question was sent. All models include MP fixed effects, so the estimate compares
# the same legislator in and out of government. Standard errors are clustered on MP.
# The opposition mean is the average share across questions asked while the MP's
# party was in opposition. Predicted shares are from the fine-tuned NorBERT4-xlarge model.

main_table_models <- map(names(MAIN_SHARE_LABELS), \(outcome) {
  map(FIXED_EFFECTS, \(fixed_effects) government_table_model(outcome, fixed_effects))
}) |> list_flatten()

texreg(
  main_table_models,
  fontsize = "footnotesize",
  digits = 3,
  dcolumn = TRUE,
  booktabs = TRUE,
  use.packages = FALSE,
  caption.above = TRUE,
  custom.coef.map = list("in_governmentTRUE" = "In government"),
  caption = paste(
    "Government status and the oversight sub-types of written questions."
  ),
  label = "tbl-government",
  custom.model.names = rep(unname(FIXED_EFFECT_LABELS), length(MAIN_SHARE_LABELS)),
  custom.header = setNames(map(seq_along(MAIN_SHARE_LABELS),
                               \(i) (i - 1) * length(FIXED_EFFECTS) + seq_along(FIXED_EFFECTS)),
                           unname(MAIN_SHARE_LABELS)),
  reorder.gof = order_gof(main_table_models),
  file = OUT_PATH
)

appendix_table_models <- map(names(APPENDIX_SHARE_LABELS), \(outcome) {
  government_table_model(outcome, FIXED_EFFECTS[["mp"]])
})
texreg(
  appendix_table_models,
  fontsize = "footnotesize",
  digits = 3,
  dcolumn = TRUE,
  booktabs = TRUE,
  use.packages = FALSE,
  caption.above = TRUE,
  custom.coef.map = list("in_governmentTRUE" = "In government"),
  caption = paste(
    "Government status and the remaining function and sub-type shares of written"
  ),
  label = "tbl-government-appendix",
  custom.model.names = unname(APPENDIX_SHARE_LABELS),
  custom.header = list("Function share" = 1:3, "Sub-type share" = 4:5),
  reorder.gof = order_gof(appendix_table_models),
  file = APPENDIX_OUT_PATH
)
cat("tables written to", OUT_PATH, "and", APPENDIX_OUT_PATH, "\n")
