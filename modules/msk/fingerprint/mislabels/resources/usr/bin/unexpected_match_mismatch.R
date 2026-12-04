#!/usr/bin/env Rscript

#-------------------------------------------------------------------------------
# Script:  unexpected_match_mismatch.R
# Author:  Erika Gedvilaite
# Date:    2026-03-10
# Version: 0.2.0
#
# Description: This script takes in fingerprint correlations and observation
# counts and identifies patient mismatches and matches based on patient labels.
# Pairs come either from the full matrices (--correlations, --observations) or,
# for large cohorts, from the pair list and summary that plot_gbcm.R 0.3.0
# writes (--pairs, --summary).
#
#-------------------------------------------------------------------------------

rm(list=ls())
library(plyr, quietly = T)
library(dplyr, quietly = T)
library(data.table, quietly = T)
library(tidyverse, quietly = T)
library(argparse, quietly = T)

`%notin%` <- Negate(`%in%`)
`%notlike%` <- Negate(`%like%`)

parser = ArgumentParser(description = 'Generate Unexpected Match and Mismatch results for FPv3 (TRACE)')
parser$add_argument('-r', '--run_id', required = TRUE,
                    help = 'Sequencing Run')
parser$add_argument('-o', '--output_folder', required = TRUE,
                    help = 'Output folder')
parser$add_argument('-i', '--sample_sheet', required = TRUE,
                    help = 'Sample Sheet')
parser$add_argument('-c', '--correlations', required = FALSE,
                    help = 'Path to fingerprint correlations file')
parser$add_argument('-n', '--observations', required = FALSE,
                    help = 'Path to fingerprint observations file')
parser$add_argument('-p', '--pairs', required = FALSE,
                    help = 'Path to the pair list from plot_gbcm.R (instead of the two matrices)')
parser$add_argument('-s', '--summary', required = FALSE,
                    help = 'Path to the correlation summary from plot_gbcm.R (required with --pairs)')
parser$add_argument('--max_scatter_samples', type = "integer", required = FALSE, default = NULL,
                    help = 'Draw the scatter pages only when the group has at most this many samples (default: no limit)')
args = parser$parse_args()
theme_set(theme_classic())

# Helper: build seq() breakpoints for cut(); expands range when all values
# fall within the same integer interval (avoids "invalid number of intervals").
make_corr_breaks <- function(x) {
  lo <- floor(min(x, na.rm = TRUE))
  hi <- ceiling(max(x, na.rm = TRUE))
  if (lo == hi) { lo <- lo - 1L; hi <- hi + 1L }
  seq(lo, hi, by = 0.1)
}

# Setting up input collection

poolID = args$run_id
samplesheetpath = args$sample_sheet
outputpath = args$output_folder

matrix_mode <- !is.null(args$correlations) && !is.null(args$observations)
pair_mode <- !is.null(args$pairs)
if (matrix_mode == pair_mode || xor(is.null(args$correlations), is.null(args$observations))) {
  message("Give either both --correlations and --observations, or --pairs with --summary")
  quit(status = 1)
}
if (pair_mode && is.null(args$summary)) {
  message("--pairs needs --summary")
  quit(status = 1)
}

if (matrix_mode) {
  print(paste("Correlations file: ", args$correlations, sep = ""))
  print(paste("Observations file: ", args$observations, sep = ""))
} else {
  print(paste("Pairs file: ", args$pairs, sep = ""))
  print(paste("Summary file: ", args$summary, sep = ""))
}
print(paste("Output directory: ",outputpath, sep = ""))
print(paste("Sample Sheet: ",samplesheetpath, sep = ""))
print(paste("Run ID: ",poolID, sep = ""))


## Sample and patient are read as text so names such as 010 keep their zeros.
sample_sheet = read.csv(samplesheetpath,header = T, sep = ",", check.names = F,
                        colClasses = c(sample = "character", patient = "character"))
## A blank patient means no patient: the sample is left out, and str_pad keeps NA as NA.
sample_sheet$patient[is.na(sample_sheet$patient) | trimws(sample_sheet$patient) == ""] <- NA
sample_sheet = sample_sheet %>% select(sample, patient, is_donor) %>% unique()
sample_sheet$patient = str_pad(sample_sheet$patient, 8, pad = "0")
colnames(sample_sheet) = c("Sample","Patient","IsDonor")

sample_sheet <- sample_sheet %>%
  mutate(
    Transplant = case_when(IsDonor == "true" ~ "Donor Found",
                           TRUE ~ "No Donor Found")
  )

