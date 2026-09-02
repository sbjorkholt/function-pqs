
#######################################################################################################
############################################### FOX RUN ############################################### 
#######################################################################################################

pacman::p_load(tidyverse, tidymodels, textrecipes, text, broom, modeldata, textdata, stopwords, pROC, future)

################################################## DATA ################################################## 

train <- readRDS("train.rds")
folds <- readRDS("folds.rds")

glove <- readRDS("glove6b.rds")


no_stopwords <- stopwords(language = "no", source = "snowball")

############################################# PREPROCESSING ##############################################

### TF-IDF
recipe_tfidf <- recipe(type ~ ., data = train) %>% 
  update_role(type, new_role = "outcome") %>%
  update_role(text, new_role = "predictor") %>%
  step_filter(text != "") %>%
  step_tokenize(text, options = list(strip_punct = TRUE)) %>% # Tokenize the text into units
  step_stopwords(text, custom_stopword_source = no_stopwords) %>% # Remove stopwords from the text
  step_stem(text, options = list(language = "no")) %>% # Stem the words
  step_tokenfilter(text, max_tokens = tune(), min_times = tune()) %>% # Tune word occurence
  step_tfidf(text, prefix = "") %>% # Vectorize the text using TF-IDF
  step_zv(all_predictors(), -all_outcomes()) %>% # Remove all zero variance predictors
  step_normalize(all_predictors(), -all_outcomes()) %>% # Normalize predictors
  themis::step_smote(type, over_ratio = .9, skip = TRUE)

### GLOVE WORD EMBEDDINGS
recipe_embedding_glove <- recipe(type ~ ., data = train) %>% 
  update_role(type, new_role = "outcome") %>%
  update_role(text, new_role = "predictor") %>%
  step_filter(text != "") %>%
  step_tokenize(text, options = list(strip_punct = TRUE)) %>% # Tokenize the text into units
  step_stopwords(text, custom_stopword_source = no_stopwords) %>% # Remove stopwords from the text
  step_stem(text, options = list(language = "no")) %>% # Stem the words
  step_tokenfilter(text, max_tokens = tune(), min_times = tune()) %>% # Tune word occurence
  step_word_embeddings(text, embeddings = glove6b) %>% # Vectorize the text using word embeddings
  step_zv(all_predictors(), -all_outcomes()) %>% # Remove all zero variance predictors
  step_normalize(all_predictors(), -all_outcomes()) %>% # Normalize predictors
  themis::step_smote(type, over_ratio = .9, skip = TRUE)

### FASTTEXT WORD EMBEDDINGS
recipe_embedding_bert <- recipe(type ~ ., data = train) %>% 
  update_role(type, new_role = "outcome") %>%
  update_role(text, new_role = "predictor") %>%
  step_filter(text != "") %>%
  step_tokenize(text, options = list(strip_punct = TRUE)) %>% # Tokenize the text into units
  step_stopwords(text, custom_stopword_source = no_stopwords) %>% # Remove stopwords from the text
  step_stem(text, options = list(language = "no")) %>% # Stem the words
  step_tokenfilter(text, max_tokens = tune(), min_times = tune()) %>% # Tune word occurence
  step_word_embeddings(text, embeddings = glove6b) %>% # Vectorize the text using word embeddings
  step_zv(all_predictors(), -all_outcomes()) %>% # Remove all zero variance predictors
  step_normalize(all_predictors(), -all_outcomes()) %>% # Normalize predictors
  themis::step_smote(type, over_ratio = .9, skip = TRUE)

################################################## MODELS ##################################################

### LASSO
lasso_mod <- multinom_reg(
  penalty = tune(), mixture = 1) %>%
  set_engine("glmnet") %>%
  set_mode("classification")

### RIDGE
ridge_mod <- multinom_reg(
  penalty = tune(), mixture = 0) %>%
  set_engine("glmnet") %>%
  set_mode("classification")

### ELASTIC NET
elasticnet_mod <- multinom_reg(
  penalty = tune(), mixture = tune()) %>%
  set_engine("glmnet") %>%
  set_mode("classification")

### RANDOM FOREST
rf_mod <- rand_forest(
  mtry = tune(), trees = tune(), min_n = tune()) %>%
  set_engine("ranger", num.threads = 7, importance = "impurity") %>%
  set_mode("classification")

### SVM
svm_mod <- svm_rbf(
  cost = tune(), rbf_sigma = tune()) %>%
  set_engine("kernlab") %>%
  set_mode("classification")

### XGBOOST
xgboost_mod <- boost_tree(
  trees = 1000,
  tree_depth = tune(), 
  min_n = tune(),
  loss_reduction = tune(),                     
  sample_size = tune(), mtry = tune(),         
  learn_rate = tune()) %>%  
  set_engine("xgboost") %>%
  set_mode("classification") 

### NEURAL NET
nnet_mod <- mlp(
  epochs = tune(), hidden_units = tune(), penalty = tune(), learn_rate = tune()) %>%
  set_engine("brulee", validation = 0) %>% 
  set_mode("classification")

############################################ HYPERPARAMETER TUNING ##############################################

### LASSO
grid_lasso <- 
  crossing(
    penalty = 10^seq(-4, 0, length = 30), # The lambda, i.e. penalty parameter
    max_tokens = c(500, 800, 1000, 1200, 1500, 1700, 2000),
    min_times = c(1, 2, 3)
  )

### RIDGE
grid_ridge <- 
  crossing(
    penalty = 10^seq(-4, 0, length = 30), # The lambda, i.e. penalty parameter
    max_tokens = c(500, 800, 1000, 1200, 1500, 1700, 2000),
    min_times = c(1, 2, 3)
  )

