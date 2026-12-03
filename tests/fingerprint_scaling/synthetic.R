# Synthetic inputs for the fingerprint scaling tests and the IRIS scale test.
# Every value is random; nothing comes from real samples.
suppressPackageStartupMessages(library(data.table))

# Liftover map in the layout of TRACE's assets/liftover_mapping.tsv. Chromosomes
# 1, 2 and 10 make the C-order sort of "chrom:pos" differ from file order.
write_mapper <- function(path, n_loci) {
    m <- data.table(
        GRCH38_CHROM = rep(c(1L, 2L, 10L), length.out = n_loci),
        GRCH38_POS   = 2000000L + 7L * seq_len(n_loci),
        GRCH37_CHROM = rep(c(1L, 2L, 10L), length.out = n_loci),
        GRCH37_POS   = 1000000L + 5L * seq_len(n_loci),
        REF = "G", ALT = "A"
    )
    fwrite(m, path, sep = "\t")
    invisible(m)
}

# One fingerprint TSV in the layout parse_fingerprint_vcf.py writes. Some loci
# are dropped, a few extra loci are not in the map, about a tenth have depth
# below 20, and some loci carry a "chr" prefix or a "-" reference allele.
# all_low = TRUE gives every locus depth below 20.
write_fp <- function(path, sample, mapper, build, chr_prefix = FALSE, all_low = FALSE,
                     drop_frac = 0.05, extra = 3L, blank_maf_frac = 0) {
    hg19 <- tolower(build) %in% c("hg19", "grch37")
    chrom <- if (hg19) mapper$GRCH37_CHROM else mapper$GRCH38_CHROM
    pos <- if (hg19) mapper$GRCH37_POS else mapper$GRCH38_POS
    keep <- runif(length(pos)) > drop_frac
    chrom <- c(chrom[keep], rep(3L, extra))
    pos <- c(pos[keep], 9000000L + seq_len(extra))
    n <- length(pos)
    dp <- rpois(n, 45)
    low <- sample.int(n, max(1L, n %/% 10L))
    dp[low] <- sample(0:19, length(low), TRUE)
    if (all_low) dp <- sample(0:19, n, TRUE)
    g <- sample(0:2, n, TRUE)
    alt <- rbinom(n, dp, c(0.01, 0.5, 0.99)[g + 1L])
    ref <- dp - alt
    maf <- ifelse(ref >= alt, alt / pmax(ref + alt, 1), ref / pmax(ref + alt, 1))
    geno <- ifelse(ref == 0 & alt == 0, "--", ifelse(maf < 0.1, ifelse(ref >= alt, "GG", "AA"), "GA"))
    maf_txt <- ifelse(dp < 20 | geno == "--", "", as.character(maf))
    # blank_maf_frac > 0 also blanks the MAF on that share of loci with depth >= 20.
    if (blank_maf_frac > 0) maf_txt[dp >= 20 & runif(n) < blank_maf_frac] <- ""
    ref_allele <- ifelse(runif(n) < 0.02, "-", "G")
    out <- data.table(
        Locus = paste0(if (chr_prefix) "chr" else "", chrom, ":", pos),
        counts = paste0(ref_allele, ":", ref, " A:", alt),
        geno = geno,
        maf = maf_txt
    )
    setnames(out, c("Locus", paste0(sample, c("_Counts", "_Genotypes", "_MinorAlleleFreq"))))
    fwrite(out, path, sep = "\t", quote = FALSE)
}

# A full combine input: mapper.tsv, one TSV per sample and input.tsv (the file
# FINGERPRINT_COMBINE builds). Builds cycle through four spellings. Samples at
# positions `zero_pass` get no locus passing the depth filter. Returns the path
# to input.tsv.
make_fp_set <- function(dir, sample_ids, patients, n_loci = 300L, seed = 1L, zero_pass = integer(0),
                         blank_maf_frac = 0) {
    set.seed(seed)
    mapper <- write_mapper(file.path(dir, "mapper.tsv"), n_loci)
    builds <- rep(c("hg19", "GRCh38", "grch37", "HG38"), length.out = length(sample_ids))
    files <- file.path(dir, paste0("fp_", seq_along(sample_ids), ".tsv"))
    for (i in seq_along(sample_ids)) {
        write_fp(files[i], sample_ids[i], mapper, builds[i], chr_prefix = i %% 3L == 0L, all_low = i %in% zero_pass,
                 blank_maf_frac = blank_maf_frac)
    }
    input <- data.table(sample_id = sample_ids, genome_build = builds, fp_tsv = files, patient = patients)
    fwrite(input, file.path(dir, "input.tsv"), sep = "\t")
    file.path(dir, "input.tsv")
}

# The binary hand-off complete_FP_table.R 0.2.0 writes, built straight from a
# matrix: <dir>/in_vaf.bin and <dir>/in_samples.tsv.
write_vaf_input <- function(dir, X, sample_names, patients) {
    con <- file(file.path(dir, "in_vaf.bin"), "wb")
    writeBin(as.vector(X), con, size = 8, endian = "little")
    close(con)
    fwrite(data.table(index = seq_along(sample_names), sample = sample_names, patient = patients,
                      n_loci_passing = colSums(!is.na(X))),
           file.path(dir, "in_samples.tsv"), sep = "\t")
}

# Loci x samples VAFs with every edge case cor() handles specially.
make_edge_matrix <- function(n_loci = 200L, n = 25L, seed = 11L) {
    set.seed(seed)
    X <- matrix(round(runif(n_loci * n, 0, 0.5), 5), n_loci, n)
    X[runif(n_loci * n) < 0.1] <- NA
    X[, 2] <- round(pmin(pmax(X[, 1] + rnorm(n_loci, 0, 0.01), 0), 0.5), 5)  # tracks sample 1
    X[, 3] <- 0                                                              # zero variance
    X[, 4] <- 0.5                                                            # zero variance
    X[, 5] <- NA; X[1, 5] <- 0.2                                             # one locus
    X[, 6] <- NA; X[1:2, 6] <- c(0.1, 0.3)                                   # two loci
    X[, 7] <- 0.5 - X[, 1]                                                   # anti-correlated
    X[, 8] <- NA                                                             # nothing observed
    X
}

# Samples that cluster by patient, with one sample of pt2 copied from pt1 (an
# unexpected match) and one sample of pt3 unrelated to its patient (an
# unexpected mismatch).
make_patient_matrix <- function(n_loci = 300L, n_patients = 8L, per_patient = 3L, seed = 21L) {
    set.seed(seed)
    base <- matrix(sample(c(0, 0.5, 0.02), n_loci * n_patients, TRUE), n_loci, n_patients)
    X <- base[, rep(seq_len(n_patients), each = per_patient)] +
        matrix(rnorm(n_loci * n_patients * per_patient, 0, 0.03), n_loci)
    X <- round(pmin(pmax(X, 0), 0.5), 5)
    X[, 4] <- X[, 1]
    X[, 9] <- round(runif(n_loci, 0, 0.5), 5)
    X[runif(length(X)) < 0.05] <- NA
    X
}
