#### TABLE: QUESTIONS TO PARTNER AND OWN MINISTERS IN COALITION GOVERNMENTS ####
# Follow-up to the government-status test, in the same format as
# make_table_government_status.R. Within coalition cabinets, are the questions a
# government MP puts to a partner party's minister different from those the same MP
# puts to a minister of their own party?
#
# Coalition-partner monitoring is usually read as information gathering. If the
# measure separates the oversight sub-types, questions to partner ministers should
# sit between questions to own ministers and questions from the opposition: more
# accountability than the first, less than the second.
#
# The comparison is within MP and cabinet (MP-by-cabinet fixed effects), then also
# within the minister addressed. It is a description, not a causal estimate: MPs
# choose which minister to ask about what. Government MPs ask few questions, so the
# sample is small; the table reports how many MP-cabinets ask both kinds of minister.
#
# The addressed minister's party comes from data/mp/representatives_by_period.csv
# (src/r/build_representative_parties.R): that period's list first, then any period,
# then the party the minister asked questions for in the corpus.
#
# Predictions are NorBERT4-xlarge, the same file as make_table_government_status.R.
#
# Output: tables/coalition_partner_models.tex. The mean shares by who is asked
#         (own minister, partner minister, opposition) are printed for the text.

suppressMessages({ library(tidyverse); library(fixest); library(texreg) })

source("src/r/label_version.R")
PREDICTIONS <- version_path("proportions_norbert4xl_ldl_llm.csv")
OUT_PATH    <- "tables/coalition_partner_models.tex"

ELECTIONS  <- as.Date(c("1997-09-15", "2001-09-10", "2005-09-12", "2009-09-14",
                        "2013-09-09", "2017-09-11", "2021-09-13", "2025-09-08"))
PERIOD_IDS <- c("1993-97", "1997-2001", "2001-2005", "2005-2009", "2009-2013",
                "2013-2017", "2017-2021", "2021-2025", "2025-2029")
CABINET_TO_CORPUS_PARTY <- c(Ap = "A")

SHARE_LABELS <- c(account    = "Accountability share",
                  infogather = "Information-gathering share")
FIXED_EFFECTS <- c(mp_cabinet          = "mp_cabinet",
                   mp_cabinet_minister = "mp_cabinet + qustion_to_minister_id")
FIXED_EFFECT_LABELS <- c(mp_cabinet          = "MP-cabinet FE",
                         mp_cabinet_minister = "+ minister FE")


### Helper functions (as in make_table_government_status.R)

