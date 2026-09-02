

########################################
##### CLASSIFICATION SUB AGREEMENT #####
########################################

############################ 

# To tweak the python environment in conda, open Anaconda and:
# Type "conda activate bert-embeddings

############################

pacman::p_load(tidyverse, tidymodels, textrecipes, tidytext, text, broom, modeldata, 
               textdata, stopwords, pROC, fastTextR, future, reticulate)

textrpp_initialize(condaenv = "bert-embeddings")

transformer <- import("transformers")

#### Getting data ####

coded_text <- read_rds("./data/classification/coded_text_agreement.rds")

table(coded_text$merk)

remove_regex <- "[:punct:]|[:digit:]|og " # Removing punctuation and numbers

coded_text_agreement_sub <- coded_text %>%
  mutate(type = factor(type)) %>%
  filter(merk %in% c("main_flere_kodere_enig", "sub_flere_kodere_enig")) %>%
  #filter(!type %in% c("Apolitisk strategi")) %>% # Too few categories
  mutate(type = factor(type, levels = c("Ansvarliggjøring", "Informasjonsinnhenting", 
                                        "Personlig representasjon", "Partipolitisk representasjon"))) %>%
  mutate(text = str_squish(str_remove_all(text, "NA"))) %>%
  select(-merk) %>%
  ungroup()

coded_text_agreement_sub %>%
  group_by(type) %>% 
  count()

levels(coded_text_agreement_sub$type)

#### Training and test data ####

set.seed(221) 

split <- initial_split(coded_text_agreement_sub, 
                       prop = 0.8,
                       strata = type) 

train <- training(split)
test <- testing(split)

prop.table(table(train$type))
table(train$type)
100/98
# Bring the minority levels up to about 100 each

folds <- vfold_cv(train, 
                  strata = type, 
                  v = 5) 

no_stopwords <- stopwords(language = "no", source = "snowball")

saveRDS(train, file = "./fox_model_run/all_coders_agree_sub/train.rds")
saveRDS(folds, file = "./fox_model_run/all_coders_agree_sub/folds.rds")


#### Prepping data ####

## Embeddings: Glove

#glove6b <- embedding_glove6b(dimensions = 100)

glove6b <- read.delim("./data/embeddings/glove.6B.100d.txt", sep = " ", quote="", comment.char="",
                      header = FALSE, stringsAsFactors= F)

colnames(glove6b) <- c("token", str_c("d", 1:100))
glove6b <- glove6b %>%
  mutate(token = as.factor(token)) %>%
  as.tibble()

saveRDS(glove6b, file = "./fox_model_run/all_coders_agree_sub/glove.rds")
#glimpse(glove6b)

## Embeddings: Fasttext

fasttext_model <- ft_load("./data/embeddings/fasttext.bin")

fasttext <- ft_word_vectors(words = c(train %>%
                                        unnest_tokens(input = text, output = word, token = "words") %>% 
                                        pull(word)), 
                            model = fasttext_model) %>%
  data.frame() %>%
  rownames_to_column() %>%
  as.tibble() %>%
  .[1:300]

colnames(fasttext) <- c("token", str_c("d", 1:300))

#glimpse(fasttext)

saveRDS(fasttext, file = "./fox_model_run/all_coders_agree_sub/fasttext.rds")

## Embeddings: BERT

bertembed <- function(x){
  textEmbed(texts = x, 
            model = "./data/embeddings/216",
            layers = 10:12, # Trying with TWO layers to be cool
            aggregation_from_layers_to_tokens = "concatenate", 
            aggregation_from_tokens_to_texts = "mean")
}

norbert <- train %>%
  mutate(text = stringr::str_trunc(text, 512)) %>% # The model can handle mx 512 tokens...
  pull(text) %>%
  map(., bertembed) %>% # Has to map Bert to every text
  bind_rows() %>% # Binding rows of the final list
  select(tokens) %>% # There is one token object and one text object, choosing token
  unnest(cols = c(tokens)) %>% # Unnest
  unnest(cols = c(tokens)) %>% # Unnest again ._.
  filter(!tokens %in% c("[CLS]", "[SEP]")) %>% # Removing indicators for start and middle of sentences
  group_by(tokens) %>% # So... Since every single text is mapped, some words occur multuple times. What to do?
  summarise_at(dplyr::vars(-group_cols()), mean) %>% # This might be silly given that it obscures the text-specific context, but I take the mean
  mutate(tokens = str_remove_all(tokens, "#"))

colnames(norbert) <- c("token", str_c("d", 1:length(norbert)))

saveRDS(norbert, file = "./fox_model_run/all_coders_agree_sub/norbert.rds")


# scp -r . ec-solvebjo@fox.educloud.no:"/fp/homes01/u01/ec-solvebjo/cluster/projects/question_intent/all_coders_agree_sub/"

########## -------------> Run models on Fox supercomputer

