require(tidyverse, quietly = TRUE)    
require(quanteda, quietly = TRUE)         
require(xgboost, quietly = TRUE)    

sw_nor <- readLines("~/Dropbox/postdoc/storting/papers/party_classification/data/nob_stopwords.txt")

speech_data <- read_csv("./data/matches/written_all.csv")

set.seed(9930)

speech_data <- speech_data |> 
  filter(role == "Representant") |> 
  filter(party_id.x %in% c("A", "FrP", "H", "V", "KrF", "Sp", "SV")) |>
  mutate(file_id = str_c(q_id, "_", mp_id)) |> 
  select(file_id, match_any)

saveRDS(speech_data, "~/Dropbox/postdoc/storting/papers/question_intent/data/persrep_prep_xgboost.rds")
