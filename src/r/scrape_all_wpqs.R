rm(list = ls())

library(stortingscrape)
library(dplyr)
library(pbapply)
library(readr)

# Extracting sessions after WPQs were introduced
valid_sessions <- parl_sessions$id[which(parl_sessions$from > as.Date(parl_sessions$from[which(parl_sessions$id == "1995-96")]))]

pblapply(valid_sessions, \(x) {
  
  # Skipping files already downloaded
  if(file.exists(paste0("data/session_questions/wpqs/", x, ".csv"))) return(NULL)
  
  # Downloading all WPQs for session x
  session_wpqs <- get_session_questions(x, 
                                             good_manners = rnorm(1, 2, .05), 
                                             q_type = "skriftligesporsmal")
  
  # Writing the data to file
  write_csv(session_wpqs, file = paste0("data/session_questions/wpqs/", x, ".csv"))
  
  return(NULL)
  
})

# Making data frame for session questions
session_wpqs <- lapply(list.files("data/session_questions/wpqs", pattern = ".csv", full.names = TRUE), \(x) {
  read_csv(x, show_col_types = FALSE)
}) |> bind_rows()

# Downloading additional data for each WPQ
pblapply(as.character(session_wpqs$id), \(y) {
  
  
  # Skipping files already downloaded
  if(file.exists(paste0("data/single_questions/wpqs/", y, ".csv"))) return(NULL)
  
  cat("Question:", y, "\r")
  
  # Tryin to download question y
  question <- try(get_question(y, good_manners = abs(rnorm(1, 2, 1))), silent = TRUE)
  
  # If it returns an error, write the ID to file
  if(class(question) == "try-error") {
    
    write(y, file = "data/single_question_error_ids.txt", append = TRUE)
    
    return(NULL)
    
  }
  
  # ... else, write question to file
  write_csv(question, file = paste0("data/single_questions/wpqs/", y, ".csv"))
  
})

