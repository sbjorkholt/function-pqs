
#### TRAIN/VALIDATION DATA CONSTRUCTION ####

library(tidyverse)
library(vroom)
library(janitor)
set.seed(400)

# 1: Coders agree on main category
# 2: Coders agree on main and sub category 

####################### Assembling data from RA coders ##############################

data1 <- vroom("./data/manual_coding/sample1/beatesba.csv")
data2 <- vroom("./data/manual_coding/sample2/ingrkjoh.csv")
data3 <- vroom("./data/manual_coding/sample3/sophiesk.csv")
data4_1 <- vroom("./data/manual_coding/sample4/beatesba.csv")
data4_2 <- vroom("./data/manual_coding/sample4/ingrkjoh.csv")
data4_3 <- vroom("./data/manual_coding/sample4/sophiesk.csv")

data <- bind_rows(data1, data2, data3, data4_1, data4_2, data4_3) %>%
  select(-`...1`, -sample) %>%
  filter(!(is.na(main) & is.na(sub))) %>% # Remove those rows that have no information on neither main nor sub variable
  rowid_to_column() # Rowid variable is used to keep track that we have the same rows now as when we end the procedure in the next step

rm(data1, data2, data3, data4_1, data4_2, data4_3)


####################### Getting correct ID ###############################

wqtext_dat <- read.csv("C:/Users/solvebjo/UiO Dropbox/Solveig Bjørkholt/question_intent/data/written_analysis.csv")

# Step-wise merging based on the first X characters of the text

data2 <- data %>%
  mutate(text = str_squish(text)) %>%
  mutate(text = gsub("NA$", "", text)) %>% # Remove instances where there's NA at the end of the text
  mutate(text = str_squish(str_replace_all(text, "Spørsmål fra [^:]+:", ""))) %>% # Remove text where there's "Spørsmål fra" and some party
  mutate(textstart = substr(text, 1, 200)) %>% # First, merge based on 200 initial characters
  select(-id) %>% # Remove all ID which is faulty
  left_join(wqtext_dat %>% # Merge on written_analysis dataset
              select(file_id, text) %>% 
              mutate(text = str_squish(text)) %>% # Ensure that there is no whitespace issues
              mutate(textstart = substr(text, 1, 200)) %>% # Make same string of 200 initial characters
              select(-text), # Remove old text column
            by = "textstart", # Merge based on the first characters in text column
            relationship = "many-to-many") %>% # Since the same text can come multiple times (multiple coders doing same text, or different labels on the same text), we need many-to-many relationship
  select(-textstart) %>% # Remove the textstart column
  distinct(file_id, coder, main, sub, text, .keep_all = TRUE) %>% # Last attempt at not bringing duplicates
  rename(id = file_id) # Naming the id-variable

# Same procedure with only the rows that did not merge on first attempt (differences in text when there's 200 initial characters), now reducing to 100 characters
data3 <- data2 %>%
  filter(is.na(id)) %>%
  mutate(textstart = substr(text, 1, 100)) %>%
  select(-id) %>%
  left_join(wqtext_dat %>%
              select(file_id, text) %>%
              mutate(text = str_squish(text)) %>%
              mutate(textstart = substr(text, 1, 100)) %>% 
              select(-text),
            by = "textstart",
            relationship = "many-to-many") %>%
  select(-textstart) %>%
  distinct(file_id, coder, main, sub, text, .keep_all = TRUE) %>% 
  rename(id = file_id) 

# Same prodecure, but now with 50 initial characters
data4 <- data3 %>%
  filter(is.na(id)) %>%
  mutate(textstart = substr(text, 1, 50)) %>%
  select(-id) %>%
  left_join(wqtext_dat %>%
              select(file_id, text) %>%
              mutate(text = str_squish(text)) %>%
              mutate(textstart = substr(text, 1, 50)) %>% 
              select(-text),
            by = "textstart",
            relationship = "many-to-many") %>%
  select(-textstart) %>%
  distinct(file_id, coder, main, sub, text, .keep_all = TRUE) %>%
  rename(id = file_id) 

data_merge <- bind_rows(data2, data3, data4) %>% # Merging, the duplicates now have missing on ID
  mutate(missing_count = is.na(id)) %>% # Count 1 (TRUE) for rows that have a missing value on ID
  arrange(missing_count) %>% # Arrange so that these come at the bottom
  distinct(rowid, .keep_all = TRUE) %>% # Keep only the same rows that were in the initial dataset. The top rows will be chosen.
  select(-missing_count) # Remove this count variable

data_merge <- data_merge %>% # The last IDs I correct manually
  mutate(
    id = case_when(
      rowid == 373 ~ "68538_SMY",
      rowid == 29 ~  "28426_SEBA",
      rowid == 119 ~ "55428_EBO",
      rowid == 158 ~ "74199_NAJ",
      rowid == 264 ~ "24775_BENH",
      rowid == 379 ~ "74199_NAJ",
      rowid == 449 ~ "74199_NAJ",
      rowid == 493 ~ "28426_SEBA",
      rowid == 766 ~ "67437_SHAR",
      rowid == 844 ~ "23826_RUI",
      rowid == 962 ~ "45417_HAKH",
      rowid == 976 ~ "46287_MORH",
      rowid == 1288 ~ "46287_MORH",
      TRUE ~ id)) 

