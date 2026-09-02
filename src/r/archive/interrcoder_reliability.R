
#### INTERCODER RELIABILITY ####

library(tidyverse)
library(vroom)
library(tidycomm)
library(janitor)
library(kableExtra)

data1 <- vroom("./data/manual_coding/sample1/beatesba.csv")
data2 <- vroom("./data/manual_coding/sample2/ingrkjoh.csv")
data3 <- vroom("./data/manual_coding/sample3/sophiesk.csv")
data4_1 <- vroom("./data/manual_coding/sample4/beatesba.csv")
data4_2 <- vroom("./data/manual_coding/sample4/ingrkjoh.csv")
data4_3 <- vroom("./data/manual_coding/sample4/sophiesk.csv")

data <- bind_rows(data1, data2, data3, data4_1, data4_2, data4_3) %>%
  select(-`...1`, -sample)

#### GROUP 1 ####
group1 <- data %>%
  filter(coder %in% c("beatesba", "ingrkjoh")) %>%
  select(text, coder, main) %>%
  spread(coder, main) %>%
  drop_na(beatesba, ingrkjoh) %>%
  gather(beatesba, ingrkjoh,
         key = "coder", value = "main")

# group1 <- data %>%
#   filter(coder %in% c("beatesba", "ingrkjoh")) %>%
#   mutate(main = case_match(main,
#                            "Ansvarliggjøring" ~ "Oversight",
#                            "Informasjonsinnhenting" ~ "Oversight",
#                            "Personlig representasjon" ~ "Issue competition",
#                            "Partipolitisk representasjon" ~ "Issue competition",
#                            .default = NA)) %>%
#   select(text, coder, main) %>%
#   spread(coder, main) %>%
#   drop_na(beatesba, ingrkjoh) %>%
#   gather(beatesba, ingrkjoh,
#          key = "coder", value = "main")

icr_group1 <- group1 %>%
  test_icr(text, coder, main, 
           agreement = TRUE, holsti = TRUE, kripp_alpha = TRUE, cohens_kappa = TRUE, fleiss_kappa = TRUE, brennan_prediger = TRUE)

# group1 %>%
#   tabyl(coder, main) %>%
#   kable() %>%
#   kable_styling("striped")

confusion1 <- group1 %>% 
  mutate(main = str_remove_all(main, "\\/.*")) %>%
  spread(coder, main) %>%
  mutate(beatesba = factor(beatesba),
         ingrkjoh = factor(ingrkjoh)) %>%
  yardstick::conf_mat(truth = beatesba, ingrkjoh) 

names(dimnames(confusion1$table)) <- c("beatesba", "ingrkjoh")

confusion1 %>%
  autoplot(type = "heatmap")

ggsave("./plots/confusion1.png", height = 6, width = 12)

#### GROUP 2 ####

group2 <- data %>%
  filter(coder %in% c("beatesba", "sophiesk")) %>%
  select(text, coder, main) %>%
  spread(coder, main) %>%
  drop_na(beatesba, sophiesk) %>%
  gather(beatesba, sophiesk,
         key = "coder", value = "main")

# group2 <- data %>%
#   filter(coder %in% c("beatesba", "sophiesk")) %>%
  # mutate(main = case_match(main,
  #                          "Ansvarliggjøring" ~ "Oversight",
  #                          "Informasjonsinnhenting" ~ "Oversight",
  #                          "Personlig representasjon" ~ "Issue competition",
  #                          "Partipolitisk representasjon" ~ "Issue competition",
  #                          .default = NA)) %>%
#   select(text, coder, main) %>%
#   spread(coder, main) %>%
#   drop_na(beatesba, sophiesk) %>%
#   gather(beatesba, sophiesk,
#          key = "coder", value = "main")

  
icr_group2 <- group2 %>%
  test_icr(text, coder, main, 
           agreement = TRUE, holsti = TRUE, kripp_alpha = TRUE, cohens_kappa = TRUE, fleiss_kappa = TRUE, brennan_prediger = TRUE)

# group2 %>%
#   tabyl(coder, main) %>%
#   kable() %>%
#   kable_styling("striped") 

confusion2 <- group2 %>% 
  mutate(main = str_remove_all(main, "\\/.*")) %>%
  spread(coder, main) %>%
  mutate(beatesba = factor(beatesba),
         sophiesk = factor(sophiesk)) %>%
  yardstick::conf_mat(truth = beatesba, sophiesk) 

names(dimnames(confusion2$table)) <- c("beatesba", "sophiesk")

confusion2 %>%
  autoplot(type = "heatmap")

ggsave("./plots/confusion2.png", height = 6, width = 12)

#### GROUP 3 ####

