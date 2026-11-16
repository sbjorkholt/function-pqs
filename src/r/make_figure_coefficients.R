#### FIGURES: COEFFICIENT PLOTS FOR THE THREE TESTS ####
# One figure per test, showing the estimate for every function share under every
# fixed-effects setup of that test's table:
#   government status   -- make_table_government_status.R (MP FE, + month, + ministry)
#   district size       -- make_table_district_size.R (party-term FE, + month, + ministry)
#   coalition partner   -- make_table_coalition_partner.R (MP-cabinet FE, + minister)
#
# The tables report all setups only for the two shares each test is about, and the
# first setup alone for the rest. Here every share gets every setup. The reasons for
# the extra fixed effects (time trends, and the ministry an MP chooses to address)
# apply to every share, and the five shares sum to one. Reading down a figure
# therefore shows where a shift goes, including how much of it crosses into the
# other family.
#
# Samples, variables and clustering follow the three table scripts exactly, so the
# estimates for the tabled shares match the tables. The 95% intervals come from
# confint() on the clustered models, so they use fixest's t-based critical values
# (district size has 19 clusters). The x-axis has the same range in all three
# figures, so effect sizes can be compared between them. District size is per
# doubling of seats, while the other two predictors are binary.
#
# Usage: Rscript src/r/make_figure_coefficients.R [predictions.csv]
#        (default: version_path("proportions_norbert4xl_ldl_llm.csv"))
#
# Output: figures/coefficients_government_status.pdf
#         figures/coefficients_district_size.pdf
#         figures/coefficients_coalition_partner.pdf
#         figures/coefficient_estimates.csv -- one row per test x setup x outcome:
#           test, predictor, fe_setup, fe_label, fixed_effects, outcome, outcome_label,
#           family, estimate, std_error, conf_low, conf_high, p_value, n_obs,
#           cluster_var, n_clusters. Includes the two family shares (oversight,
#           issue_competition), which are not plotted.

suppressMessages({ library(tidyverse); library(fixest) })

source("src/r/label_version.R")
args        <- commandArgs(trailingOnly = TRUE)
PREDICTIONS <- if (length(args)) args[1] else version_path("proportions_norbert4xl_ldl_llm.csv")
OUT_DIR     <- "figures"
ESTIMATES_PATH <- file.path(OUT_DIR, "coefficient_estimates.csv")

FUNCTION_LABELS <- c(account    = "Accountability",
                     infogather = "Information gathering",
                     persrep    = "Personal representation",
                     partyrep   = "Partisan campaigning",
                     obstruct   = "Obstruction")
FAMILY <- c(account = "Oversight", infogather = "Oversight",
            persrep = "Issue competition", partyrep = "Issue competition",
            obstruct = "Obstruction")
FAMILY_OUTCOMES <- c(oversight = "Oversight", issue_competition = "Issue competition")
OUTCOMES <- c(names(FUNCTION_LABELS), names(FAMILY_OUTCOMES))

# As in make_table_coalition_partner.R
ELECTIONS  <- as.Date(c("1997-09-15", "2001-09-10", "2005-09-12", "2009-09-14",
                        "2013-09-09", "2017-09-11", "2021-09-13", "2025-09-08"))
PERIOD_IDS <- c("1993-97", "1997-2001", "2001-2005", "2005-2009", "2009-2013",
                "2013-2017", "2017-2021", "2021-2025", "2025-2029")
CABINET_TO_CORPUS_PARTY <- c(Ap = "A")

# Per test: predictor, its axis label, the fixed-effects setups in table order, and
# the clustering variable, all as in the table scripts.
TESTS <- list(
  government_status = list(
    predictor = "in_government", term = "in_governmentTRUE",
    axis_label = "Change in predicted share, in government (95% CI)",
    fixed_effects = c(mp               = "mp_id",
                      mp_time          = "mp_id + yearmonth",
                      mp_time_ministry = "mp_id + yearmonth + ministry_category"),
    fe_labels = c(mp = "MP FE", mp_time = "+ month FE", mp_time_ministry = "+ ministry FE"),
    cluster = "mp_id"),
  district_size = list(
    predictor = "log2_seats", term = "log2_seats",
    axis_label = "Change in predicted share per doubling of district seats (95% CI)",
    fixed_effects = c(party_term               = "party_term",
                      party_term_time          = "party_term + yearmonth",
                      party_term_time_ministry = "party_term + yearmonth + ministry_category"),
    fe_labels = c(party_term = "Party-term FE", party_term_time = "+ month FE",
                  party_term_time_ministry = "+ ministry FE"),
    cluster = "county"),
  coalition_partner = list(
    predictor = "partner_minister", term = "partner_minister",
    axis_label = "Change in predicted share, partner party's minister (95% CI)",
    fixed_effects = c(mp_cabinet          = "mp_cabinet",
                      mp_cabinet_minister = "mp_cabinet + qustion_to_minister_id"),
    fe_labels = c(mp_cabinet = "MP-cabinet FE", mp_cabinet_minister = "+ minister FE"),
    cluster = "mp_id")
)


