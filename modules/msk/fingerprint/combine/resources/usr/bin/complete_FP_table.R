#! /usr/bin/env Rscript

#-------------------------------------------------------------------------------
# Script: complete_FP_table.R
# Author: Erika Gedvilaite
# Date:   2025-09-23
# Version: 0.2.0
#
# Description: This script takes in standard fingerprint tables and combines
# them into a single, wide table for downstream plotting and analysis. It also
# writes the VAFs as a binary matrix, with a sample table, for
# FINGERPRINT_CORRELATION.
#
# Annotation:
#   - Input table should have four columns: sample_id, genome_build, fp_tsv,
#     patient
#   - Genome build should be either "hg19" or "hg38" or "GRCh37" or "GRCh38"
#     (case insensitive)
#   - <prefix>_vaf.bin: loci x samples, float64, little-endian, column-major,
#     rows in the same order as the wide table, NA where a locus failed the
#     depth filter or is missing from the sample
#   - <prefix>_samples.tsv: index, sample, patient, n_loci_passing, one row
#     per column of the binary matrix
#   - Samples with no locus passing the depth filter are left out of all three
#     outputs
#
#-------------------------------------------------------------------------------

suppressPackageStartupMessages({
    library(argparse)
    library(dplyr)
    library(data.table)
    library(parallel)
})

`%notin%` <- Negate(`%in%`)

parser = ArgumentParser(description = 'Generate FP tables for plotting')
parser$add_argument('-i', '--input_table', required = TRUE,
                    help = 'Input table with paths to individual fingerprint TSV files, sample ids, genome build and patient')
parser$add_argument('-o', '--analysis_folder', required = FALSE, default = ".",
                    help = 'Output folder')
parser$add_argument('-l', '--loci_mapper', required = TRUE,
                    help = 'Loci mapper file')
parser$add_argument('-d', '--depth_filter', required = FALSE, type = "integer", default = 20,
                    help = 'Depth filter to apply to individual fingerprint TSV files (default: 20)')
parser$add_argument('-p', '--prefix', required = FALSE, default = "batch",
                    help = 'Prefix for the binary matrix and sample table (default: batch)')
parser$add_argument('-t', '--threads', required = FALSE, type = "integer", default = 1,
                    help = 'Number of samples read in parallel (default: 1)')
args = parser$parse_args()
threads <- max(1L, args$threads)
setDTthreads(threads)

builds_hg19 <- c("hg19", "grch37")
builds_hg38 <- c("hg38", "grch38")

message("Reading in Liftover file")
mapper_raw <- fread(args$loci_mapper, header = TRUE)
mapper <- unique(data.table(
    Loci_hg19 = paste(mapper_raw$GRCH37_CHROM, mapper_raw$GRCH37_POS, sep = ":"),
    Loci_hg38 = paste(mapper_raw$GRCH38_CHROM, mapper_raw$GRCH38_POS, sep = ":")
))
if (anyDuplicated(mapper$Loci_hg19) || anyDuplicated(mapper$Loci_hg38)) {
    stop("Loci mapper must map loci one-to-one: a GRCh37 or GRCh38 locus appears more than once.")
}
# The row order merge(mapper, wide_table) gave in 0.1.0: sorted in C order.
setorder(mapper, Loci_hg19, Loci_hg38)

message("Loading Samples")
input_raw <- fread(args$input_table, header = TRUE)
# fread types an all-numeric patient column as integer, which drops leading zeros. The
# sort order below must stay as in 0.1.0, so the text form is only used for samples.tsv.
input_raw$patient_text <- fread(args$input_table, header = TRUE, colClasses = "character")$patient
input_table <- input_raw %>% arrange(patient, sample_id)
if (nrow(input_table) == 0) stop("No samples in ", args$input_table)

problems <- character(0)
bad_build <- tolower(input_table$genome_build) %notin% c(builds_hg19, builds_hg38)
if (any(bad_build)) {
    problems <- c(problems, paste0("Genome build not recognized: ", input_table$genome_build[bad_build],
                                   " (sample ", input_table$sample_id[bad_build], "). Must be in the following list: ",
                                   "hg19, hg38, grch37, grch38 (case will be ignored)."))
}
missing_file <- !file.exists(input_table$fp_tsv)
if (any(missing_file)) problems <- c(problems, paste0("File does not exist: ", input_table$fp_tsv[missing_file]))
duplicate_ids <- unique(input_table$sample_id[duplicated(input_table$sample_id)])
if (length(duplicate_ids)) problems <- c(problems, paste0("Duplicate sample_id: ", duplicate_ids))
if (length(problems)) {
    message(paste(problems, collapse = "\n"))
    quit(save = "no", status = 1)
}

