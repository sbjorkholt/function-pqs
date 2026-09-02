library(readr)
library(dplyr)


## Coder 1
coder1 <- read_csv("data/manual_coding/sample1/beatesba.csv", 
                  name_repair = "universal_quiet",
                  show_col_types = FALSE, 
                  col_select = c("coder", "main", "text")) |> 
  filter(grepl("//", main) == FALSE)


write_csv(coder1, "data/manual_coding/train_data_coder1.csv")


## Coder 2
coder2 <- read_csv("data/manual_coding/sample2/ingrkjoh.csv", 
                   name_repair = "universal_quiet",
                   show_col_types = FALSE, 
                   col_select = c("coder", "main", "text")) |> 
  filter(grepl("//", main) == FALSE)


write_csv(coder2, "data/manual_coding/train_data_coder2.csv")


## Coder 3
coder3 <- read_csv("data/manual_coding/sample3/sophiesk.csv", 
                   name_repair = "universal_quiet",
                   show_col_types = FALSE, 
                   col_select = c("coder", "main", "text")) |> 
  filter(grepl("//", main) == FALSE)

# coder3 <- coder3[-5, ]

write_csv(coder3, "data/manual_coding/train_data_coder3.csv")
