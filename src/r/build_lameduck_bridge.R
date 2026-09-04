#### NAME -> MP_ID BRIDGE FOR THE FIVA & NEDREGÅRD LAME-DUCK DATA ####
# Fiva & Nedregård (2023) key their nomination data on `rep_name` and publish no
# MP identifier, so it cannot be joined to the Storting API's `mp_id` (which is what
# the WPQ corpus uses) without reconstructing the link from names.
#
# This fetches the official representative list for each parliamentary period and
# matches on a normalised "firstname lastname", within period. Normalisation drops
# single-letter middle initials ("Abid Q Raja" -> "abid raja"), which is the main
# systematic difference between the two sources.
#
# Output: data/lameduck/mp_name_bridge.csv  (rep_name, election, mp_id, match_type)

library(tidyverse)
library(stortingscrape)

# Periods ending before 2000 use a two-digit end year in the API ("1993-97");
# later ones use four ("1997-2001"). Passing the four-digit form for the early
# period returns HTTP 400.
PERIODS <- c("1993-97","1997-2001","2001-2005","2005-2009",
             "2009-2013","2013-2017","2017-2021","2021-2025")

# Fiva spells middle names out in full ("Audun Bjørlo Lysbakken") where the API
# carries only first and last ("Audun Lysbakken"), so the key is first token plus
# last token, after dropping initials and folding accents (André -> Andre). The
# Norwegian æ/ø/å are left alone since they are distinct letters, not accents.
normalise_name <- function(x) {
  x |> str_to_lower() |>
    str_replace_all("[.\u2010-\u2015-]", " ") |>   # hyphens: Fiva writes "Tybring Gjedde",
                                                    # the API "Tybring-Gjedde"
    stringi::stri_trans_general("Latin-ASCII; [æøå] Any-Null") |>
    str_squish() |> str_split(" ") |>
    map_chr(\(tok) {
      tok <- tok[nchar(tok) > 1]
      if (length(tok) < 2) paste(tok, collapse = " ") else paste(tok[1], tok[length(tok)])
    })
}

cat("fetching representative lists for", length(PERIODS), "periods...\n")
mps <- map(PERIODS, \(p) {
  get_parlperiod_mps(p, substitute = TRUE, good_manners = 2) |>
    transmute(mp_id, period_id, party_id, county_id,
              full_name = paste(firstname, lastname))
}) |> bind_rows() |> distinct()
cat("representative-period rows:", nrow(mps), " distinct mp_id:", n_distinct(mps$mp_id), "\n")

mps <- mps |> mutate(name_key = normalise_name(full_name),
                     election = as.integer(str_sub(period_id, 6, 9)))

# Names that survive automatic matching only by hand. Verified by fuzzy-matching
# within party and period; in several cases the API's own mp_id encodes the Fiva
# spelling, which confirms the link (AEL = Anne Enger Lahnstein, EBO = Else Botten
# before she became Norderhus, FMS = Finn Morten Stordalen, HML = Hilde Magnusson
# Lydvo). The digits in four names are Fiva's own duplicate-name disambiguators.
MANUAL_CROSSWALK <- tribble(
  ~rep_name,                       ~mp_id,
  "Jan3 Johnsen",                  "JAJ",   # exact after stripping the digit
  "Martin2 Henriksen",             "MHE",
  "Terje1 Knudsen",                "TK",
  "Wenche1 Olsen",                 "WO",
  "Anne Enger Lahnstein",          "AEL",   # API: "Anne Enger"
  "Else May Botten",               "EBO",   # API: "Else-May Norderhus" (married name)
  "Finn Morten Stordalen",         "FMS",   # API: "Morten Stordalen"
  "Hilde Magnusson Lydvo",         "HML",   # API: "Hilde Magnusson"
  "Line Henriette Holten Hjemdal", "LHH",   # API: "Line Henriette Holten"
  "Marianne Synnes",               "MS",    # API: "Marianne Synnes Emblemsvåg"
  "Johanne Gaup",                  "JEG"    # API: "Johanne Sommersæter", Sp/Finnmark,
                                            # the only Johanne in Sp for 1993-97
)
# Nikolai Astrup needs no entry: his mp_id is the literal string "NA", which only
# looked missing because read_csv treats "NA" as a missing value by default.

fiva <- read_csv("data/lameduck/fiva_backgrounds.csv", show_col_types = FALSE) |>
  distinct(rep_name, party, election, district, win_lose, Meeting_ed) |>
  mutate(name_key = normalise_name(rep_name))

# Fiva's `election` is the UPCOMING election, so the MP served the period ending then.
bridge <- fiva |>
  left_join(mps |> select(name_key, election, mp_id, mp_party = party_id),
            by = c("name_key", "election"), relationship = "many-to-many")

cat("\nmatched on name+period:", sum(!is.na(bridge$mp_id)), "of", nrow(bridge),
    sprintf("(%.1f%%)\n", 100*mean(!is.na(bridge$mp_id))))

# Fall back to name alone for the residual, then flag any ambiguity
residual <- bridge |> filter(is.na(mp_id)) |> select(-mp_id, -mp_party) |>
  left_join(mps |> distinct(name_key, mp_id, mp_party = party_id),
            by = "name_key", relationship = "many-to-many")
cat("of those, matched on name alone:", sum(!is.na(residual$mp_id)),
    "of", nrow(residual), "\n")

bridge <- bind_rows(
  bridge |> filter(!is.na(mp_id)) |> mutate(match_type = "name+period"),
  residual |> mutate(match_type = if_else(is.na(mp_id), "unmatched", "name only"))
)
bridge <- bridge |>
  left_join(MANUAL_CROSSWALK |> rename(manual_id = mp_id), by = "rep_name") |>
  mutate(match_type = if_else(is.na(mp_id) & !is.na(manual_id), "manual", match_type),
         mp_id      = coalesce(mp_id, manual_id)) |>
  select(-manual_id)

# The API returns a null mp_id for some representatives (Nikolai Astrup in all four
# of his periods). Those rows match on name but carry no usable identifier, so the
# label has to come from the data rather than from which branch matched them.
bridge <- bridge |> mutate(match_type = if_else(is.na(mp_id), "unmatched", match_type))

ambiguous <- bridge |> count(rep_name, election) |> filter(n > 1)
cat("ambiguous (name matched >1 mp_id):", nrow(ambiguous), "\n")
cat("\nmatch types:\n"); print(count(bridge, match_type))

# CAUTION: Nikolai Astrup's mp_id is the literal two-character string "NA". Read this
# file with na = "" or R will silently turn a real identifier into a missing value.
write_csv(bridge, "data/lameduck/mp_name_bridge.csv", na = "")
cat("\nunmatched names (first 15):\n")
print(bridge |> filter(is.na(mp_id)) |> distinct(rep_name, election, party) |> head(15))
