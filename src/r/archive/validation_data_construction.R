
#### VALIDATION DATA CONSTRUCTION ####

library(tidyverse)
library(vroom)

# 1: Coders agree on main category
# 2: Coders agree on main and sub category 

## Assembling data
data1 <- vroom("./data/manual_coding/sample1/beatesba.csv")
data2 <- vroom("./data/manual_coding/sample2/ingrkjoh.csv")
data3 <- vroom("./data/manual_coding/sample3/sophiesk.csv")
data4_1 <- vroom("./data/manual_coding/sample4/beatesba.csv")
data4_2 <- vroom("./data/manual_coding/sample4/ingrkjoh.csv")
data4_3 <- vroom("./data/manual_coding/sample4/sophiesk.csv")

data <- bind_rows(data1, data2, data3, data4_1, data4_2, data4_3) %>%
  select(-`...1`, -sample)

## Finding the codings that had either agreement on main category, or agreement on main and sub category
## Making binary variable to filter these out

same <- data %>%
  select(-id) %>%
  separate_wider_delim(main, names_sep = c(""), delim = "//", too_few = "align_start") %>%
  separate_wider_delim(sub, names_sep = c(""), delim = "//", too_few = "align_start") %>%
  gather(main1, main2, sub1, sub2, sub3,
          key = "category", value = "type") %>%
  unite(coder_category, coder, category, sep = "_") %>%
  distinct(text, coder_category, .keep_all = TRUE) %>%
  spread(coder_category, type) %>%
  mutate(main_same = ifelse(beatesba_main1 == ingrkjoh_main1 | sophiesk_main1 == ingrkjoh_main1 | beatesba_main1 == sophiesk_main1 | # main1 == main1
                              beatesba_main2 == ingrkjoh_main1 | sophiesk_main2 == ingrkjoh_main1 | beatesba_main2 == ingrkjoh_main1 | # main2 == main1
                              ingrkjoh_main2 == beatesba_main1 | ingrkjoh_main2 == sophiesk_main1 | ingrkjoh_main2 == beatesba_main1 | # main2 == main1
                              beatesba_main2 == ingrkjoh_main2 | sophiesk_main2 == ingrkjoh_main2 | beatesba_main2 == ingrkjoh_main2, # main2 == main2
                            1, 0),
         sub_same = ifelse(beatesba_sub1 == ingrkjoh_main1 | sophiesk_sub1 == ingrkjoh_main1 | beatesba_sub1 == sophiesk_main1 | # sub1 == main1
                             ingrkjoh_sub1 == beatesba_main1 | ingrkjoh_sub1 == sophiesk_main1 | sophiesk_sub1 == beatesba_main1 | # sub1 == main1
                             beatesba_sub2 == ingrkjoh_main1 | sophiesk_sub2 == ingrkjoh_main1 | beatesba_sub2 == sophiesk_main1 | # sub2 == main1
                             ingrkjoh_sub2 == beatesba_main1 | ingrkjoh_sub2 == sophiesk_main1 | sophiesk_sub2 == beatesba_main1 | # sub2 == main1
                             beatesba_sub3 == ingrkjoh_main1 | sophiesk_sub3 == ingrkjoh_main1 | beatesba_sub3 == sophiesk_main2 | # sub3 == main1
                             ingrkjoh_sub3 == beatesba_main1 | ingrkjoh_sub3 == sophiesk_main1 | sophiesk_sub3 == beatesba_main2 | # sub3 == main1
                             beatesba_sub1 == ingrkjoh_main2 | sophiesk_sub1 == ingrkjoh_main2 | beatesba_sub1 == sophiesk_main1 | # sub1 == main2
                             ingrkjoh_sub1 == beatesba_main2 | ingrkjoh_sub1 == sophiesk_main2 | sophiesk_sub1 == beatesba_main1 | # sub1 == main2
                             beatesba_sub2 == ingrkjoh_main2 | sophiesk_sub2 == ingrkjoh_main2 | beatesba_sub2 == sophiesk_main1 | # sub2 == main2
                             ingrkjoh_sub2 == beatesba_main2 | ingrkjoh_sub2 == sophiesk_main2 | sophiesk_sub2 == beatesba_main1 | # sub2 == main2
                             beatesba_sub3 == ingrkjoh_main2 | sophiesk_sub3 == ingrkjoh_main2 | beatesba_sub3 == sophiesk_main2 | # sub3 == main2
                             ingrkjoh_sub3 == beatesba_main2 | ingrkjoh_sub3 == sophiesk_main2 | sophiesk_sub3 == beatesba_main2, # sub3 == main2
                           1, 0))

