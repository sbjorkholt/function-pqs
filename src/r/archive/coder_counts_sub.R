

library(tidyverse)


coder1 <- read_csv("data/manual_coding/sample1/beatesba.csv")
coder2 <- read_csv("data/manual_coding/sample2/ingrkjoh.csv")
coder3 <- read_csv("data/manual_coding/sample3/sophiesk.csv")


coder1 <- coder1 |> 
  pull(sub) |> 
  str_split("//") |> 
  unlist() |> 
  table()

coder2 <- coder2 |> 
  pull(sub) |> 
  str_split("//") |> 
  unlist() |> 
  table()

coder3 <- coder3 |> 
  pull(sub) |> 
  str_split("//") |> 
  unlist() |> 
  table()



tibble(cat = names(coder1),
       coder1 = as.numeric(coder1),
       coder2 = c(as.numeric(coder2[1]), 0, as.numeric(coder2[2:4])),
       coder3 = as.numeric(coder3)) |> 
  mutate(Function = case_match(cat,
                               "Ansvarliggjøring"              ~ "Accountability",
                               "Apolitisk strategi"            ~ "Obstruction",
                               "Informasjonsinnhenting"        ~ "Information gathering",
                               "Partipolitisk representasjon"  ~ "Partisan campaigning",
                               "Personlig representasjon"      ~ "Personal representation")) |> 
  select(Function, coder1:coder3) |> 
  kableExtra::kable(format = "latex", 
                    caption = "Individual coder counts for main WPQ functions.", 
                    label = "tbl-codercounts") |> 
  kableExtra::save_kable("tables/coder_counts_sub.tex")
