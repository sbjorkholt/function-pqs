
### FASTTEXT MODEL RUN ###

pacman::p_load(tidyverse, stringr, fastTextR)

train <- readRDS("train.rds")

train_labels <- train %>% mutate(label = paste0("__label__", type)) %>% pull()
train_texts <- train %>% mutate(text = str_to_lower(text)) %>% pull()
train_to_write <- paste(train_labels, train_texts)

train_tmp_file_txt <- tempfile()
writeLines(text = train_to_write, con = train_tmp_file_txt)

ft <- ft_train(train_tmp_file_txt, method = "supervised")

train_pred <- ft_predict(ft, newdata = train_to_write, K = 1L)

labels <- train %>%
  rowid_to_column(var = "id") %>%
  inner_join(train_pred, by = "id") %>%
  mutate(label = str_replace_all(label, "__label__", " "),
         label = str_squish(label)) %>%
  rename(human_coded = type,
         text = text,
         machine_coded = label) %>%
  select(id, text, human_coded, machine_coded, prob) %>%
  mutate(machine_coded = as.factor(machine_coded))

yardstick::accuracy_vec(labels$machine_coded, truth = labels$human_coded)

labels %>%
  select(human_coded, machine_coded) %>%
  mutate(correct = ifelse(human_coded == machine_coded, "correct", "wrong")) %>%
  group_by(correct) %>%
  count() %>%
  spread(correct, n) %>%
  mutate(accuracy = correct/(wrong+correct),
         )

test_labels <- test %>% mutate(label = paste0("__label__", type)) %>% pull()
test_texts <- test %>% mutate(text = str_to_lower(text)) %>% pull()
test_to_write <- paste(test_labels, test_texts)

test_pred <- ft_predict(ft, newdata = test_to_write, K = 1L)

labels <- test %>%
  rowid_to_column(var = "id") %>%
  inner_join(test_pred, by = "id") %>%
  mutate(label = str_replace_all(label, "__label__", " "),
         label = str_squish(label)) %>%
  rename(human_coded = type,
         text = text,
         machine_coded = label) %>%
  select(id, text, human_coded, machine_coded, prob)

labels