### Data

# na = "": Nikolai Astrup's mp_id is the literal string "NA", in every file below
questions <- read_csv(PREDICTIONS, show_col_types = FALSE) |>
  inner_join(read_csv("data/mp/question_covariates.csv", show_col_types = FALSE, na = ""),
             by = "id") |>
  # Minister the MP addressed (not a redirected answerer), and its ministry area
  left_join(read_csv("data/wpqs.csv", show_col_types = FALSE, na = "",
                     col_select = c(id, qustion_to_id, qustion_to_minister_id)),
            by = "id") |>
  left_join(read_csv("data/mp/ministry_categories.csv", show_col_types = FALSE),
            by = c("qustion_to_minister_id" = "minister_id")) |>
  mutate(oversight         = account + infogather,
         issue_competition = persrep + partyrep,
         yearmonth         = str_sub(as.character(date), 1, 7))

# Government status: as make_table_government_status.R
government_data <- questions |> filter(!is.na(in_government))

# District size: as make_table_district_size.R
district_data <- questions |>
  inner_join(read_csv("data/mp/district_seats.csv", show_col_types = FALSE) |>
               select(period, county, seats),
             by = c("period", "county")) |>
  mutate(log2_seats = log2(seats),
         party_term = paste(party, period))

# Coalition partner: as make_table_coalition_partner.R
cabinets <- read_csv("data/mp/cabinets.csv", show_col_types = FALSE) |>
  filter(StartYear >= 1990) |>
  transmute(cabinet_id = paste(cabinet_short, From), from = as.Date(From),
            to = coalesce(as.Date(To), Sys.Date()),
            cabinet_parties = map(str_split(CabinetPartiesNor, "\\+"),
                                  \(p) unname(coalesce(CABINET_TO_CORPUS_PARTY[p], p)))) |>
  mutate(coalition = lengths(cabinet_parties) > 1)

representatives  <- read_csv("data/mp/representatives_by_period.csv", show_col_types = FALSE, na = "")
party_in_period  <- representatives |> distinct(mp_id, period_id, .keep_all = TRUE) |>
  select(qustion_to_id = mp_id, period_id, party_in_period = party_id)
party_any_period <- representatives |> count(mp_id, party_id) |>
  slice_max(n, n = 1, by = mp_id, with_ties = FALSE) |>
  select(qustion_to_id = mp_id, party_any_period = party_id)
party_as_asker   <- government_data |> count(mp_id, party) |>
  slice_max(n, n = 1, by = mp_id, with_ties = FALSE) |>
  select(qustion_to_id = mp_id, party_as_asker = party)

coalition_data <- government_data |>
  mutate(date      = as.Date(date),
         period_id = PERIOD_IDS[findInterval(date, ELECTIONS) + 1]) |>
  left_join(cabinets, by = join_by(between(date, from, to))) |>
  filter(in_government, coalition) |>
  left_join(party_in_period, by = c("qustion_to_id", "period_id")) |>
  left_join(party_any_period, by = "qustion_to_id") |>
  left_join(party_as_asker, by = "qustion_to_id") |>
  mutate(minister_party      = coalesce(party_in_period, party_any_period, party_as_asker),
         minister_in_cabinet = map2_lgl(minister_party, cabinet_parties, \(p, c) !is.na(p) && p %in% c)) |>
  filter(minister_in_cabinet) |>
  mutate(partner_minister = as.integer(minister_party != party),
         mp_cabinet       = paste(mp_id, cabinet_id))

TEST_DATA <- list(government_status = government_data,
                  district_size     = district_data,
                  coalition_partner = coalition_data)


### Models

