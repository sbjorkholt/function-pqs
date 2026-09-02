library(dplyr)
library(tidyr)
library(readr)
library(stringr)

# Loading the results from the norbert classification
norbert_results <- read_csv("data/proportions_norbert_large.csv", show_col_types = FALSE)

# Reading WPQ analysis data
wpq <- read_csv("data/written_analysis.csv", show_col_types = FALSE)
wpq$mp_id <- ifelse(is.na(wpq$mp_id), "NA", wpq$mp_id)

# Standardizing id variable for the two datasets
wpq$id <- str_c(wpq$id, "_", wpq$mp_id)
norbert_results$id <- str_extract(norbert_results$file_name, "[0-9]+\\_[A-ZÆØÅ]+")

norbert_results <- norbert_results |> 
  filter(id %in% wpq$id) |> 
  pivot_longer(cols = c("account", "partyrep", "persrep", "infogather")) |> 
  summarize(class = name[which.max(value)], .by = "id")


wpq <- wpq |> 
  left_join(norbert_results, by = "id")


write_csv(wpq, "data/written_analysis_with_norbert.csv")