data_merge %>%
  filter(is.na(id)) # Last check that there are no more missing IDs (i.e. 0 rows)
table(duplicated(data$rowid, data_merge$rowid)) # There should be no duplicated rowids (i.e. all FALSE)
nrow(data) == nrow(data_merge) # Should be the same number of rows (i.e. TRUE)

data_merge <- data_merge %>%
  select(-rowid) # Finally, remove rowid variable

####################### Find coding with agreement ###############################

same <- data_merge %>%
  separate_wider_delim(main, names_sep = c(""), delim = "//", too_few = "align_start") %>% # Splitting on instances where there are two main categories
  separate_wider_delim(sub, names_sep = c(""), delim = "//", too_few = "align_start") %>% # Splitting on instances where there are two or three sub categories
  gather(main1, main2, sub1, sub2, sub3,
          key = "category", value = "type") %>% # Make long table
  unite(coder_category, coder, category, sep = "_") %>% # Create coder-instance variable
  distinct(text, id, coder_category, .keep_all = TRUE) %>% # About 5 duplicates, remove them
  spread(coder_category, type) %>% # Make wide dataset
  mutate(
    main_same = ifelse( # If two coders agree on main category
      beatesba_main1 == ingrkjoh_main1 | beatesba_main1 == sophiesk_main1 | ingrkjoh_main1 == sophiesk_main1 |
        beatesba_main1 == ingrkjoh_main2 | beatesba_main1 == sophiesk_main2 | ingrkjoh_main1 == sophiesk_main2 |
        beatesba_main2 == ingrkjoh_main1 | beatesba_main2 == sophiesk_main1 | beatesba_main2 == ingrkjoh_main2 |
        beatesba_main2 == sophiesk_main2 | ingrkjoh_main2 == sophiesk_main2,
      1, 0
    ),
    sub_same = ifelse( # If one coder agrees on main category and another on sub category
      beatesba_sub1 == ingrkjoh_main1 | beatesba_sub1 == sophiesk_main1 | ingrkjoh_sub1 == beatesba_main1 |
        ingrkjoh_sub1 == sophiesk_main1 | sophiesk_sub1 == beatesba_main1 |
        beatesba_sub1 == ingrkjoh_main2 | beatesba_sub1 == sophiesk_main2 | ingrkjoh_sub1 == beatesba_main2 |
        ingrkjoh_sub1 == sophiesk_main2 | sophiesk_sub1 == beatesba_main2 |
        beatesba_sub2 == ingrkjoh_main1 | beatesba_sub2 == sophiesk_main1 | ingrkjoh_sub2 == beatesba_main1 |
        ingrkjoh_sub2 == sophiesk_main1 | sophiesk_sub2 == beatesba_main1 |
        beatesba_sub2 == ingrkjoh_main2 | beatesba_sub2 == sophiesk_main2 | ingrkjoh_sub2 == beatesba_main2 |
        ingrkjoh_sub2 == sophiesk_main2 | sophiesk_sub2 == beatesba_main2 |
        beatesba_sub3 == ingrkjoh_main1 | beatesba_sub3 == sophiesk_main1 | ingrkjoh_sub3 == beatesba_main1 |
        ingrkjoh_sub3 == sophiesk_main1 | sophiesk_sub3 == beatesba_main1 |
        beatesba_sub3 == ingrkjoh_main2 | beatesba_sub3 == sophiesk_main2 | ingrkjoh_sub3 == beatesba_main2 |
        ingrkjoh_sub3 == sophiesk_main2 | sophiesk_sub3 == beatesba_main2,
      1, 0
    )
  )

## 1: Coders agree on main category - picking the category with most agreement
main_agreement_texts <- same %>%
  filter(main_same == 1) %>%
  select(-ends_with(c("sub1", "sub2", "sub3", "same"))) %>%
  gather(beatesba_main1, beatesba_main2,
         ingrkjoh_main1, ingrkjoh_main2,
         sophiesk_main1, sophiesk_main2,
         key = "coder", value = "type") %>%
  drop_na(type) %>%
  group_by(id, text, type) %>%
  count(sort = TRUE) %>%
  filter(n > 1) %>%
  slice_max(n) %>%
  select(-n) %>%
  mutate(merk = "main_flere_kodere_enig") %>% 
  ungroup()