extract_feols <- function(model,
                          group_labels = c(mp_cabinet             = "N MP-cabinets",
                                           qustion_to_minister_id = "N ministers")) {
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

order_gof <- function(models, fe_order = c("N MP-cabinets", "N ministers", "R$^2$")) {
  gof_all <- Reduce(union, lapply(models, function(tr) tr@gof.names))
  ordered <- c(intersect("Num. obs.", gof_all),
               intersect(fe_order, gof_all),
               setdiff(gof_all, c("Num. obs.", fe_order)))
  match(ordered, gof_all)
}


### Data

cabinets <- read_csv("data/mp/cabinets.csv", show_col_types = FALSE) |>
  filter(StartYear >= 1990) |>
  transmute(cabinet_id = paste(cabinet_short, From), from = as.Date(From),
            to = coalesce(as.Date(To), Sys.Date()),
            cabinet_parties = map(str_split(CabinetPartiesNor, "\\+"),
                                  \(p) unname(coalesce(CABINET_TO_CORPUS_PARTY[p], p)))) |>
  mutate(coalition = lengths(cabinet_parties) > 1)

# na = "": Nikolai Astrup's mp_id is the literal string "NA", in every file below
questions <- read_csv(PREDICTIONS, show_col_types = FALSE) |>
  inner_join(read_csv("data/mp/question_covariates.csv", show_col_types = FALSE, na = ""),
             by = "id") |>
  left_join(read_csv("data/wpqs.csv", show_col_types = FALSE, na = "",
                     col_select = c(id, qustion_to_id, qustion_to_minister_id)),
            by = "id") |>
  filter(!is.na(in_government)) |>
  mutate(date      = as.Date(date),
         period_id = PERIOD_IDS[findInterval(date, ELECTIONS) + 1]) |>
  left_join(cabinets, by = join_by(between(date, from, to)))

# Party of the minister addressed
representatives  <- read_csv("data/mp/representatives_by_period.csv", show_col_types = FALSE, na = "")
party_in_period  <- representatives |> distinct(mp_id, period_id, .keep_all = TRUE) |>
  select(qustion_to_id = mp_id, period_id, party_in_period = party_id)
party_any_period <- representatives |> count(mp_id, party_id) |>
  slice_max(n, n = 1, by = mp_id, with_ties = FALSE) |>
  select(qustion_to_id = mp_id, party_any_period = party_id)
party_as_asker   <- questions |> count(mp_id, party) |>
  slice_max(n, n = 1, by = mp_id, with_ties = FALSE) |>
  select(qustion_to_id = mp_id, party_as_asker = party)

# Questions from MPs of a coalition government to a minister of that government
coalition_questions <- questions |>
  filter(in_government, coalition) |>
  left_join(party_in_period, by = c("qustion_to_id", "period_id")) |>
  left_join(party_any_period, by = "qustion_to_id") |>
  left_join(party_as_asker, by = "qustion_to_id") |>
  mutate(minister_party      = coalesce(party_in_period, party_any_period, party_as_asker),
         minister_in_cabinet = map2_lgl(minister_party, cabinet_parties, \(p, c) !is.na(p) && p %in% c)) |>
  filter(minister_in_cabinet) |>
  mutate(partner_minister = as.integer(minister_party != party),
         mp_cabinet       = paste(mp_id, cabinet_id))

# Only MP-cabinets that ask both kinds of minister identify the contrast
mp_cabinets_asking_both <- coalition_questions |>
  group_by(mp_cabinet) |>
  summarise(both = n_distinct(partner_minister) == 2) |>
  pull(both) |>
  sum()

own_minister_mean <- coalition_questions |>
  filter(partner_minister == 0) |>
  summarise(across(all_of(names(SHARE_LABELS)), mean)) |>
  unlist()

# Printed for the text, kept out of the table
cat("mean shares by who is asked:\n")
bind_rows(
  coalition_questions |> mutate(asked = if_else(partner_minister == 1, "2. government MP to partner minister",
                                                "1. government MP to own minister")),
  questions |> filter(!in_government) |> mutate(asked = "3. opposition MP")
) |>
  group_by(asked) |>
  summarise(questions = n(), mps = n_distinct(mp_id),
            across(c(account, infogather, persrep, partyrep, obstruct), \(x) round(mean(x), 3))) |>
  print(width = Inf)
cat("MP-cabinets:", n_distinct(coalition_questions$mp_cabinet),
    "| asking both own and partner ministers:", mp_cabinets_asking_both, "\n")


### Models

partner_table_model <- function(outcome, fixed_effects) {
  model <- feols(as.formula(sprintf("%s ~ partner_minister | %s", outcome, fixed_effects)),
                 data = coalition_questions, cluster = ~mp_id, notes = FALSE)
  extract_feols(model) |>
    add_gof_rows(c("MP-cabinets asking both"        = mp_cabinets_asking_both,
                   "Questions to partner ministers" = sum(coalition_questions$partner_minister),
                   "Own-minister mean"              = own_minister_mean[[outcome]]),
                 decimal = c(FALSE, FALSE, TRUE))
}


### Table

# _Partner party's minister_ is one when the minister addressed belongs to another
# party in the cabinet than the asking MP. The sample is questions from MPs of
# coalition governments to ministers of their own government. All models include
# MP-by-cabinet fixed effects, so the estimate compares the same legislator under the
# same cabinet. Standard errors are clustered on MP. The own-minister mean is the
# average share across questions to ministers of the MP's own party. Predicted shares
# are from the fine-tuned NorBERT4-xlarge model.

table_models <- map(names(SHARE_LABELS), \(outcome) {
  map(FIXED_EFFECTS, \(fixed_effects) partner_table_model(outcome, fixed_effects))
}) |> list_flatten()

texreg(
  table_models,
  fontsize = "footnotesize",
  digits = 3,
  dcolumn = TRUE,
  booktabs = TRUE,
  use.packages = FALSE,
  caption.above = TRUE,
  custom.coef.map = list("partner_minister" = "Partner party's minister"),
  caption = paste(
    "Questions from coalition-government MPs to partner and own ministers."
  ),
  label = "tbl-coalition-partner",
  custom.model.names = rep(unname(FIXED_EFFECT_LABELS), length(SHARE_LABELS)),
  custom.header = setNames(map(seq_along(SHARE_LABELS),
                               \(i) (i - 1) * length(FIXED_EFFECTS) + seq_along(FIXED_EFFECTS)),
                           unname(SHARE_LABELS)),
  reorder.gof = order_gof(table_models),
  file = OUT_PATH
)
cat("table written to", OUT_PATH, "\n")