group3 <- data %>%
  filter(coder %in% c("ingrkjoh", "sophiesk")) %>%
  select(text, coder, main) %>%
  spread(coder, main) %>%
  drop_na(ingrkjoh, sophiesk) %>%
  gather(ingrkjoh, sophiesk,
         key = "coder", value = "main")


# group3 <- data %>%
#   filter(coder %in% c("ingrkjoh", "sophiesk")) %>%
#   mutate(main = case_match(main,
#                            "Ansvarliggjøring" ~ "Oversight",
#                            "Informasjonsinnhenting" ~ "Oversight",
#                            "Personlig representasjon" ~ "Issue competition",
#                            "Partipolitisk representasjon" ~ "Issue competition",
#                            .default = NA)) %>%
#   select(text, coder, main) %>%
#   spread(coder, main) %>%
#   drop_na(ingrkjoh, sophiesk) %>%
#   gather(ingrkjoh, sophiesk,
#          key = "coder", value = "main")
  
icr_group3 <- group3 %>%
  test_icr(text, coder, main, 
           agreement = TRUE, holsti = TRUE, kripp_alpha = TRUE, cohens_kappa = TRUE, fleiss_kappa = TRUE, brennan_prediger = TRUE)

# group3 %>%
#   tabyl(coder, main) %>%
#   kable() %>%
#   kable_styling("striped") 

confusion3 <- group3 %>% 
  mutate(main = str_remove_all(main, "\\/.*")) %>%
  filter(main != "Apolitisk strategi") %>%
  spread(coder, main) %>%
  mutate(ingrkjoh = factor(ingrkjoh),
         sophiesk = factor(sophiesk)) %>%
  yardstick::conf_mat(truth = ingrkjoh, sophiesk) 

names(dimnames(confusion3$table)) <- c("ingrkjoh", "sophiesk")

confusion3 %>%
  autoplot(type = "heatmap")

ggsave("./plots/confusion3.png", height = 6, width = 12)

#### GROUP 4 ####

group4 <- data %>%
  select(text, coder, main) %>%
  spread(coder, main) %>%
  drop_na(ingrkjoh, sophiesk, beatesba) %>%
  gather(ingrkjoh, sophiesk, beatesba,
         key = "coder", value = "main")


# group4 <- data %>%
#   select(text, coder, main) %>%
#   mutate(main = case_match(main,
#                            "Ansvarliggjøring" ~ "Oversight",
#                            "Informasjonsinnhenting" ~ "Oversight",
#                            "Personlig representasjon" ~ "Issue competition",
#                            "Partipolitisk representasjon" ~ "Issue competition",
#                            .default = NA)) %>%
#   spread(coder, main) %>%
#   drop_na(ingrkjoh, sophiesk, beatesba) %>%
#   gather(ingrkjoh, sophiesk, beatesba,
#          key = "coder", value = "main")

icr_group4 <- group4 %>%
  test_icr(text, coder, main, 
           agreement = TRUE, holsti = TRUE, kripp_alpha = TRUE, fleiss_kappa = TRUE, brennan_prediger = TRUE)

# group4 %>%
#   tabyl(coder, main) %>%
#   kable() %>%
#   kable_styling("striped") 


#### INTERCODER RELIABILITY ####

bind_rows(icr_group1, icr_group2, icr_group3, icr_group4) %>%
  mutate(group = c("beatesba-ingrkjoh", 
                   "beatesba-sophiesk",
                   "ingrkjoh-sophiesk",
                   "beatesba-ingrkjoh-sophiesk")) %>%
  mutate_at(vars(Agreement, Holstis_CR, Krippendorffs_Alpha, Cohens_Kappa, Fleiss_Kappa, Brennan_Predigers_Kappa), round, 2) %>%
  kableExtra::kable() %>%
  kableExtra::kable_styling("striped")

overlaps <- bind_rows(group1, group2, group3, group4) %>%
  distinct(text, coder, .keep_all = TRUE) %>%
  spread(coder, main) %>%
  mutate(three_same = ifelse(beatesba == ingrkjoh & sophiesk == ingrkjoh & beatesba == sophiesk, 1, 0),
         two_same = ifelse(beatesba == ingrkjoh | sophiesk == ingrkjoh | sophiesk == beatesba, 1, 0)) 

# overlaps %>%
#   gather(beatesba, ingrkjoh, sophiesk,
#          key = "coder", value = "main") %>%
#   filter(main %in% c("Informasjonsinnhenting", "Ansvarliggjøring"),
#          two_same == 0) %>%
#   select(text, main, coder) %>%
#   spread(main, coder) %>%
#   unique() %>%
#   kable() %>%
#   kable_styling()


  