# Applies 0.1.0's per-sample rules and returns, for each locus in the map, its
# row in `mapper` with the VAF (rounded to 5 decimals) and the genotype.
read_sample <- function(fp_file, genome_build) {
    x <- fread(fp_file, header = TRUE, sep = "\t")
    setnames(x, c("Locus", "Count", "Genotype", "VAF"))
    # The Genotype column is expected to hold allele letters or "--", as written by
    # parse_fingerprint_vcf.py.
    # The split tidyr::separate(Count, into = c(NA, 'DP1', NA, 'DP2')) made
    pieces <- tstrsplit(as.character(x$Count), "[^[:alnum:]]+")
    piece <- function(k) if (length(pieces) >= k) pieces[[k]] else rep(NA_character_, nrow(x))
    dp2 <- piece(4)
    dp2[is.na(dp2)] <- "0"
    dp <- suppressWarnings(as.numeric(piece(2)) + as.numeric(dp2))
    x <- x[!is.na(dp) & dp >= args$depth_filter]
    vaf <- x$VAF
    vaf[is.na(vaf)] <- 0
    locus <- sub("chr", "", x$Locus, fixed = TRUE)
    key <- if (tolower(genome_build) %in% builds_hg19) mapper$Loci_hg19 else mapper$Loci_hg38
    row <- match(locus, key)
    keep <- !is.na(row)
    if (anyDuplicated(row[keep])) stop("A locus appears more than once in ", fp_file)
    list(row = row[keep], vaf = round(as.numeric(vaf[keep]), 5), genotype = as.character(x$Genotype[keep]))
}

n_loci <- nrow(mapper)
n_samples <- nrow(input_table)
vaf <- matrix(NA_real_, n_loci, n_samples)
# Genotype codes: 0 is NA, 1..255 index genotype_levels.
genotype <- matrix(as.raw(0), n_loci, n_samples)
genotype_levels <- character(0)
n_pass <- integer(n_samples)

# Read in batches so the forked workers' results never all sit in memory at once.
batch_size <- threads * 64L
for (first in seq(1L, n_samples, by = batch_size)) {
    idx <- first:min(n_samples, first + batch_size - 1L)
    results <- mclapply(idx, function(i) read_sample(input_table$fp_tsv[i], input_table$genome_build[i]),
                        mc.cores = threads)
    if (length(results) != length(idx)) stop("Reading fingerprint files returned the wrong number of results")
    for (k in seq_along(idx)) {
        res <- results[[k]]
        # A forked worker that is killed (for example out of memory) returns NULL.
        if (is.null(res) || inherits(res, "try-error")) {
            stop("Reading ", input_table$fp_tsv[idx[k]], " failed: ",
                 if (is.null(res)) "worker died (out of memory?)" else res)
        }
        i <- idx[k]
        vaf[res$row, i] <- res$vaf
        new_levels <- setdiff(unique(res$genotype[!is.na(res$genotype)]), genotype_levels)
        genotype_levels <- c(genotype_levels, new_levels)
        if (length(genotype_levels) > 255L) stop("More than 255 distinct genotypes; cannot encode them")
        codes <- match(res$genotype, genotype_levels)
        codes[is.na(codes)] <- 0L
        genotype[res$row, i] <- as.raw(codes)
        n_pass[i] <- length(res$row)
    }
}

present <- which(n_pass > 0)
if (length(present) < n_samples) {
    message("No locus passed the depth filter for: ",
            paste(input_table$sample_id[n_pass == 0], collapse = ", "), ". These samples are left out.")
}
if (!length(present)) stop("No sample has a locus passing the depth filter")
samples <- as.character(input_table$sample_id[present])

if (!dir.exists(args$analysis_folder)) {
    dir.create(args$analysis_folder, recursive = TRUE)
}

message("Writing binary VAF matrix")
con <- file(file.path(args$analysis_folder, paste0(args$prefix, "_vaf.bin")), "wb")
for (cols in split(present, ceiling(seq_along(present) / 1000))) {
    writeBin(as.vector(vaf[, cols]), con, size = 8, endian = "little")
}
close(con)
fwrite(data.table(index = seq_along(present), sample = samples, patient = input_table$patient_text[present],
                  n_loci_passing = n_pass[present]),
       file.path(args$analysis_folder, paste0(args$prefix, "_samples.tsv")), sep = "\t")

message("Creating final GBCM file")
# Formats a column the way apply(table, 2, as.character) did in 0.1.0:
# format() per column (common width and decimals), with NA kept as NA.
format_column <- function(x) {
    out <- format(x)
    out[is.na(x)] <- NA
    out
}
wide <- data.table(Loci_hg19 = mapper$Loci_hg19, Loci_hg38 = mapper$Loci_hg38)
setalloccol(wide, 2L + 2L * length(present))
genotype_labels <- c(NA_character_, genotype_levels)  # code 0 is NA
for (k in seq_along(present)) {
    set(wide, j = paste0("Genotype_", samples[k]),
        value = genotype_labels[as.integer(genotype[, present[k]]) + 1L])
}
# Free each matrix before the next block of columns is built.
genotype <- NULL; invisible(gc())
for (k in seq_along(present)) {
    set(wide, j = paste0("VAF_", samples[k]), value = format_column(vaf[, present[k]]))
}
vaf <- NULL; invisible(gc())

out_file <- paste(args$analysis_folder, "/", args$depth_filter, "DPfilter_ALL_FP.txt", sep = "")
message(paste("Output file: ", out_file, sep = ""))
fwrite(wide, out_file, sep = "\t", quote = FALSE, na = "NA", col.names = TRUE)

message("FP file completed")