# cd ./fox_model_run/all_coders_agree_sub
# scp -r ec-solvebjo@fox.educloud.no:"/fp/homes01/u01/ec-solvebjo/cluster/projects/question-intent/all_coders_agree_sub/metrics" .
# scp -r ec-solvebjo@fox.educloud.no:"/fp/homes01/u01/ec-solvebjo/cluster/projects/question-intent/all_coders_agree_sub/models" .

# load("models/lasso.rda")
# load("models/ridge.rda")
# load("models/elasticnet.rda")
# load("models/randomforest.rda")
# load("models/svm.rda")
# load("models/xgboost.rda")
# load("models/nnet.rda")

autoplot(lasso_tuned, metric = "roc_auc")
best_roc_auc_lasso <- select_best(lasso_tuned, metric = "roc_auc")


### Comparing best tuned models ###

setwd("C:/Users/solvebjo/UiO Dropbox/Solveig Bjørkholt/question_intent/fox_model_run/all_coders_agree_sub")

plotmodels <- function(data, metric){
  
  metric_chr <- as.character(metric)
  
  metrics %>%
    filter(.metric == metric) %>%
    select(model, mean, vectorization) %>%
    mutate(model = fct_relevel(model, c("lasso", "ridge", "elasticnet", "randomforest", "xgboost", "svm", "neuralnetwork"))) %>%
    mutate(mean = round(mean, 3)) %>%
    group_by(model, vectorization) %>%
    slice_max(mean) %>%
    unique() %>%
    ggplot(aes(model, mean, fill = vectorization)) + 
    geom_bar(stat = "identity", position = "dodge") + 
    geom_text(aes(label = mean), size = 2, position = position_dodge(width = 0.9), vjust = -1.5, hjust = 0) +
    labs(x = "", y = metric_chr) +
    theme_classic() +
    theme(legend.position = "bottom") +
    theme(legend.title=element_blank())
}

metrics_tfidf <- lapply(list.files("./metrics/tfidf/", full.names = TRUE), read_rds) %>%
  bind_rows() %>% mutate(vectorization = "TF-IDF")
metrics_glove <- lapply(list.files("./metrics/glove_embeddings/", full.names = TRUE), read_rds) %>%
  bind_rows() %>% mutate(vectorization = "Glove embeddings")
metrics_fasttext <- lapply(list.files("./metrics/fasttext_embeddings/", full.names = TRUE), read_rds) %>%
  bind_rows() %>% mutate(vectorization = "Fasttext embeddings")
metrics_norbert <- lapply(list.files("./metrics/norbert_embeddings/", full.names = TRUE), read_rds) %>%
  bind_rows() %>% mutate(vectorization = "NorBert embeddings")
metrics <- bind_rows(metrics_tfidf, metrics_glove, metrics_fasttext, metrics_norbert)

cowplot::plot_grid(plotmodels(data = metrics, metric = "roc_auc"),
                   plotmodels(data = metrics, metric = "accuracy"),
                   plotmodels(data = metrics, metric = "bal_accuracy"),
                   plotmodels(data = metrics, metric = "brier_class"),
                   plotmodels(data = metrics, metric = "f_meas"),
                   plotmodels(data = metrics, metric = "precision"),
                   plotmodels(data = metrics, metric = "recall"))



#### Performance on training set ####

# Place best model and finished tuned product here
best_mod <- rf_mod 
best_roc <- best_roc_auc_rf

wf <- workflow() %>%
  add_recipe(recipe) %>% 
  add_model(best_mod)

best_wf <- wf %>% 
  finalize_workflow(best_roc) 

contrl_preds <- control_resamples(save_pred = TRUE, save_workflow = TRUE)

resamples <- fit_resamples(
  best_wf,
  resamples = folds,
  control = contrl_preds
)

preds_df <- collect_predictions(resamples)
collect_metrics(resamples)

preds_df %>%
  mutate(correct = as.factor(ifelse(.pred_class == type, 1, 0))) %>%
  count(type, .pred_class, correct) %>%
  ggplot(aes(.pred_class, type, fill = n)) +
  geom_tile() + 
  geom_text(aes(label=n), color = "white")  +
  ggtitle("Training set confusion matrix") +
  labs(x = "Predictions", y = "Actual")


#### Performance on test set ####

final_fitted <- last_fit(best_wf, split) # Make a final object where we fit the model to the test data
collect_metrics(final_fitted) # Check how well the model did on the test data

final_fitted %>%
  select(.predictions) %>%
  unnest(cols = c(.predictions)) %>%
  mutate(correct = as.factor(ifelse(.pred_class == type, 1, 0))) %>%
  count(type, .pred_class, correct) %>%
  ggplot(aes(.pred_class, type, fill = n)) +
  geom_tile() + 
  geom_text(aes(label=n), color = "white") + 
  ggtitle("Test set confusion matrix") +
  labs(x = "Predictions", y = "Actual")