# All outcomes for one test and one setup, fitted together (fixest multiple outcomes)
estimate_setup <- function(test_name, setup) {
  spec <- TESTS[[test_name]]
  data <- TEST_DATA[[test_name]]
  fml  <- as.formula(sprintf("c(%s) ~ %s | %s", paste(OUTCOMES, collapse = ", "),
                             spec$predictor, spec$fixed_effects[[setup]]))
  models <- feols(fml, data = data, cluster = as.formula(paste0("~", spec$cluster)), notes = FALSE)
  map(OUTCOMES, \(outcome) {
    model <- models[lhs = paste0("^", outcome, "$")][[1]]
    row   <- coeftable(model)[spec$term, ]
    ci    <- confint(model)[spec$term, ]
    tibble(test = test_name, predictor = spec$predictor, fe_setup = setup,
           fe_label = spec$fe_labels[[setup]], fixed_effects = spec$fixed_effects[[setup]],
           outcome, estimate = row[["Estimate"]], std_error = row[["Std. Error"]],
           conf_low = ci[[1]], conf_high = ci[[2]], p_value = row[["Pr(>|t|)"]],
           n_obs = nobs(model), cluster_var = spec$cluster,
           n_clusters = n_distinct(data[[spec$cluster]][obs(model)]))
  }) |> list_rbind()
}

estimates <- imap(TESTS, \(spec, test_name) {
  map(names(spec$fixed_effects), \(setup) estimate_setup(test_name, setup)) |> list_rbind()
}) |>
  list_rbind() |>
  mutate(outcome_label = coalesce(FUNCTION_LABELS[outcome], FAMILY_OUTCOMES[outcome]),
         family        = coalesce(FAMILY[outcome], FAMILY_OUTCOMES[outcome]),
         .after = outcome)

dir.create(OUT_DIR, showWarnings = FALSE)
write_csv(estimates, ESTIMATES_PATH)


### Figures

plotted <- estimates |> filter(outcome %in% names(FUNCTION_LABELS))
x_range <- range(c(plotted$conf_low, plotted$conf_high, 0))
DODGE   <- 0.2

# Axis labels without the leading zero (-.05, 0, .05)
share_label <- function(x) {
  ifelse(is.na(x), NA_character_,
         ifelse(abs(x) < 1e-12, "0", sub("^(-?)0\\.", "\\1.", sprintf("%.2f", x))))
}

plot_test <- function(test_name) {
  spec   <- TESTS[[test_name]]
  setups <- names(spec$fixed_effects)
  offsets <- setNames(DODGE * (rev(seq_along(setups)) - (length(setups) + 1) / 2), setups)
  d <- plotted |>
    filter(test == test_name) |>
    mutate(row      = match(outcome, names(FUNCTION_LABELS)),
           y        = -row + offsets[fe_setup],
           family   = factor(family, unique(FAMILY)),
           fe_label = factor(fe_label, spec$fe_labels))
  ggplot(d, aes(estimate, y, xmin = conf_low, xmax = conf_high, shape = fe_label, colour = fe_label)) +
    geom_vline(xintercept = 0, linetype = "dashed", colour = "grey55", linewidth = .3) +
    geom_linerange(linewidth = .45) +
    geom_point(size = 1.8, fill = "white") +
    # Families as separate panels without labels; the gaps carry the grouping
    facet_grid(family ~ ., scales = "free_y", space = "free_y") +
    scale_y_continuous(breaks = -seq_along(FUNCTION_LABELS), labels = FUNCTION_LABELS,
                       expand = expansion(add = .35)) +
    scale_x_continuous(limits = x_range, labels = share_label) +
    scale_shape_manual(values = c(16, 17, 22)[seq_along(setups)], name = NULL) +
    scale_colour_manual(values = c("black", "grey35", "grey55")[seq_along(setups)], name = NULL) +
    labs(x = spec$axis_label, y = NULL) +
    theme_minimal(base_size = 9) +
    theme(panel.grid.minor = element_blank(), panel.grid.major.y = element_blank(),
          panel.border = element_rect(fill = NA, colour = "grey80", linewidth = .3),
          axis.text.y = element_text(colour = "black"),
          strip.text = element_blank(), panel.spacing.y = unit(.5, "lines"),
          legend.position = "bottom")
}

walk(names(TESTS), \(test_name) {
  path <- file.path(OUT_DIR, sprintf("coefficients_%s.pdf", test_name))
  # cairo_pdf keeps hyphens as hyphens ("MP-cabinet"); pdf() draws them as minus signs
  ggsave(path, plot_test(test_name), width = 5.5, height = 3.4, device = cairo_pdf)
  cat("figure written to", path, "\n")
})
cat("estimates written to", ESTIMATES_PATH, "\n")
