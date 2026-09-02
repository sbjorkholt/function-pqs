library(readr)
library(stringr)

questions_coded <- read_csv("data/questions_coded.csv", show_col_types = FALSE)

questions_coded$text <- lapply(questions_coded$id, \(x) readLines(str_c("data/w_quest_txt/", x, ".txt"))) |> unlist()

write_csv(questions_coded, "data/questions_coded_with_text.csv")