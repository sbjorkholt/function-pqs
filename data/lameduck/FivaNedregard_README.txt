



###############################################################################

This folder contains the data and scripts necessary to reproduce the 
figures and tables in Fiva and Nedregard (2023).

###############################################################################

1. Table of Contents:

1.1.  Scripts to produce all tables and figures. The name of each script corresponds with the table/figure it produces. The exceptions are the data generation files pen_log_reg.R (runs the penalised logistic regression and writes list of seed words) and LSS.R (runs the Latent Semantic Scaling algorithm and writes .csv with LSS scores).

1.2. Data:
	1.2.1. votes.csv: data on vote attendance and breaking votes
	1.2.2. spoken.csv: data on whether MP has spoken or not on a given day (excluding cabinet members)
	1.2.3. spoken_cabinet.csv: data on whether MP has spoken or not on a given day (including cabinet members)
	1.2.4. sponsor.csv: data on whether MP has sponsored a bill on a given day
	1.2.5. leaders.csv: data indicating whether MP has been leader in a given period
	1.2.6. speech_lemma.csv: lemmatized speech data (used to run the LSS algorithm)
	1.2.7. backgrounds.csv: metadata
	1.2.8. party_surveys.csv: self-reported position on a left-right score
	1.2.9. seed_pol_translated.xlsx: translated seed words
	1.2.10. words_pol_translated.xlsx: automatically translated words for plot (fig 2)
	1.2.11. stop_words_lemma.xlxs: list of stop words in Norwegian with associated lemmas
	1.2.12. procedural_lemma.xlxs: list of procedural words in Norwegian with associated lemmas
	1.2.13. names_lemma.xlxs: lemmatised names
	1.2.14. nn_indicator.csv: indicator for whether MP is mainly 'nynorsk' speaker



###############################################################################

2. Notes for Each Table and Figure:

The name of each script corresponds with the table and figure numbering in the paper.


###############################################################################

3. Base Software Dependence:

	R version 4.2.2 (2022-10-31)

###############################################################################

4. Additional Dependencies:

 gplots_3.1.3                gridExtra_2.3               readr_2.1.3                  ggpubr_0.6.0                writexl_1.4.2               openxlsx_4.2.5.1             gtools_3.9.4                haven_2.5.1                 lubridate_1.9.1             fixest_0.11.1               texreg_1.38.6               ggrepel_0.9.2               xtable_1.8-4                LSX_1.3.0                   readxl_1.4.1                ggplot2_3.4.0               stringr_1.5.0               tidyr_1.3.0                 dplyr_1.1.0                 data.table_1.14.7           quanteda.textplots_0.94.2   quanteda.textmodels_0.9.5-1 quanteda_3.2.4   		textmineR_3.0.5    
tm_0.7-10

###############################################################################

5. Seed locations:

Seeds are set in the following scripts: LSS.R, pen_log_reg.R, fig_A11.R, fig2.R, table_A4.R



	