sample_sheet_transplant = sample_sheet %>% select(Patient, Transplant) %>% unique()
sample_sheet_transplant = sample_sheet_transplant[sample_sheet_transplant$Transplant == "Donor Found",]

sample_sheet = sample_sheet %>% select(Patient, Sample) %>% unique()
sample_sheet = merge(sample_sheet, sample_sheet_transplant, by = "Patient", all.x = T)
sample_sheet$Transplant[is.na(sample_sheet$Transplant)==T] <- "No Donor Found"

## Pairs: each unordered pair once, oriented and ordered as 0.1.0 reported them.
## Sample2 is the name that sorts first in C (byte) order, and rows are ordered
## by Sample2, then Sample1, in that order.
orient_pairs <- function(a, b, correlation, observation) {
  names_c <- sort(unique(c(a, b)), method = "radix")
  ra <- match(a, names_c)
  rb <- match(b, names_c)
  a_first <- ra < rb
  pairs <- data.table(Sample1 = ifelse(a_first, b, a), Sample2 = ifelse(a_first, a, b),
                      Correlation = correlation, Observation = observation)
  pairs[order(pmin(ra, rb), pmax(ra, rb))]
}

## Every step below works on plain vectors, so a cohort of thousands of samples
## never builds a row per pair: `samples` holds the names and each pair is the
## positions i and j of its two samples, its correlation r and its observation count o.
max_scatter <- if (is.null(args$max_scatter_samples)) Inf else args$max_scatter_samples

if (matrix_mode) {
  read_matrix <- function(path) as.matrix(read.csv(path, header = T, sep = "\t", check.names = F))
  correlation_m <- read_matrix(args$correlations)
  stopifnot(identical(rownames(correlation_m), colnames(correlation_m)))
  observation_m <- read_matrix(args$observations)
  if (!identical(dimnames(observation_m), dimnames(correlation_m))) {
    observation_m <- observation_m[rownames(correlation_m), colnames(correlation_m), drop = FALSE]
  }
  samples <- rownames(correlation_m)
  upper <- which(upper.tri(correlation_m), arr.ind = TRUE)
  i <- upper[, 1]
  j <- upper[, 2]
  r <- as.numeric(correlation_m[upper])
  o <- as.numeric(observation_m[upper])
  rm(correlation_m, observation_m, upper)
  n_samples <- length(samples)
} else {
  ## Decompress in chunks to a temp file, which fread reads much faster than lines from a gz connection.
  pairs_tmp <- tempfile(fileext = ".tsv")
  con <- gzfile(args$pairs, "rb")
  out <- file(pairs_tmp, "wb")
  repeat {
    b <- readBin(con, "raw", 64e6)
    if (!length(b)) break
    writeBin(b, out)
  }
  close(con)
  close(out)
  pair_file <- fread(pairs_tmp, sep = "\t", colClasses = c(Sample1 = "character", Sample2 = "character"))
  unlink(pairs_tmp)
  summary_table <- fread(args$summary, sep = "\t", colClasses = "character", na.strings = "")
  n_samples <- as.numeric(summary_table[category == "n_samples", count])
  if (length(n_samples) != 1 || is.na(n_samples)) {
    message("The summary file needs exactly one n_samples row with a count")
    quit(status = 1)
  }
  samples <- unique(c(pair_file$Sample1, pair_file$Sample2))
  i <- match(pair_file$Sample1, samples)
  j <- match(pair_file$Sample2, samples)
  r <- as.numeric(pair_file$Correlation)
  o <- as.numeric(pair_file$Observation)
  rm(pair_file)
}

## Samples missing from the sample sheet have no patient and are left out
sheet_row <- match(samples, sample_sheet$Sample)
message(sprintf("%d of %d samples are missing from the sample sheet and are left out", sum(is.na(sheet_row)), length(samples)))
patient_of <- sample_sheet$Patient[sheet_row]
patient_id <- match(patient_of, unique(patient_of[!is.na(patient_of)]))
sample_id <- match(samples, samples)

## Data clean-out
### 1. Pairs without a correlation or an observation count are not reported
### 2. Same sample-to-sample comparisons are not reported
### 3. Each pair appears once (see orient_pairs)
r <- round(r, 2)
known <- !is.na(r) & !is.na(o) & sample_id[i] != sample_id[j] & !is.na(patient_id[i]) & !is.na(patient_id[j])
same <- known & patient_id[i] == patient_id[j]
different <- known & !same
rm(sample_id)

