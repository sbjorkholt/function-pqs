

library(tidyverse)


coder1 <- read_csv("data/manual_coding/train_data_coder1.csv")
coder2 <- read_csv("data/manual_coding/train_data_coder2.csv")
coder3 <- read_csv("data/manual_coding/train_data_coder3.csv")



coder1 <- coder1 |> 
  pull(main) |> 
  str_split("//") |> 
  unlist() |> 
  table()

coder2 <- coder2 |> 
  pull(main) |> 
  str_split("//") |> 
  unlist() |> 
  table()

coder3 <- coder3 |> 
  pull(main) |> 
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
                          "Personlig representasjon"      ~ "Personal representation"),
         sum = coder1 + coder2 + coder3) |> 
  select(Function, coder1:coder3, Sum = sum) |> 
  bind_rows(tibble(Function = "Sum", coder1 = sum(coder1), coder2 = sum(coder2), coder3 = sum(coder3), 
            Sum = sum(sum(coder1) + sum(coder2) + sum(coder3)))) |> 
  kableExtra::kable(format = "latex", 
                    booktabs = TRUE, 
                    linesep = "",
                    caption = "Individual coder counts for main WPQ functions.", 
                    label = "tbl-codercounts") |> 
  kableExtra::row_spec(0, bold = TRUE) |> 
  kableExtra::row_spec(5, hline_after = TRUE, ) |> 
  kableExtra::column_spec(4, border_right = TRUE) |> 
  kableExtra::kable_styling() |> 
  kableExtra::save_kable("tables/coder_counts.tex")
