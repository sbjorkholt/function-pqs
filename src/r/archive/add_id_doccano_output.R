rm(list = ls())

library(jsonlite)
library(dplyr)
library(pbmcapply)

# Listing all original txt files
wq_txt_files <- list.files("data/w_quest_txt", full.names = TRUE)

# Reading the text and unlisting -- this is the vector to match with later
txt_files <- lapply(wq_txt_files, readLines) |> unlist()

# List the samples 
samples <- list.files(recursive = TRUE, pattern = ".jsonl")
samples <- samples[which(grepl("solvebjo|martigso", samples) == FALSE)]

# For each sample
for(i in samples) {
  
  cat(i, "\n")
  
  # Extract what sample this is
  current_sample <- stringr::str_extract(i, "sample[0-9]+")
  
  # Extract the coder
  current_coder <- stringr::str_extract(i, "[a-z]+\\.jsonl") |> 
    gsub(pattern = "\\.jsonl", replacement = "", x = _)
  
  # Read json for the current sample
  wq_json <- pbmclapply(readLines(i), \(x) {
    
    # Convert to json object
    x <- fromJSON(x)
    
    # Convert label to data frame
    x$label <- data.frame(x$label)
    
    # Assign main and sub categories
    x$label$cat <- apply(x$label, 1, function(y) gsub("\\[|\\]", "", substr(x$text, y[1], y[2])))
    
    
    # Remove indicator for question and justification + surplus white space
    x$text <- x$text |>
      gsub(pattern = "Begrunnelse\\:|Spørsmål\\:|\\[(.*?)$", 
           replacement = "", 
           x = _) |> 
      gsub(pattern = "\\n+", 
           replacement = " ", 
           x = _) |> 
      gsub(pattern = "NA$",
           "",
           x = _) |> 
      trimws()
    
    # Checking for exact matches
    txt_match <- which(x$text == txt_files)
    
    
    # If there are more or less matches than 1 ...
    if(length(txt_match) != 1) {
      
      # extract only the question part of the question (exclude everything else)
      txt_match <- which(gsub("\\?(.*?)$", "", x$text) == gsub("\\?(.*?)$", "", txt_files))
    } 
    
    # If there are still more or less matches than 1 ...
    if(length(txt_match) != 1) { 
      
      # Match with the first 200 characters of both texts
      txt_match <- which(substr(x$text, 1, 200) == substr(txt_files, 1, 200))
      
    }
    
    # If there are still more or less matches than 1 ...
    if(length(txt_match) != 1) { 
      
      # Match with the first 200 characters of both texts
      txt_match <- which(agrepl(substr(x$text, 1, 200), substr(txt_files, 1, 200), max.distance = 5))
      
    }
    
    # If there are more or less matches than 1 now, the process will be stopped
    if(length(txt_match) != 1) stop("buhu!")
    
    # Extracting the ID of the question 
    x$id <- wq_txt_files[txt_match] |> gsub(pattern = "data\\/w_quest_txt\\/|\\.txt", replacement = "", x = _)
    
    
    # Combining all the data
    tmp <- data.frame(id = x$id,
                      sample = current_sample,
                      coder = current_coder,
                      main = paste(x$label$X3[which(x$label$cat == "Hovedkategori")], collapse = "//"),
                      sub = paste(x$label$X3[which(x$label$cat == "Subkategorier")], collapse = "//"),
                      text = x$text,
                      text_match = txt_files[txt_match]
    )
    
    
    # And returning
    return(tmp)
    
  }, mc.cores = detectCores() - 2)

  # Now, bind all coders' within the sample to one data frame
  wq_json_df <- do.call(rbind, wq_json)
  
  # and write the result as a csv
  write.csv(wq_json_df, file = gsub("\\.jsonl", ".csv", i))

}

