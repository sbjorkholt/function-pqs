library(tidyverse)
library(fixest)
library(texreg)

# 0 = Personlig representasjon
# 1 = Ansvarliggjøring
# 2 = Informasjonshenting
# 3 = Partipolitisk representasjon
# 4 = Obstruksjon


prop <- read_csv("proportions_unique.csv")


prop_clean <- prop |> 
  mutate(probability = str_trim(str_remove_all(probability, "\\[|\\]"))) |> 
  separate_wider_delim(probability, regex("\\s+"), 
                       names = c("persrep", "account",
                                 "informa", "partrep",
                                 "apolstr")) |> 
  mutate(across(persrep:apolstr, as.numeric),
         wq_id = str_extract(file_name, "[0-9]+"),
         mp_id = str_extract(file_name, "[A-ZÆØÅ]+")) |> 
  select(wq_id, mp_id, persrep:apolstr)


wq_base <- read_csv("../question_sentiment/data/written_analysis.csv")

wq_base$mp_id[which(is.na(wq_base$mp_id))] <- "NA"

wq <- wq_base |> 
  select(wq_id = id, mp_id, sent_date, q_from_party,
         q_gender, a_gender, mp_minister_relation,
         parl_period) |> 
  mutate(wq_id = as.character(wq_id)) |> 
  left_join(prop_clean, by = c("wq_id", "mp_id")) |> 
  filter(parl_period != "2021-2025")

wq$mp_minister_relation <- factor(wq$mp_minister_relation,
                                  levels = c("opposition", "coalition partner",
                                             "same party"))



account_reg <- feols(
  account * 100 ~ mp_minister_relation | q_from_party + parl_period + mp_id,
  data = wq,
  cluster = c("q_from_party", "parl_period")
)

informa_reg <- feols(
  informa * 100 ~ mp_minister_relation | q_from_party + parl_period + mp_id,
  data = wq,
  cluster = c("q_from_party", "parl_period")
)

partrep_reg <- feols(
  partrep * 100 ~ mp_minister_relation | q_from_party + parl_period + mp_id,
  data = wq,
  cluster = c("q_from_party", "parl_period")
)

persrep_reg <- feols(
  persrep * 100 ~ mp_minister_relation | q_from_party + parl_period + mp_id,
  data = wq,
  cluster = c("q_from_party", "parl_period")
)

account_reg_extract <- extract(
  account_reg,
  include.nobs = TRUE,
  include.groups = TRUE,
  include.rsquared = TRUE,
  include.adjrs = TRUE,
  include.proj.stats = FALSE,
  include.deviance = FALSE,
  include.loglik = FALSE,
  include.pseudors = FALSE
)

informa_reg_extract <- extract(
  informa_reg,
  include.nobs = TRUE,
  include.groups = TRUE,
  include.rsquared = TRUE,
  include.adjrs = TRUE,
  include.proj.stats = FALSE,
  include.deviance = FALSE,
  include.loglik = FALSE,
  include.pseudors = FALSE
)

partrep_reg_extract <- extract(
  partrep_reg,
  include.nobs = TRUE,
  include.groups = TRUE,
  include.rsquared = TRUE,
  include.adjrs = TRUE,
  include.proj.stats = FALSE,
  include.deviance = FALSE,
  include.loglik = FALSE,
  include.pseudors = FALSE
)

persrep_reg_extract <- extract(
  persrep_reg,
  include.nobs = TRUE,
  include.groups = TRUE,
  include.rsquared = TRUE,
  include.adjrs = TRUE,
  include.proj.stats = FALSE,
  include.deviance = FALSE,
  include.loglik   = FALSE,
  include.pseudors = FALSE
)



texreg::texreg(list(account_reg_extract,
                    informa_reg_extract,
                    partrep_reg_extract,
                    persrep_reg_extract),
               file = "tables/tmp_regs_nopsa.tex",
               label = "tab-reg_nopsa",
               caption = "Linear regression with different question intents as the dependent variable.",
               # omit.coef = "q_from_party|period|mp_id",
               custom.coef.names = c("Coal. partner", "Same Party"),
               custom.gof.rows = list(`Mean FE` = as.character(round(c(mean(account_reg$sumFE, na.rm = T),
                                                                       mean(informa_reg$sumFE, na.rm = T),
                                                                       mean(partrep_reg$sumFE, na.rm = T),
                                                                       mean(persrep_reg$sumFE, na.rm = T)), 2))),
               custom.model.names = c("Accountability",
                                      # "Apolitical",
                                      "Info gathering",
                                      "Party rep.",
                                      "Personal rep."))


wq |> 
  pivot_longer(persrep:partrep) |> 
  select(category = name, value) |> 
  mutate(category = factor(category, labels = c("Accountability", "Information gathering",
                                                "Party representation", "Personal representation"))) |> 
  ggplot(aes(x = value, fill = category)) +
  geom_density() +
  facet_wrap(~ category, scale = "free_y") +
  theme_classic() +
  labs(x = "Proportions", y = "Frequency") +
  scale_fill_manual(values = viridis::cividis(n = 4)) +
  theme(legend.position = "none")
ggsave("plots/tmp_class_distribution.pdf")


wq |> 
  mutate(opposition = ifelse(mp_minister_relation == "opposition", 1, 0),
         same_party = ifelse(mp_minister_relation == "same party", 1, 0),
         coal_partn = ifelse(mp_minister_relation == "coalition partner", 1, 0)) |> 
  select(c("account", "informa", "partrep", "persrep", 
           "opposition", "same_party", "coal_partn")) |> 
  data.frame() |> 
  vtable::sumtable(out = "latex",
                   anchor = "tbl-descstats",
                   labels = c("Accountability", "Information gathering",
                              "Party representation", "Personal representation",
                              "Opposition", "Same party", "Coalition partner"),
                   file = "tables/sumtab.tex", 
                   digits = 2)