### ELASTIC NET
grid_elasticnet <- 
  crossing(
    penalty = 10^seq(-4, 0, length = 30), # The lambda, i.e. penalty parameter
    mixture = c(0.1, 0.25, 0.50, 0.75, 0.9), # 0 gives Lasso, 1 gives Ridge. Somewhere in between we have ElasticNet
    max_tokens = c(500, 800, 1000, 1200, 1500, 1700, 2000),
    min_times = c(1, 2, 3)
  )

### RANDOM FOREST
grid_rf <- 
  grid_regular(
    mtry(range = c(10, 30)), # The number of predictors to sample at each split
    min_n(range = c(2, 8)), # The number of observations needed to keep splitting nodes
    trees(range = c(500, 1200)), # The number of trees (i.e. individual models) to produce and compare 
    max_tokens(range = c(500, 2000)),
    min_times(range = c(1, 3)),
    levels = 5
  )

### SVM
grid_svm <- 
  crossing(
    cost = cost(c(-6, 1)), # The cost parameter, i.e. how hard or soft the large margin classification should be
    rbf_sigma = rbf_sigma(c(-7, -1)), # The kernel function, i.e. the reach of a training instance
    max_tokens = c(500, 800, 1000, 1200, 1500, 1700, 2000),
    min_times = c(1, 2, 3)
  )

### XGBOOST
grid_xgboost <- grid_latin_hypercube(
  tree_depth(), # Model complexity
  min_n(), # Model complexity
  loss_reduction(), # Model complexity
  sample_size = sample_prop(), # Randomness
  finalize(mtry(), train), # Randomness
  learn_rate(), # Step size
  max_tokens(),
  min_times(),
  size = 30
) %>%
  # Overwriting strange numbers for min_times and trees parameters
  mutate(min_times = c(rep(1:3, 10))) 

### NEURAL NET
grid_nnet <- 
  grid_regular(
    epochs(range = c(10, 1000)), # The number times that the learning algorithm will work through the entire training dataset
    hidden_units(range = c(1, 10)), # Intermediate layers between the input and output layer and process the data by applying complex non-linear functions to them
    penalty(range = c(0.0001, 0.01)), # Penalizes too complex solutions and makes the network less likely to overfit
    learn_rate(range = c(0.001, 0.1)), # The pace at which an algorithm updates or learns the values of a parameter estimate
    max_tokens(range = c(500, 2000)),
    min_times(range = c(1, 3)),
    levels = 5
  )

################################################ RUNNING MODELS ##################################################

plan("multisession", workers = 10)

### LASSO

lasso_tuned <- tune_model(mod = lasso_mod, grid = grid_lasso)

save(lasso_tuned, file = "./models/lasso.rda")

lasso_metrics <- lasso_tuned %>%
  collect_metrics() %>%
  arrange(desc(mean)) %>%
  mutate(model = "lasso")

saveRDS(lasso_metrics, file = "./metrics/lasso_metrics.rds")

### RIDGE

ridge_tuned <- tune_model(mod = ridge_mod, grid = grid_ridge)

save(ridge_tuned, file = "./models/ridge.rda")

ridge_metrics <- ridge_tuned %>%
  collect_metrics() %>%
  arrange(desc(mean)) %>%
  mutate(model = "ridge")

saveRDS(ridge_metrics, file = "./metrics/ridge_metrics.rds")

### ELASTIC NET

elasticnet_tuned <- tune_model(mod = elasticnet_mod, grid = grid_elasticnet)

save(elasticnet_tuned, file = "./models/elasticnet.rda")

elasticnet_metrics <- elasticnet_tuned %>%
  collect_metrics() %>%
  arrange(desc(mean)) %>%
  mutate(model = "elasticnet")

saveRDS(elasticnet_metrics, file = "./metrics/elasticnet_metrics.rds")

### RANDOM FOREST

rf_tuned <- tune_model(mod = rf_mod, grid = grid_rf)

save(rf_tuned, file = "./models/randomforest.rda")

rf_metrics <- rf_tuned %>%
  collect_metrics() %>%
  arrange(desc(mean)) %>%
  mutate(model = "randomforest")

saveRDS(rf_metrics, file = "./metrics/rf_metrics.rds")

### SVM 

svm_tuned <- tune_model(mod = svm_mod, grid = grid_svm)

save(svm_tuned, file = "./models/svm.rda")

svm_metrics <- svm_tuned %>%
  collect_metrics() %>%
  arrange(desc(mean)) %>%
  mutate(model = "svm")

saveRDS(svm_metrics, file = "./metrics/svm_metrics.rds")

### XGBOOST

xgboost_tuned <- tune_model(mod = xgboost_mod, grid = grid_xgboost)

save(xgboost_tuned, file = "./models/xgboost.rda")

xgboost_metrics <- xgboost_tuned %>%
  collect_metrics() %>%
  arrange(desc(mean)) %>%
  mutate(model = "xgboost")

saveRDS(xgboost_metrics, file = "./metrics/xgboost_metrics.rds")

### NEURAL NET

nnet_tuned <- tune_model(mod = nnet_mod, grid = grid_nnet)

save(nnet_tuned, file = "./models/nnet.rda")

nnet_metrics <- nnet_tuned %>%
  collect_metrics() %>%
  arrange(desc(mean)) %>%
  mutate(model = "neuralnetwork")

saveRDS(nnet_metrics, file = "./metrics/nnet_metrics.rds")