## Analysis organization
### 1. Unexpected match: Sample 1 and Sample 2 are coming from DIFFERENT Patient ID
### 2. Unexpected mismatch: Sample 1 and Sample 2 are coming from the SAME Patient ID

## Counts of each rounded correlation: the form both modes share for the plots,
## in ascending order of value
tally_values <- function(selected) {
  counted <- tabulate(as.integer(round(r[selected] * 100)) + 101L, nbins = 202L)
  present <- which(counted > 0)
  data.table(value = (present - 101L) / 100, n = as.numeric(counted[present]))
}
summary_counts <- function(category_name) {
  d <- summary_table[category == category_name & !is.na(bin) & bin != "NA",
                     .(value = as.numeric(bin), n = as.numeric(count))]
  setorder(d[n > 0], value)
}
if (matrix_mode) {
  match_counts <- tally_values(different)
  mismatch_counts <- tally_values(same)
} else {
  match_counts <- summary_counts("different_patient")
  mismatch_counts <- summary_counts("same_patient")
}
draw_mismatch_scatter <- n_samples <= max_scatter
draw_match_scatter <- draw_mismatch_scatter && matrix_mode

## Rows to build: the flagged pairs, plus every pair of a set whose scatter page is drawn
match_cutoff <- 0.02 + 2.5*0.07
mismatch_cutoff <- 0.96 - 2.5*0.07
wanted <- which((different & (r >= match_cutoff | draw_match_scatter)) | (same & (r <= mismatch_cutoff | draw_mismatch_scatter)))
pairs <- orient_pairs(samples[i[wanted]], samples[j[wanted]], r[wanted], o[wanted])
rm(i, j, r, o, known, same, different, wanted)

lookup <- function(s, column) sample_sheet[[column]][match(s, sample_sheet$Sample)]
pairs[, `:=`(Patient1 = lookup(Sample1, "Patient"), Donor_Status1 = lookup(Sample1, "Transplant"),
             Patient2 = lookup(Sample2, "Patient"), Donor_Status2 = lookup(Sample2, "Transplant"))]

unexpected_match = pairs[Patient1 != Patient2]
unexpected_mismatch = pairs[Patient1 == Patient2]
rm(pairs)

counts_mean <- function(d) sum(d$value * d$n) / sum(d$n)
counts_sd <- function(d) sqrt(sum(d$n * (d$value - counts_mean(d))^2) / (sum(d$n) - 1))

intervals_set <- c("[-1,-0.9]", "(-0.9,-0.8]", "(-0.8,-0.7]", "(-0.7,-0.6]", "(-0.6,-0.5]","(-0.5,-0.4]", "(-0.4,-0.3]", "(-0.3,-0.2]", "(-0.2,-0.1]", "(-0.1,0]", "(0,0.1]", "(0.1,0.2]", "(0.2,0.3]", "(0.3,0.4]", "(0.4,0.5]", "(0.5,0.6]", "(0.6,0.7]", "(0.7,0.8]", "(0.8,0.9]","(0.9,1]")
interval_table <- function(d) {
  intervals_df <- data.frame(interval = intervals_set)
  if (nrow(d)) {
    counted <- data.frame(interval = as.character(cut(d$value, breaks = make_corr_breaks(d$value), include.lowest = TRUE)),
                          n = d$n)
    counted <- aggregate(n ~ interval, data = counted, FUN = sum)
    intervals_df <- merge(intervals_df, counted, all.x = T)
  } else {
    intervals_df$n <- NA
  }
  intervals_df$n[is.na(intervals_df$n)] <- 0
  total <- sum(d$n)
  intervals_df$percent <- if (total > 0) round(intervals_df$n / total, digits = 2) else 0
  intervals_df$interval <- factor(intervals_df$interval, levels = intervals_set)
  intervals_df
}
report_counts <- function(set_name, d, intervals_df) {
  message(sprintf("%s pairs=%s pool_mean=%s pool_sd=%s intervals=%s", set_name, format(sum(d$n), scientific = FALSE),
                  round(counts_mean(d), 2), round(counts_sd(d), 2), paste(intervals_df$n[match(intervals_set, as.character(intervals_df$interval))], collapse = ",")))
}


