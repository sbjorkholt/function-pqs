#### FIGURE: EXPECTED SHARES IN OPPOSITION AND GOVERNMENT AGAINST THE SPREAD OF MPs ####
# Is the government-status effect large? Shows the expected share of the average MP
# in opposition and in government (the model behind columns 1 and 3 of
# tables/government_status_models.tex, make_table_government_status.R) against how
# far MPs are spread on the same share.
#
#   histogram -- each MP's expected share in opposition: the MP fixed effect from the
#                government-status model, so MPs are compared net of time in government
#   lines     -- expected share of the average MP in opposition (mean of those fixed
#                effects) and in government (that mean plus the within-MP estimate),
#                each with a 95% CI as a band
#
# The CIs come from a cluster bootstrap over MPs. marginaleffects cannot give
# uncertainty for expected values here, because it cannot account for the
# fixed-effect parameters; resampling MPs and refitting carries that uncertainty.
#
# MPs with few questions have noisy fixed effects, which widens the spread; the
# threshold below trims the worst of it, and what noise remains makes the benchmark
# conservative.
#
# Output: figures/government_status_expected_values.pdf

suppressMessages({ library(tidyverse); library(fixest) })

source("src/r/label_version.R")
PREDICTIONS     <- version_path("proportions_norbert4xl_ldl_llm.csv")
OUT_PATH        <- "figures/government_status_expected_values.pdf"
MIN_QUESTIONS   <- 20
BOOTSTRAP_DRAWS <- 1000
BOOTSTRAP_SEED  <- 382132

SUB_TYPE_LABELS <- c(account = "Accountability", infogather = "Information gathering")
STATUS_LEVELS   <- c("Opposition", "Government")
# The MP spread recedes in neutral grey; the two statuses take slots 1-2 of the
# dataviz default categorical palette, which pass the colour-vision checks.
SPREAD_COLOUR  <- "grey75"
STATUS_COLOURS <- c(Opposition = "#689d6a", Government = "#d79921")


### Data (same as make_table_government_status.R)

# na = "": Nikolai Astrup's mp_id is the literal string "NA"
questions <- read_csv(PREDICTIONS, show_col_types = FALSE) |>
  inner_join(read_csv("data/mp/question_covariates.csv", show_col_types = FALSE, na = ""),
             by = "id") |>
  filter(!is.na(in_government)) |>
  add_count(mp_id, name = "mp_questions")


### Expected values

# Fits both sub-types with MP fixed effects on `data`, whose MP identifier is
# `mp_column`, and returns the expected share of the average MP (among MPs with
# enough questions) in opposition and in government.
expected_values <- function(data, mp_column) {
  models <- feols(as.formula(sprintf("c(%s) ~ in_government | %s",
                                     paste(names(SUB_TYPE_LABELS), collapse = ", "), mp_column)),
                  data = data, notes = FALSE)
  mp_questions <- distinct(data, .data[[mp_column]], mp_questions) |> deframe()
  map2_dfr(as.list(models), names(SUB_TYPE_LABELS), \(model, outcome) {
    mp_baselines <- fixef(model)[[mp_column]]
    mp_baselines <- mp_baselines[mp_questions[names(mp_baselines)] >= MIN_QUESTIONS]
    opposition   <- mean(mp_baselines)
    tibble(sub_type = SUB_TYPE_LABELS[[outcome]],
           status   = STATUS_LEVELS,
           expected = c(opposition, opposition + coef(model)[["in_governmentTRUE"]]))
  })
}

point_estimates <- expected_values(questions, "mp_id")

# Cluster bootstrap: resample MPs with replacement, giving each draw of an MP its own
# identifier so a twice-drawn MP gets two fixed effects.
questions_by_mp <- split(questions, questions$mp_id)
set.seed(BOOTSTRAP_SEED)
bootstrap_draws <- map_dfr(seq_len(BOOTSTRAP_DRAWS), \(draw) {
  sampled_mps <- sample(names(questions_by_mp), replace = TRUE)
  questions_by_mp[sampled_mps] |>
    set_names(seq_along(sampled_mps)) |>
    bind_rows(.id = "bootstrap_mp") |>
    expected_values("bootstrap_mp")
})

expected_shares <- bootstrap_draws |>
  group_by(sub_type, status) |>
  summarise(ci_low  = quantile(expected, 0.025),
            ci_high = quantile(expected, 0.975), .groups = "drop") |>
  left_join(point_estimates, by = c("sub_type", "status")) |>
  mutate(status = factor(status, levels = STATUS_LEVELS))

# Each MP's expected share in opposition, from the full-sample model
mp_spread <- feols(c(account, infogather) ~ in_government | mp_id, data = questions,
                   notes = FALSE) |>
  as.list() |>
  map2_dfr(names(SUB_TYPE_LABELS), \(model, outcome) {
    enframe(fixef(model)$mp_id, name = "mp_id", value = "expected") |>
      mutate(sub_type = SUB_TYPE_LABELS[[outcome]])
  }) |>
  semi_join(filter(questions, mp_questions >= MIN_QUESTIONS), by = "mp_id")

# Printed for the text, kept out of the figure
print(expected_shares |> arrange(sub_type, status))
cat("\nMPs in the spread:", n_distinct(mp_spread$mp_id), "\n")


### Plot

# The lower status label sits left of its line and the higher one right, so the two
# never collide however close the lines are.
status_labels <- expected_shares |>
  group_by(sub_type) |>
  mutate(is_higher = expected == max(expected),
         label_x   = if_else(is_higher, ci_high, ci_low),
         hjust     = if_else(is_higher, 0, 1),
         nudge     = if_else(is_higher, 0.006, -0.006)) |>
  ungroup()

ggplot(mp_spread, aes(expected)) +
  geom_histogram(aes(y = after_stat(count / sum(count))),
                 binwidth = 0.01, fill = SPREAD_COLOUR, colour = "white", linewidth = 0.3) +
  geom_rect(data = expected_shares, inherit.aes = FALSE,
            aes(xmin = ci_low, xmax = ci_high, ymin = -Inf, ymax = Inf, fill = status),
            alpha = 0.2) +
  geom_vline(data = expected_shares, aes(xintercept = expected, colour = status),
             linewidth = 0.8) +
#  geom_text(data = status_labels, aes(x = label_x + nudge, y = Inf, label = status, hjust = hjust),
#            vjust = 1.5, size = 3.4, colour = "grey15") +
  facet_wrap(~sub_type, ncol = 1) +
  scale_colour_manual(values = STATUS_COLOURS) +
  scale_fill_manual(values = STATUS_COLOURS) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.15))) +
  labs(x = "Expected share of question", y = "Share of MPs", color = "", fill = "") +
  theme_minimal(base_size = 12) +
  theme(legend.position    = "inside",
        legend.position.inside = c(.9, .5),
        panel.grid.minor   = element_blank(),
        panel.grid.major.x = element_blank(),
        strip.text         = element_text(hjust = 0, face = "bold"))
ggsave(OUT_PATH, width = 9, height = 7, device = cairo_pdf)

