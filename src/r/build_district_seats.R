#### SEATS PER ELECTORAL DISTRICT AND TERM ####
# Counts the regular (non-substitute) MPs elected from each electoral district in
# each parliamentary term, from the Storting API. This is the number of seats the
# district held in that term, levelling seats included: 165 in total up to the
# 2001-2005 term and 169 from 2005-2009.
#
# Like data/wpqs.csv, the output is a frozen source: the API is live, so do not
# regenerate it without reason.
#
# Output: data/mp/district_seats.csv -- period (as in data/mp/question_covariates.csv,
#   0 = 1993-97 ... 7 = 2021-25), period_id, county, seats

library(tidyverse)

PERIODS <- c("1993-97", "1997-2001", "2001-2005", "2005-2009",
             "2009-2013", "2013-2017", "2017-2021", "2021-2025")

regular_mps <- map_dfr(seq_along(PERIODS), \(i) {
  Sys.sleep(1)    # be polite to the API
  stortingscrape::get_parlperiod_mps(PERIODS[i], substitute = FALSE) |>
    as_tibble() |>
    transmute(period = i - 1L, period_id = PERIODS[i], mp_id, county = county_id)
})

district_seats <- count(regular_mps, period, period_id, county, name = "seats")
totals <- count(district_seats, period_id, wt = seats, name = "seats")
print(totals)
stopifnot(all(totals$seats == if_else(totals$period_id < "2005", 165L, 169L)),
          all(count(district_seats, period_id)$n == 19))
write_csv(district_seats, "data/mp/district_seats.csv")