scatter_plot <- function(d, limits, colours, y_range, subtitle, by_patient) {
  p <- ggplot(d, aes(x = key, y = Correlation)) +
    geom_point(aes(colour = Match_Status, shape = Donor_Status), size = 1.0) +
    geom_hline(data = limits, aes(yintercept = y, linetype = Limits), linewidth = 0.5) +
    theme(axis.title.x=element_blank(),axis.text.x=element_blank(),axis.ticks.x=element_blank()) +
    labs(colour = "Match Status") +
    labs(shape = "Donor Status") +
    ylim(y_range[1], y_range[2]) +
    scale_color_manual(values = colours) +
    labs(linetype = "Limits") +
    ggtitle(paste("Pool:", poolID, sep=""), subtitle = subtitle)
  if (by_patient) p <- p + facet_wrap(~Patient2, scales = "free_x")
  p
}

## Unexpected match calculation - sample

Cohort_mean = 0.02
Cohort_SD = 0.07

unexpected_match_sample = copy(unexpected_match)
unexpected_match_sample[, Loci_Status := ifelse(Observation >= 10, "Loci Pass","Loci Low")]
unexpected_match_sample[, Donor_Status := ifelse((Donor_Status1 == "Donor Found" | Donor_Status2 == "Donor Found"), "Donor Present","No Donor")]
unexpected_match_sample[, `:=`(Mean_plusSD = Cohort_mean + Cohort_SD,
                               Mean_plus2SD = Cohort_mean + 2*Cohort_SD,
                               Mean_plus25SD = Cohort_mean + 2.5*Cohort_SD,
                               Mean_minusSD = Cohort_mean - Cohort_SD,
                               Mean_minus2SD = Cohort_mean - 2*Cohort_SD,
                               Mean_minus25SD = Cohort_mean - 2.5*Cohort_SD)]
unexpected_match_sample[, Match_Status := ifelse(Correlation >= Mean_plus25SD, "Matching","Pass")]
if (draw_match_scatter) unexpected_match_sample[, key := paste(Sample1, Sample2, sep=":")]

Pool_mean = round(counts_mean(match_counts), 2)
Pool_SD = round(counts_sd(match_counts), 2)
Pool_meanplussd = round(Pool_mean + Pool_SD, 2)
match_intervals = interval_table(match_counts)
report_counts("unexpected_match", match_counts, match_intervals)

unexpected_match_sample_table = unexpected_match_sample[Match_Status == "Matching",
  .(Sample1, Sample2, Correlation, Observation, Mean_minusSD, Mean_minus2SD, Mean_minus25SD, Mean_plusSD, Mean_plus2SD, Mean_plus25SD, Match_Status, Loci_Status, Donor_Status)] %>% unique()
write.table(unexpected_match_sample_table,file = paste(outputpath,"/",poolID,"_unexpected_match.txt",sep = ""), append = F, quote = F, sep = "\t", row.names = F)

match_limits = data.frame(y = c(Cohort_mean + 2.5*Cohort_SD, Cohort_mean - 2.5*Cohort_SD, Cohort_mean + Cohort_SD, Cohort_mean - Cohort_SD),
                          Limits = c("Mean+2.5SD", "Mean-2.5SD", "Mean+SD", "Mean-SD"))

pdf(file = paste(outputpath,"/",poolID,"_unexpected_match.pdf",sep = ""), width = 10, height = 6)

group_colors <- c(Pass = "#D3D3D3", Matching = "#CC6600")

if (draw_match_scatter) {
  print(scatter_plot(unexpected_match_sample, match_limits, group_colors, c(-1, 1), "Unexpected Match Overall", FALSE))
  if (nrow(unexpected_match_sample)) {
    print(scatter_plot(unexpected_match_sample, match_limits, group_colors, c(-1, 1), "Unexpected Match Overall", TRUE))
  }
}

print(ggplot(match_intervals, aes(x=interval, y = log10(n))) +
  geom_bar(stat = "identity", position = "dodge") +
  geom_text(aes(label = paste(n,"\n",percent,sep="")), vjust = -0.5, color = "black")+
  annotate("text", x=1, y=5, label= paste("Threshold Mean + SD: ",Cohort_mean + Cohort_SD,sep=""), hjust = 0) +
  annotate("text", x=1, y=4.5, label= paste("Threshold Mean + 2.5*SD: ",Cohort_mean + 2.5*Cohort_SD,sep=""), hjust = 0) +
  annotate("text", x=1, y=4, label= paste("Threshold Mean - SD: ",Cohort_mean - Cohort_SD,sep=""), hjust = 0) +
  annotate("text", x=1, y=3.5, label= paste("Threshold Mean - 2.5SD: ",Cohort_mean - 2.5*Cohort_SD,sep=""), hjust = 0) +
  annotate("text", x=1, y=3., label= paste("Pool Mean + SD: ",Pool_meanplussd,sep=""), hjust = 0) +
  theme(axis.text.x = element_text(angle = 90, hjust = 1, vjust = 0.5)) +
  xlab("Intervals") +
  ylab("log10(Compared Pairs)") +
  ggtitle(paste("Pool:",poolID, sep=""),subtitle = "Unexpected Match Intervals"))

