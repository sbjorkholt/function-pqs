rm(list = ls())

library(tidyverse)
library(fixest)
library(texreg)

# 0 = Personlig representasjon
# 1 = Ansvarliggjøring
# 2 = Informasjonshenting
# 3 = Partipolitisk representasjon
# 4 = Obstruksjon


prop <- read_csv("data/binary/binarypreds.csv")


prop_clean <- prop |> 
  select(file_name,
         persrep = personligrep_pred,
         account = ansvarlig_pred,
         informa = informasjon_pred,
         partrep = partipol_pred) |> 
  mutate(across(persrep:partrep, as.numeric),
         wq_id = str_extract(file_name, "[0-9]+"),
         mp_id = str_extract(file_name, "[A-ZÆØÅ]+")) |> 
  select(wq_id, mp_id, persrep:partrep)


wq_base <- read_csv("./data/written_analysis.csv", show_col_types = FALSE)

wq_base$mp_id[which(is.na(wq_base$mp_id))] <- "NA"

wq <- wq_base |> 
  select(wq_id = id, mp_id, sent_date, q_from_party,
         q_gender, a_gender, age, mp_minister_relation,
         parl_period) |> 
  mutate(wq_id = as.character(wq_id),
         q_from_party = ifelse(q_from_party == "SP", "Sp", q_from_party)) |> 
  left_join(prop_clean, by = c("wq_id", "mp_id")) |> 
  filter(parl_period != "2021-2025" &
           q_from_party %in% c("V", "KrF", "SV", "H", "Sp", "A", "FrP"))

wq <- wq |> 
  mutate(next_election = case_match(parl_period,
                                    "1997-2001" ~ as.Date("2001-09-10"),
                                    "2001-2005" ~ as.Date("2005-09-12"),
                                    "2005-2009" ~ as.Date("2009-09-14"),
                                    "2009-2013" ~ as.Date("2013-09-09"),
                                    "2013-2017" ~ as.Date("2017-09-11"),
                                    "2017-2021" ~ as.Date("2021-09-13")),
         next_mun_election = case_match(parl_period,
                                        "1997-2001" ~ as.Date("1999-09-12"),
                                        "2001-2005" ~ as.Date("2003-09-15"),
                                        "2005-2009" ~ as.Date("2007-09-10"),
                                        "2009-2013" ~ as.Date("2011-09-12"),
                                        "2013-2017" ~ as.Date("2015-09-14"),
                                        "2017-2021" ~ as.Date("2019-09-09")))


wq$days_to_election <- as.numeric(as.Date(wq$next_election) - as.Date(wq$sent_date))
wq$days_to_election <- ifelse(wq$days_to_election < 1, NA, wq$days_to_election)

wq$days_to_mun_election <- as.numeric(as.Date(wq$next_mun_election) - as.Date(wq$sent_date))



wq |> 
  select(wq_id, days_to_election, days_to_mun_election, persrep:partrep) |> 
  pivot_longer(persrep:partrep) |> 
  ggplot(aes(x = days_to_mun_election, y = value)) +
  geom_smooth() +
  scale_x_reverse() + 
  facet_wrap(~ name, scales = "free_y")


wq$nat_election <- ifelse(wq$days_to_election < 60, "soon", "far")
wq$mun_election <- ifelse(wq$days_to_mun_election < 60 & wq$days_to_mun_election >= 0, "soon", "far")

wq$mp_minister_relation <- factor(wq$mp_minister_relation,
                                  levels = c("opposition", "coalition partner",
                                             "same party"))
library(splines)

account_reg <- feglm(
  account ~ mp_minister_relation + nat_election + mun_election + q_gender + a_gender + age | q_from_party + parl_period,
  data = wq,
  cluster = c("q_from_party", "parl_period"),
  family = "quasibinomial"
)

informa_reg <- feglm(
  informa ~ mp_minister_relation + nat_election + mun_election + q_gender + a_gender + age | q_from_party + parl_period,
  data = wq,
  cluster = c("q_from_party", "parl_period"),
  family = "quasibinomial"
)

