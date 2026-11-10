#### TABLE: PREDICTED FUNCTION DISTRIBUTION BY PARTY ####
# Mean predicted share of each function among the written questions asked by each
# party's representatives, from the fine-tuned classifier's corpus predictions.
#
# Parties are ordered left to right. The five parties with fewer than 200 questions
# (Kystpartiet, Pasientfokus, Tverrpolitisk Folkevalgte, independents, and Rød
# Valgallianse) are pooled, since a mean over so few questions is not informative.
#
# Output: tables/party_distribution.tex

library(tidyverse)

source("src/r/label_version.R")
PREDICTIONS <- version_path("proportions_norbert4xl_ldl_llm.csv")
CATS <- c("account", "infogather", "persrep", "partyrep", "obstruct")

party_labels <- tribble(
  ~party, ~party_name,
  "R",    "Rødt",
  "SV",   "Sosialistisk Venstreparti",
  "MDG",  "Miljøpartiet De Grønne",
  "A",    "Arbeiderpartiet",
  "Sp",   "Senterpartiet",
  "KrF",  "Kristelig Folkeparti",
  "V",    "Venstre",
  "H",    "Høyre",
  "FrP",  "Fremskrittspartiet"
) |> mutate(rank = row_number())

questions <- read_csv(PREDICTIONS, show_col_types = FALSE) |>
  inner_join(read_csv("data/mp/question_covariates.csv", show_col_types = FALSE),
             by = "id")

by_party <- questions |>
  mutate(party = if_else(party %in% party_labels$party, party, "Other")) |>
  group_by(party) |>
  summarise(n = n(), across(all_of(CATS), mean), .groups = "drop") |>
  left_join(party_labels, by = "party") |>
  mutate(party_name = coalesce(party_name, "Other and independent"),
         rank       = coalesce(rank, 99L)) |>
  arrange(rank)

corpus_row <- questions |>
  summarise(party = "All", party_name = "\\emph{All questions}", n = n(),
            across(all_of(CATS), mean))

format_row <- function(row, bold = FALSE) {
  shares <- sprintf("%.3f", as.numeric(row[CATS]))
  if (bold) shares <- paste0("\\textbf{", shares, "}")
  paste0(row$party_name, " & ", row$party, " & ",
         formatC(row$n, big.mark = ","), " & ",
         paste(shares, collapse = " & "), " \\\\")
}

rows <- c(
  map_chr(seq_len(nrow(by_party)), \(i) format_row(by_party[i, ])),
  "\\addlinespace",
  format_row(corpus_row, bold = TRUE)
)

tex <- c(
  "\\begin{table}[ht]",
  "\\centering",
  "\\caption{Predicted function distribution by party}",
  "\\label{tab-party-distribution}",
  "\\begin{tabular}{llrrrrrr}",
  "\\toprule",
  " & & & \\multicolumn{2}{c}{Oversight} & \\multicolumn{2}{c}{Issue competition} & \\\\",
  "\\cmidrule(lr){4-5} \\cmidrule(lr){6-7}",
  "Party & & $N$ & Account. & Info. & Personal & Party & Obstr. \\\\",
  "\\midrule",
  rows,
  "\\bottomrule",
  "\\end{tabular}",
  paste("\\begin{minipage}{\\textwidth}\\footnotesize\\vspace{2mm}",
        "Cell entries are the mean predicted share of each function across the written",
        "questions asked by that party's representatives; rows sum to one. Parties are",
        "ordered left to right. Predictions from the fine-tuned NorBERT4-xlarge",
        "classifier over all", formatC(nrow(questions), big.mark = ","), "questions.",
        "Differences in personal representation partly reflect where and when a party",
        "holds seats rather than the party itself: the gap between MDG and",
        "Arbeiderpartiet disappears entirely once county and year are held constant,",
        "while the difference in party representation survives unchanged.",
        "\\end{minipage}"),
  "\\end{table}"
)

writeLines(tex, "tables/party_distribution.tex")
cat("wrote tables/party_distribution.tex\n\n")
print(by_party |> select(party, n, all_of(CATS)) |> mutate(across(all_of(CATS), \(x) round(x, 3))))
