
#### TABLE: CODED TYPE CATEGORIES ####
# Reads questions_coded_with_text.csv and writes a booktabs table with
# category descriptions and question counts per coded_type.
# Output: tables/coded_type_categories.tex

library(tidyverse)

coded_type_labels <- tribble(
  ~coded_type,                  ~source,     ~description,
  "main_agree",                 "RA coders", "$\\geq$2 coders independently assigned the same intent category as their primary label",
  "sub_agree",                  "RA coders", "$\\geq$2 coders independently assigned the same intent category as their secondary label",
  "cross_agree",                "RA coders", "$\\geq$2 coders agree on the same category across primary and secondary label slots",
  "single_coder",               "RA coders", "Only one coder reviewed this question; primary label used",
  "main_partisan_targeting",    "Solveig",   "Primary label from keyword-targeted search for partisan campaigning questions",
  "main_persrep_targeting",     "Martin",    "Primary label from keyword-targeted search for personal representation questions",
  "sub_persrep_targeting",      "Martin",    "Secondary label from keyword-targeted search for personal representation questions"
)

coded_type_counts <- read_csv("data/manual_coding/questions_coded_with_text.csv",
                               show_col_types = FALSE) |>
  count(coded_type, name = "n_questions")

coded_type_table <- coded_type_labels |>
  left_join(coded_type_counts, by = "coded_type") |>
  mutate(
    n_questions = replace_na(n_questions, 0),
    coded_type  = paste0("\\texttt{", gsub("_", "\\\\_", coded_type), "}")
  )

source_groups <- rle(coded_type_table$source)

rows <- character(nrow(coded_type_table))
current_source <- ""
for (i in seq_len(nrow(coded_type_table))) {
  row <- coded_type_table[i, ]
  addspace <- i > 1 && row$source != current_source
  line <- paste0(
    if (addspace) "\\addlinespace\n" else "",
    row$coded_type, " & ", row$source, " & ",
    row$description, " & ", row$n_questions, " \\\\"
  )
  rows[i] <- line
  current_source <- row$source
}

tex <- c(
  "\\begin{table}[ht]",
  "\\centering",
  "\\caption{Training data coding categories}",
  "\\label{tab-coded-types}",
  "\\begin{tabular}{llp{6.5cm}r}",
  "\\toprule",
  "\\texttt{coded\\_type} & Source & Description & $N$ \\\\",
  "\\midrule",
  rows,
  "\\bottomrule",
  "\\end{tabular}",
  "\\end{table}"
)

writeLines(tex, "tables/coded_type_categories.tex")
