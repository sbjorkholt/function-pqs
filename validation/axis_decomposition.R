#### WHICH WORDS DRIVE EACH FUNCTION CATEGORY ####
# Diagnostic, not a measure. Builds a one-vs-rest semantic axis per category and
# decomposes it into per-word contributions, to see what the labels are keying on.
#
# Method ported from Bjørkholt & Søyland's gender-language paper (question_gender):
# represent each question as the proportion-weighted average of its word vectors,
# build two pole centroids, take the axis between them, and decompose it as
#     contribution = (P_category - P_rest) * (word_vector %*% axis)
# which sums to the axis length. The gender paper contrasts two groups of speakers;
# here the poles are weighted by the soft-label mass on a category, which is the
# label-distribution analogue of hard group membership.
#
# This CANNOT validate the measure. Gender is exogenous to the text; a function
# axis is built from labels that were themselves read off the text. Use it to see
# what a category is keying on -- it is how the party-name contamination in
# partyrep was found -- not as evidence the categories are right.
#
# External dependency: GloVe embeddings and OBT-tagged token streams from the
# question_gender project. That corpus is a superset of this one (~88% of WPQs
# are covered), so no retagging is needed.

library(tidyverse)
library(quanteda)
library(data.table)
library(Matrix)

GENDER_PROJECT <- path.expand("~/Dropbox/postdoc/storting/papers/question_gender")
CATEGORIES     <- c("account", "infogather", "persrep", "partyrep", "obstruct")
TOP_N          <- 12

STREAMS <- c(  # composite = all tokens, topic = nouns, style = function words
  composite = "data/question_tokens.rds",
  topic     = "data/question_tokens_noun.rds",
  style     = "data/question_tokens_func.rds"
)

word_vectors <- readRDS(file.path(GENDER_PROJECT, "data/pq_glove_embeddings.rds"))

# Weights: either predicted proportions (what the model keys on) or soft labels
# (what the coders keyed on). Comparing the two is the point -- where they diverge
# is where the model has learned something the coders did not use.
PREDICTIONS <- "data/proportions_norbert4_ldl_llm.csv"

weights <- read_csv(PREDICTIONS, show_col_types = FALSE) |>
  mutate(question_id = as.integer(id))

#' Axis between a weighted pole and its complement, decomposed by word.
#' Returns the axis length and each word's signed contribution to it.
decompose_axis <- function(document_proportions, pole_weight, word_vectors) {
  complement_weight <- 1 - pole_weight
  pole       <- as.numeric(crossprod(document_proportions, pole_weight)       / sum(pole_weight))
  complement <- as.numeric(crossprod(document_proportions, complement_weight) / sum(complement_weight))

  usage_gap <- pole - complement
  axis_raw  <- as.numeric(usage_gap %*% word_vectors)
  axis      <- axis_raw / sqrt(sum(axis_raw^2))

  contribution <- usage_gap * as.numeric(word_vectors %*% axis)
  list(length = sum(contribution),
       words  = data.table(token = rownames(word_vectors), contribution = contribution))
}

for (stream_name in names(STREAMS)) {
  tokens <- readRDS(file.path(GENDER_PROJECT, STREAMS[[stream_name]]))

  document_ids <- as.integer(docvars(tokens, "id"))
  covered      <- document_ids %in% weights$question_id
  tokens       <- tokens[covered]
  document_ids <- document_ids[covered]

  proportions <- dfm_match(dfm_weight(dfm(tokens), "prop"), features = rownames(word_vectors))
  aligned     <- weights[match(document_ids, weights$question_id), ]
  non_empty   <- Matrix::rowSums(proportions) > 0

  cat("\n===", stream_name, "channel —", sum(non_empty), "questions ===\n")
  for (category in CATEGORIES) {
    axis <- decompose_axis(proportions[non_empty, ], aligned[[category]][non_empty], word_vectors)
    top  <- axis$words[contribution > 0][order(-contribution)]$token[seq_len(TOP_N)]
    cat(sprintf("  %-11s (axis length %.3f): %s\n",
                category, axis$length, paste(top, collapse = ", ")))
  }
}