invisible(dev.off())

## Unexpected mismatch calculation - sample

Cohort_mean = 0.96
Cohort_SD = 0.07

unexpected_mismatch_sample = copy(unexpected_mismatch)
unexpected_mismatch_sample[, Loci_Status := ifelse(Observation >= 10, "Loci Pass","Loci Low")]
unexpected_mismatch_sample[, Donor_Status := ifelse((Donor_Status1 == "Donor Found" | Donor_Status2 == "Donor Found"), "Donor Present","No Donor")]
unexpected_mismatch_sample[, Correlation := as.numeric(Correlation)]
unexpected_mismatch_sample[, `:=`(Mean_minus25SD = Cohort_mean - 2.5*Cohort_SD,
                                  Mean_minusSD = Cohort_mean - Cohort_SD,
                                  Mean_minus2SD = Cohort_mean - 2*Cohort_SD)]
unexpected_mismatch_sample[, Match_Status := ifelse(Correlation <= Mean_minus25SD, "Mismatching","Pass")]
if (draw_mismatch_scatter) unexpected_mismatch_sample[, key := paste(Sample1, Sample2, sep=":")]

Pool_mean = round(counts_mean(mismatch_counts), 2)
Pool_sd = round(counts_sd(mismatch_counts), 2)
Pool_meanminussd = Pool_mean - Pool_sd
mismatch_intervals = interval_table(mismatch_counts)
report_counts("unexpected_mismatch", mismatch_counts, mismatch_intervals)

unexpected_mismatch_sample_table = unexpected_mismatch_sample[Match_Status == "Mismatching",
  .(Sample1, Sample2, Correlation, Observation, Mean_minusSD, Mean_minus2SD, Mean_minus25SD, Loci_Status, Donor_Status)] %>% unique()
write.table(unexpected_mismatch_sample_table,file = paste(outputpath,"/",poolID,"_unexpected_mismatch.txt",sep = ""), append = F, quote = F, sep = "\t", row.names = F)

mismatch_limits = data.frame(y = c(Cohort_mean - 2.5*Cohort_SD, Cohort_mean - Cohort_SD),
                             Limits = c("Mean-2.5SD", "Mean-SD"))

pdf(file = paste(outputpath,"/",poolID,"_unexpected_mismatch.pdf",sep = ""), width = 10, height = 6)

group_colors <- c(Pass = "#D3D3D3", Mismatching = "#CC6600")

if (draw_mismatch_scatter) {
  print(scatter_plot(unexpected_mismatch_sample, mismatch_limits, group_colors, c(0, 1), "Unexpected Mismatch Overall", FALSE))
  if (nrow(unexpected_mismatch_sample)) {
    print(scatter_plot(unexpected_mismatch_sample, mismatch_limits, group_colors, c(0, 1), "Unexpected Mismatch Overall", TRUE))
  }
}

print(ggplot(mismatch_intervals, aes(x=interval, y = log10(n))) +
  geom_bar(stat = "identity", position = "dodge") +
  geom_text(aes(label = paste(n,"\n",percent,sep="")), vjust = -0.5, color = "black")+
  annotate("text", x=1, y=4.5, label= paste("Threshold Mean - SD: ",Cohort_mean - Cohort_SD,sep=""), hjust = 0) +
  annotate("text", x=1, y=4, label= paste("Threshold Mean - 2.5SD: ",Cohort_mean - 2.5*Cohort_SD,sep=""), hjust = 0) +
  annotate("text", x=1, y=3.5, label= paste("Pool Mean + SD: ",Pool_meanminussd,sep=""), hjust = 0) +
  theme(axis.text.x = element_text(angle = 90, hjust = 1, vjust = 0.5)) +
  ggtitle(paste("Pool:",poolID,sep=""),subtitle = "Unexpected Mismatch Intervals") +
  xlab("Intervals") +
  ylab("log10(Compared Pairs)"))

invisible(dev.off())
