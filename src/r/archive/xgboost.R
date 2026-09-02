library(tidyverse)
library(quanteda)
library(xgboost)
library(pbapply)


set.seed(654564)


wpq_data <- read_csv("data/written_analysis_with_norbert.csv", show_col_types = FALSE) 

wpq_data <- wpq_data |> 
  mutate(fold = sample(sprintf("fold%d", 0:4), size = length(id), replace = TRUE),
         id = ifelse(is.na(id), "NA", id),
         .by = "parl_period") |> 
  drop_na(id, class, fold, parl_period, text)

# Tuning grid for xgboost
tg <- expand.grid(etas = seq(.1, 1, .2) , depths = seq(1, 10, 2)) |> 
  tibble()


wpq_corpus <- corpus(wpq_data$text,
                     docvars = wpq_data[, c("id", "class", "fold", "parl_period", "text")],
                     docnames = wpq_data$id)


wpq_tokens <- tokens(wpq_corpus, 
                     remove_punct = TRUE,
                     remove_symbols = TRUE,
                     remove_numbers = TRUE,
                     remove_separators = TRUE)

sw_nor <- read_csv("../question_sentiment/data/stop_words.csv", show_col_types = FALSE)$lemma[1:100]
sw_nor <- unique(c(sw_nor, stopwords("no")))

wpq_tokens_reduced <- tokens_remove(wpq_tokens, sw_nor)


wpq_dfm <- dfm(wpq_tokens_reduced, tolower = TRUE)


for(i in as.character(unique(wpq_data$parl_period))) {
  
  cat("===== Election:", i, "=====\n")
  
  wpq_period_dfm <- dfm_subset(wpq_dfm, parl_period == i)
  
  lapply(unique(wpq_data$fold), \(x) {
    
    cat("\t=====", x, "=====\n")
    wpq_fold_train <- dfm_subset(wpq_period_dfm, fold != x)
    wpq_fold_test <- dfm_subset(wpq_period_dfm, fold == x) 
    docvars(wpq_fold_train)$class <- docvars(wpq_fold_train)$class |> factor() |> as.integer() - 1
    
    weights <- length(docvars(wpq_fold_train)[, "class"]) /
      (length(unique(docvars(wpq_fold_train)[, "class"])) * 
         table(docvars(wpq_fold_train)[, "class"]))[as.character(docvars(wpq_fold_train)[, "class"])]
    
    boost_cv <- lapply(seq_len(nrow(tg)), \(y) {
      
      cat("\t\t==== ", y, ". ETA = ", tg$etas[y], ", depth = ", tg$depths[y], " ====\n", sep = "")
      
      fit <- xgb.cv(
        data          = wpq_fold_train, 
        label         = docvars(wpq_fold_train)$class,
        max.depth     = tg$depths[y],
        eta           = tg$etas[y],
        nrounds       = 200, 
        objective     = "multi:softprob",
        num_class     = 4,
        verbose       = FALSE,
        weights       = weights,
        nfold         = 5,
        eval_metric   = "mlogloss",
        nthread       = 20,
      )
      
      return(fit)
    })
    
    boost_cv_minmlogloss <- lapply(boost_cv, \(y) {
      tibble(
        mlogloss_mean = y$evaluation_log$test_mlogloss_mean[which.min(y$evaluation_log$test_mlogloss_mean)],
        ntrees = which.min(y$evaluation_log$test_mlogloss_mean)
      )
      
    }) |> bind_rows()
    
    tg_period <- bind_cols(tg, boost_cv_minmlogloss)
    
    
    cat("\n****Best model estimation with depth = ", tg_period$depths[which.min(tg_period$mlogloss_mean)], 
        ", eta = ", tg_period$etas[which.min(tg_period$mlogloss_mean)],
        ", and ntrees = ", tg_period$ntrees[which.min(tg_period$mlogloss_mean)],"****\n", sep = "")
    
    boost_fit <- xgboost(
      data                  = wpq_fold_train, 
      label                 = docvars(wpq_fold_train)$class, 
      max.depth             = tg_period$depths[which.min(tg_period$mlogloss_mean)], 
      eta                   = tg_period$etas[which.min(tg_period$mlogloss_mean)],
      nrounds               = tg_period$ntrees[which.min(tg_period$mlogloss_mean)],
      objective             = "multi:softprob",
      num_class             = 4,
      verbose               = 1,
      print_every_n         = ceiling(tg_period$ntrees[which.min(tg_period$mlogloss_mean)] / 5),
      nthread               = parallel::detectCores()-1,
      weight                = weights,
      eval_metric           = "mlogloss"
    )
    
    saveRDS(boost_fit, str_c("data/xgboost/", i, "/", x, "_model.rds"))
    
    pred_boost <- predict(boost_fit, newdata = wpq_fold_test) |> 
      matrix(ncol = 4, byrow = TRUE) |> 
      data.frame(pred = _)
    
    names(pred_boost) <- c("account", "infogather", "partyrep", "persrep")
    
    pred_boost <- bind_cols(
      docvars(wpq_fold_test),
      pred_boost
    )
    
    saveRDS(pred_boost, str_c("data/xgboost/", i, "/", x, "_pred_boost.rds"))
    
    pred_boost$pred_class <- apply(pred_boost[, 6:9], 1, which.max)
    pred_boost$pred_class <- as.character(factor(pred_boost$pred_class, labels = c("account", "infogather", "partyrep", "persrep")))
    
    cat("Fscore:", round(tonR::Fscores_maker(pred_boost, "class", "pred_class")$f1_macro, 3), "\n\n")
    
  })
  
}

# for(i in as.character(unique(wpq_data$parl_period))) dir.create(str_c("data/xgboost/", i), recursive = T)
