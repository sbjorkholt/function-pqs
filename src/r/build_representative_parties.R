#### PARTY OF EVERY REPRESENTATIVE, BY PARLIAMENTARY PERIOD ####
# Fetches the official representative list for each parliamentary period, deputies
# included, so that a person's party can be looked up for any period. The coalition
# analysis uses it to find the party of the minister a question was addressed to:
# most ministers sit in the Storting at some point, but many never ask a written
# question themselves, so the corpus alone covers only about three in four of them.
#
# Output: data/mp/representatives_by_period.csv  (mp_id, period_id, party_id, full_name)
#
# Like wpqs.csv this is a frozen source. The API is live, so re-fetching can change
# the file; regenerate it only on purpose. Two traps: periods ending before 2000 use a
# two-digit end year ("1993-97"), and Nikolai Astrup's mp_id is the literal string
# "NA", so the file is written and must be read with na = "".

library(tidyverse)
library(stortingscrape)

PERIODS <- c("1993-97", "1997-2001", "2001-2005", "2005-2009", "2009-2013",
             "2013-2017", "2017-2021", "2021-2025", "2025-2029")

cat("fetching representative lists for", length(PERIODS), "periods...\n")
representatives <- map(PERIODS, \(p) {
  get_parlperiod_mps(p, substitute = TRUE, good_manners = 2) |>
    transmute(mp_id, period_id, party_id, full_name = paste(firstname, lastname))
}) |> bind_rows() |> distinct(mp_id, period_id, party_id, .keep_all = TRUE)

stopifnot(!anyNA(representatives$mp_id), !anyNA(representatives$party_id))
cat("representative-period rows:", nrow(representatives),
    "| distinct people:", n_distinct(representatives$mp_id), "\n")

write_csv(representatives, "data/mp/representatives_by_period.csv", na = "")