## Finding the class given to the text that coders agree on.
## Picking the category that most coders agree on.

## 1: Coders agree on main category - picking the category with most agreement
main_agreement_texts <- same %>%
  filter(main_same == 1) %>%
  select(-ends_with(c("sub1", "sub2", "sub3", "same"))) %>%
  gather(beatesba_main1, beatesba_main2,
         ingrkjoh_main1, ingrkjoh_main2,
         sophiesk_main1, sophiesk_main2,
         key = "coder", value = "type") %>%
  drop_na(type) %>%
  group_by(text, type) %>%
  count(sort = TRUE) %>%
  filter(n > 1) %>%
  slice_max(n) %>%
  select(-n) %>%
  mutate(merk = "main_flere_kodere_enig") 

## 2: Coders agree on main or sub category - picking the category with most agreement
sub_agreement_text <- same %>%
  filter(main_same == 1 | sub_same == 1) %>%
  anti_join(max_vote_texts, by = "text") %>%
  select(-ends_with(c("same"))) %>%
  gather(beatesba_main1, ingrkjoh_main1, sophiesk_main1,
         beatesba_main2, ingrkjoh_main2, sophiesk_main2,
         beatesba_sub1, beatesba_sub2, beatesba_sub3,
         ingrkjoh_sub1, ingrkjoh_sub2, ingrkjoh_sub3,
         sophiesk_sub1, sophiesk_sub2, sophiesk_sub3,
         key = "coder", value = "type") %>%
  drop_na(type) %>%
  group_by(text, type) %>% 
  count(sort = TRUE) %>%
  filter(n > 1) %>%
  slice_max(n) %>%
  select(-n) %>%
  mutate(merk = "sub_flere_kodere_enig") %>% 
  group_by(text) %>% 
  add_count(sort = TRUE) %>%
  filter(n == 1) %>%
  select(-n)

## 3: Text was only coded by 1 coder - simply picking that (less certainty in this coding)
one_coded_text <- same %>%
  anti_join(main_agreement_texts, by = "text") %>%
  anti_join(sub_agreement_text, by = "text") %>%
  select(-ends_with(c("sub1", "sub2", "sub3", "same", "main2"))) %>%
  gather(beatesba_main1, ingrkjoh_main1, sophiesk_main1,
         key = "coder", value = "type") %>%
  drop_na(type) %>%
  group_by(text) %>% 
  add_count(sort = TRUE) %>%
  filter(n == 1) %>%
  ungroup() %>%
  select(-n, -coder) %>%
  mutate(merk = "kun_kodet_av_en")

## 4: Text was coded by multiple coders and they disagree with 50/50 ratio so it's impossible to choose one category (definately uncertain, leaving it out for now)
disagree_coded_text <- same %>%
  anti_join(main_agreement_texts, by = "text") %>%
  anti_join(sub_agreement_text, by = "text") %>%
  anti_join(one_coded_text, by = "text") %>%
  select(-ends_with(c("sub1", "sub2", "sub3", "same", "main2"))) %>%
  gather(beatesba_main1, ingrkjoh_main1, sophiesk_main1,
         key = "coder", value = "type") %>%
  drop_na(type) %>%
  select(-coder) %>%
  mutate(merk = "uenighet_mellom_koderne") #%>%
 # distinct(text, .keep_all = TRUE) Could use this to pick a random category.


coded_text_agrement <- bind_rows(main_agreement_texts, sub_agreement_text, one_coded_text) %>% #disagree_coded_text) %>%
  distinct(text, .keep_all = TRUE)

saveRDS(coded_text_agrement, file = "./data/classification/coded_text_agreement.rds")
