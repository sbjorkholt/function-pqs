library(text)
library(stortingscrape, include.only = "read_obt")
library(stringr)
library(dplyr)
library(tictoc)
library(tidyverse)
obt_files <- list.files("../question_sentiment/data/tagged", full.names = TRUE)

candidate_labels <- c("intensjonen bak stortingsrepresentantens spørsmål er å ansvarliggjøre regjeringen",
                      "intensjonen bak stortingsrepresentantens spørsmål er å hente informasjon fra regjeringen",
                      "intensjonen bak stortingsrepresentantens spørsmål er å promotere sine egne interesser",
                      "intensjonen bak stortingsrepresentantens spørsmål er å promotere sitt politiske partis interesser",
                      "intensjonen bak stortingsrepresentantens spørsmål er å obstruere regjeringen")

for(f in obt_files) {
  
  id <- str_extract(f, "[0-9]+\\_[A-ZÆØÅ]+")
  
  if(file.exists(str_c("data/zero_shot/", id, ".csv"))) next
  
  # if(f == "data/tagged/66166_JTS.txt") next # this is just a punctuation, so skipping
  
  tmp <- read_obt(f)
  
  tmp_grpd <- tmp |> 
    group_by(sentence) |> 
    group_split()
  
  segments <- sapply(tmp_grpd, \(x) {
    x$token |> 
      str_c(collapse = " ") |> 
      str_replace("\\s\\.\\s*$", ".") |> 
      str_replace_all("\\s\\,\\s", ", ")
  })
  
  # When a segment is too long, reduce it arbitrarily. Sentences this long
  # should be marginal and inconsequential anyways
  segments <- sapply(segments, \(x) {
    ifelse(nchar(x) > 1000, str_sub(x, 1, 1000), x)
  }, USE.NAMES = FALSE)
  # sapply(segments, nchar, USE.NAMES = F)
  
  # tic()
  tmp_class <- textZeroShot(
    sequences        = segments,
    candidate_labels = candidate_labels,
    multi_label      = FALSE,
    model            = "NbAiLab/nb-bert-base-mnli",
    device           = "gpu"
  )
  # time <- toc(quiet = TRUE)
  
  tmp_class <- tmp_class |> 
    pivot_longer(starts_with("labels")) |> 
    select(name, value, scores_x_1:scores_x_5, sequence) |> 
    mutate(name = str_remove(name, "labels_"),
           value = case_when(
             str_detect(value, "ansvarliggjøre")   ~ "account",
             str_detect(value, "informasjon")      ~ "informa",
             str_detect(value, "egne interesser")  ~ "persrep",
             str_detect(value, "politiske partis") ~ "partrep",
             str_detect(value, "obstruere")        ~ "obstruc",
           )
    ) |> 
    mutate(score = case_when(
      name == "x_1" ~ scores_x_1,
      name == "x_2" ~ scores_x_2,
      name == "x_3" ~ scores_x_3,
      name == "x_4" ~ scores_x_4,
      name == "x_5" ~ scores_x_5,
    )) |> 
    select(sequence, value, score) |> 
    group_by(value) |> 
    summarize(score = mean(score))
  
  tmp_class$mp_id <- str_remove(id, "[0-9]+\\_")
  tmp_class$wq_id <- str_extract(id, "[0-9]+")
  
  cat("\014")
  
  cat(
    "\r",
    round((which(obt_files == f) / length(obt_files)) * 100, digits = 3),
    "% (Last used: ",
    round(time$toc - time$tic, 1),
    "s)          \n",
    sep = ""
  )
  
  
  
  readr::write_csv(tmp_class, str_c("data/zero_shot/", id, ".csv"), progress = FALSE)
  
}



