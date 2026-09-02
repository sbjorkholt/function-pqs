rm(list = ls())

library(pbmcapply)
library(dplyr)

wpqs <- pbmclapply(
  list.files("data/single_questions/wpqs/", full.names = TRUE), \(x) {
    
    read.csv(x, colClasses = "character", row.names = NULL) |> 
      mutate(text = paste(question_text, justification, collapse = " "))
    
  }, 
  mc.cores = detectCores()-2
) |> bind_rows()

write.csv(wpqs, "data/wpqs.csv", row.names = FALSE)