## 2: Coders agree on main or sub category - picking the category with most agreement
sub_agreement_text <- same %>%
  filter(main_same == 1 | sub_same == 1) %>%
  anti_join(main_agreement_texts, by = "text") %>%
  select(-ends_with(c("same"))) %>%
  gather(beatesba_main1, ingrkjoh_main1, sophiesk_main1,
         beatesba_main2, ingrkjoh_main2, sophiesk_main2,
         beatesba_sub1, beatesba_sub2, beatesba_sub3,
         ingrkjoh_sub1, ingrkjoh_sub2, ingrkjoh_sub3,
         sophiesk_sub1, sophiesk_sub2, sophiesk_sub3,
         key = "coder", value = "type") %>%
  drop_na(type) %>%
  group_by(id, text, type) %>% 
  count(sort = TRUE) %>%
  filter(n > 1) %>%
  slice_max(n) %>%
  select(-n) %>%
  mutate(merk = "sub_flere_kodere_enig") %>% 
  ungroup() %>%
  group_by(text) %>%
  add_count(sort = TRUE) %>%
  filter(n == 1) %>%
  select(-n)

## 3: Text was only coded by 1 coder - simply picking that (less certainty)
one_coded_text <- same %>%
  anti_join(main_agreement_texts, by = "text") %>%
  anti_join(sub_agreement_text, by = "text") %>%
  select(-ends_with(c("sub1", "sub2", "sub3", "same", "main2"))) %>%
  gather(beatesba_main1, ingrkjoh_main1, sophiesk_main1,
         key = "coder", value = "type") %>%
  drop_na(type) %>%
  group_by(id, text) %>% 
  add_count(sort = TRUE) %>%
  filter(n == 1) %>%
  ungroup() %>%
  select(-n, -coder) %>%
  mutate(merk = "kun_kodet_av_en") %>%
  ungroup()

## 4: Text was coded by multiple coders and they disagree with 50/50 ratio so it's impossible to choose one category (definitely uncertain)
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


####################### Merging coding from RA coders with coding from Solveig and Martin ###############################

coded_coders <- bind_rows(main_agreement_texts, sub_agreement_text, one_coded_text, disagree_coded_text) %>%
  mutate(type = ifelse(type == "Personlig representasjon", "persrep",
                       ifelse(type == "Ansvarliggjøring", "account",
                              ifelse(type == "Partipolitisk representasjon", "partyrep",
                                     ifelse(type == "Informasjonsinnhenting", "infogather",
                                            ifelse(type == "Apolitisk strategi", "obstruct", type)))))) %>%
  select(id, type, merk)

coded_solveig <- read_rds("./data/manual_coding/coded_partisan_campaign.rds") %>%
  mutate(id = paste0(id, "_", mp_id)) %>%
  select(id, text, partisan_campaigning) %>%
  mutate(id = as.factor(id)) %>%
  rename("type" = "partisan_campaigning") %>%
  mutate(type = "partyrep") %>%
  mutate(merk = "kodet_av_solveig") %>%
  select(id, type, merk)

coded_martin <- read.csv("./data/persrep_top.csv") %>%
  separate(persrep, into = c("main", "sub"), sep = "/") %>%
  mutate(main = str_squish(main),
         sub = str_squish(sub)) %>%
  gather(main, sub,
         key = "merk", value = "type") %>%
  filter(type != "") %>%
  mutate(merk = paste0(merk, "_", "kodet_av_martin")) %>%
  rename(id = file_id) %>%
  select(id, type, merk)

codedtrain <- bind_rows(coded_coders, coded_solveig, coded_martin) %>%
  filter(merk %in% c("main_flere_kodere_enig", "sub_flere_kodere_enig", "kun_kodet_av_en", "kodet_av_solveig", "main_kodet_av_martin", "sub_kodet_av_martin")) %>%
  distinct(id, type, .keep_all = TRUE) # Remove rows that have the same label, regardless of who they were coded by

duplicated(codedtrain$id) %>% table() # 21 duplicate IDs. They have different labels. Maybe its ok to just keep them if we're going to do multilabel anyway

saveRDS(codedtrain, file = "C:/Users/solvebjo/UiO Dropbox/Solveig Bjørkholt/question_intent/data/questions_coded.rds")
write_csv(codedtrain, file = "C:/Users/solvebjo/UiO Dropbox/Solveig Bjørkholt/question_intent/data/questions_coded.csv")

####################### Some descriptives on final dataset ###############################

codedtrain <- read_rds("./data/questions_coded.rds")

table(codedtrain$type)
table(codedtrain$merk)

tabledat <- codedtrain %>%
  mutate(Function = case_match(type,
                               "account" ~ "Accountability",
                               "obstruct" ~ "Obstruction",
                               "infogather" ~ "Information gathering",
                               "partyrep" ~ "Partisan campaigning",
                               "persrep" ~ "Personal representation")) %>%
  group_by(Function) %>% 
  count() %>%
  ungroup() 
data_with_totals <- tabledat %>%
  adorn_totals("row")
data_percent <- tabledat %>%
  adorn_totals("row") %>%
  adorn_percentages("col")
data_percent_formatted <- data_percent %>%
  adorn_pct_formatting()
combined_data <- data_with_totals %>%
  mutate(percentage = data_percent_formatted$n)
kableExtra::kable(combined_data %>% rename(N = n, Percentage = percentage)) %>%
  kableExtra::kable_styling("striped")