partrep_reg <- feglm(
  partrep ~ mp_minister_relation + nat_election + mun_election + q_gender + a_gender + age | q_from_party + parl_period,
  data = wq,
  cluster = c("q_from_party", "parl_period"),
  family = "quasibinomial"
)


persrep_reg <- feglm(
  persrep ~ mp_minister_relation + nat_election + mun_election + q_gender + a_gender + age | q_from_party + parl_period,
  data = wq,
  cluster = c("q_from_party", "parl_period"),
  family = "quasibinomial"
)

# wq$persrep_bin <- ifelse(wq$persrep > .5, 1, 0)

# persrep_reg <- glm(
#   persrep_bin ~ test + q_from_party + parl_period,
#   data = wq,
#   # cluster = c("q_from_party", "parl_period"),
#   family = "binomial"
# )


screenreg(list(account_reg,
               informa_reg,
               partrep_reg,
               persrep_reg))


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
               file = "tables/tmp_regs_gu.tex",
               label = "tab-reg_gu",
               caption = "Fractional logit regressions with the different WPQ functions as the 
                          dependent variables. Coefficients are given in logits, with standard 
                          errors -- clustered on parliamentary period and questioner party -- 
                          in parentheses",
               # omit.coef = "q_from_party|period|mp_id",
               custom.coef.names = c("Coal. partner", "Same Party", 
                                     "National (close)", "Local (close)", 
                                     "Questioner gender (male)", "Minister gender (male)", "Age"),
               groups = list("\\textbf{\\textit{MP-Minister relation}}"  = c(1:2),
                             "\\textbf{\\textit{Election proximity}}" = c(3:4),
                             "\\textbf{\\textit{MP characteristics}}"  = c(5:7)),
               custom.model.names = c("\\textbf{Accountability}",
                                      #\\textbf{ "Apolitical",
                                      "\\textbf{Info gathering}",
                                      "\\textbf{Party rep.}",
                                      "\\textbf{Personal rep.}"))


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
         coal_partn = ifelse(mp_minister_relation == "coalition partner", 1, 0),
         q_gender = ifelse(q_gender == "kvinne", 0, 1),
         a_gender = ifelse(a_gender == "kvinne", 0, 1)) |> 
  select(c("account", "informa", "partrep", "persrep", 
           "opposition", "same_party", "coal_partn",
           "q_gender", "a_gender", "age")) |> 
  data.frame() |> 
  vtable::sumtable(out = "latex",
                   anchor = "tbl-descstats",
                   labels = c("Accountability", "Information gathering",
                              "Party representation", "Personal representation",
                              "Opposition", "Same party", "Coalition partner",
                              "Questioner gender (male)", "Minister gender (male)",
                              "Age"),
                   file = "tables/sumtab.tex", 
                   digits = 2)


wq |> 
  pivot_longer(persrep:partrep) |> 
  select(sent_date, name, value) |> 
  mutate(sent_month = format(sent_date, "%m")) |> 
  count(sent_month)
  ggplot()
  # ggplot(aes(x = format(sent_date, "%m"), y = value, color = name)) +
  geom_()
  geom_smooth(se = FALSE) +
  geom_vline(xintercept = as.Date(c("2001-09-10", "2005-09-12", "2009-09-14", "2013-09-09", "2017-09-11", "2021-09-13")), 
             linetype = "dashed", alpha = .1) +
  theme_classic()
  

# Persrep
100 * (128 / (c(128, 269, 380, 22, 6) |> sum()))

# Account
100 * (269 / (c(128, 269, 380, 22, 6) |> sum()))

# Infog
100 * (380 / (c(128, 269, 380, 22, 6) |> sum()))

# Party c.
100 * (22 / (c(128, 269, 380, 22, 6) |> sum()))

# Obstruct
100 * (6 / (c(128, 269, 380, 22, 6) |> sum()))

