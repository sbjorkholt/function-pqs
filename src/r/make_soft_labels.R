
#### SOFT LABEL CONSTRUCTION FOR LDL ####
# Produces data/manual_coding/questions_soft_labels.csv with one row per document,
# columns: id, account, infogather, persrep, partyrep, obstruct, text
# Weights reflect annotation confidence and main/sub position.

library(tidyverse)

cats <- c("account", "infogather", "persrep", "partyrep", "obstruct")

coded_type_weights <- tibble(
  coded_type = c("ra_main",        "ra_sub",
                 "researcher_main", "researcher_sub",
                 "main_partisan_targeting",
                 "main_persrep_targeting", "sub_persrep_targeting"),
  weight     = c(1.00,             0.40,
                 1.50,             0.60,
                 1.50,
                 1.50,             0.60)
)

coded <- read_csv("data/manual_coding/questions_coded_with_text.csv", show_col_types = FALSE) |>
  left_join(coded_type_weights, by = "coded_type")

soft_labels <- coded |>
  group_by(id) |>
  mutate(w_norm = weight / sum(weight)) |>
  ungroup() |>
  pivot_wider(
    id_cols     = id,
    names_from  = type,
    values_from = w_norm,
    values_fill = 0,
    values_fn   = sum
  )

for (cat in cats) {
  if (!cat %in% names(soft_labels)) soft_labels[[cat]] <- 0
}

soft_labels <- soft_labels |>
  select(id, all_of(cats))

stopifnot(all(abs(rowSums(soft_labels[cats]) - 1) < 1e-9))

coded_text <- coded |>
  distinct(id, .keep_all = TRUE) |>
  select(id, text)

soft_labels_text <- soft_labels |>
  left_join(coded_text, by = "id") |>
  drop_na(text)

write_csv(soft_labels_text, "data/manual_coding/questions_soft_labels.csv")

cat("Documents with soft labels:", nrow(soft_labels_text), "\n")
cat("Documents with dual-category mass:\n")
soft_labels_text |>
  mutate(n_nonzero = rowSums(across(all_of(cats)) > 0)) |>
  count(n_nonzero) |>
  print()

cat("\nCategory marginals:\n")
soft_labels_text |>
  summarise(across(all_of(cats), mean)) |>
  print()
