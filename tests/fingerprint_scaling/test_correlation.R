# Checks for plot_gbcm.R 0.3.0 against cor(), against 0.2.0, and between its
# own output modes.
source("tests/fingerprint_scaling/helpers.R")
source("tests/fingerprint_scaling/synthetic.R")

X <- make_edge_matrix()
n <- ncol(X)
sample_names <- sprintf("smp%02d", seq_len(n))
patients <- rep(paste0("pt", 1:9), each = 3)[seq_len(n)]
d <- new_dir("corr_in")
write_vaf_input(d, X, sample_names, patients)
input_args <- c("--vaf_bin", file.path(d, "in_vaf.bin"), "--samples", file.path(d, "in_samples.tsv"))

expected <- suppressWarnings(cor(X, use = "pairwise.complete.obs"))
diag(expected)[!is.na(diag(expected))] <- 1
expected_obs <- crossprod(!is.na(X)) * 1

# Full mode with small blocks, so most tiles are off the diagonal.
w <- new_dir("corr_full")
r <- run(BIN$correlation, c(input_args, "-o", w, "-p", "t1", "--block_size", "4"))
check("full mode runs", r$status == 0)
got <- read_tab(file.path(w, "t1_correlations.tab"))
got_obs <- read_tab(file.path(w, "t1_observations.tab"))
check("correlations match cor() within 1e-12", close_enough(got, expected, 1e-12))
check("observations match crossprod(!is.na(x))", identical(unname(got_obs) * 1, unname(expected_obs)))
check("matrix names are the sample names", identical(rownames(got), sample_names) && identical(colnames(got), sample_names))
check("heatmap pdf and html written", file.exists(file.path(w, "t1_extended.pdf")) && file.exists(file.path(w, "t1_extended.html")))
check("no overview when the heatmap is drawn", !file.exists(file.path(w, "t1_overview.png")))
check("no pair list in full mode", !file.exists(file.path(w, "t1_pairs.tsv.gz")))

w2 <- new_dir("corr_full_one_block")
r2 <- run(BIN$correlation, c(input_args, "-o", w2, "-p", "t1"))
check("block size doesn't change the results",
      r2$status == 0 && close_enough(read_tab(file.path(w2, "t1_correlations.tab")), got, 1e-14) &&
      same_bytes(file.path(w2, "t1_observations.tab"), file.path(w, "t1_observations.tab")))

# Same tables as 0.2.0, which reads the wide text table instead.
wide <- data.table(Loci_hg19 = paste0("1:", seq_len(nrow(X))), Loci_hg38 = paste0("1:", seq_len(nrow(X)) + 5L))
for (k in seq_len(n)) set(wide, j = paste0("VAF_", sample_names[k]), value = X[, k])
fwrite(wide, file.path(d, "wide.txt"), sep = "\t", na = "NA")
wo <- new_dir("corr_reference")
ro <- run(REF$correlation, c("-t", file.path(d, "wide.txt"), "-o", wo, "-p", "t1"))
check("0.2.0 reference runs", ro$status == 0)
check("observations.tab byte-identical to 0.2.0", same_bytes(file.path(wo, "t1_observations.tab"), file.path(w, "t1_observations.tab")))
check("correlations.tab within 1e-12 of 0.2.0", close_enough(read_tab(file.path(wo, "t1_correlations.tab")), got, 1e-12))

# Summary: counts of rounded correlations per category.
tally <- function(v) {
    b <- as.integer(round(round(v, 2) * 100)) + 101L
    b[is.na(b)] <- 202L
    tabulate(b, 202L)
}
same <- outer(patients, patients, "==")
upper <- upper.tri(got)
summary_tab <- fread(file.path(w, "t1_summary.tsv"), sep = "\t", colClasses = "character", na.strings = "")
want <- list(same_patient = tally(got[upper & same]), different_patient = tally(got[upper & !same]), self = tally(diag(got)))
for (k in names(want)) {
    check(paste("summary", k, "counts"), identical(as.numeric(summary_tab[category == k, count]), as.numeric(want[[k]])))
}
check("summary n_samples", identical(summary_tab[category == "n_samples", count], as.character(n)))
check("summary n_loci", identical(summary_tab[category == "n_loci", count], as.character(nrow(X))))
check("summary bins run -1.00..1.00, then NA",
      identical(summary_tab[category == "self", bin], c(sprintf("%.2f", seq(-100, 100) / 100), "NA")))

# Pair mode.
wp <- new_dir("corr_pairs")
rp <- run(BIN$correlation, c(input_args, "-o", wp, "-p", "t1", "--max_matrix_samples", "5", "--block_size", "4"))
check("pair mode runs", rp$status == 0)
check("no matrices in pair mode",
      !file.exists(file.path(wp, "t1_correlations.tab")) && !file.exists(file.path(wp, "t1_observations.tab")))
check("no heatmap in pair mode", !file.exists(file.path(wp, "t1_extended.pdf")))
check("overview drawn in pair mode", file.exists(file.path(wp, "t1_overview.png")))
pairs <- fread(text = readLines(gzfile(file.path(wp, "t1_pairs.tsv.gz"))), colClasses = c(Sample1 = "character", Sample2 = "character"))
keep <- which(upper & !is.na(got) & (same | got >= 0.195), arr.ind = TRUE)
check("pair list = every same-patient pair plus every pair >= 0.195",
      identical(sort(paste(pairs$Sample1, pairs$Sample2)), sort(paste(sample_names[keep[, 1]], sample_names[keep[, 2]]))))
idx <- cbind(pairs$Sample1, pairs$Sample2)
check("pair correlations match", nrow(pairs) > 0 && max(abs(pairs$Correlation - got[idx])) < 1e-12)
check("pair observations match", identical(as.numeric(pairs$Observation), as.numeric(got_obs[idx])))
check("summary is the same in both modes", same_bytes(file.path(wp, "t1_summary.tsv"), file.path(w, "t1_summary.tsv")))

# Binary matrices.
wb <- new_dir("corr_binary")
rb <- run(BIN$correlation, c(input_args, "-o", wb, "-p", "t1", "--binary_matrix", "--block_size", "4"))
f32_file <- file.path(wb, "t1_correlations.f32"); u16_file <- file.path(wb, "t1_observations.u16")
check("binary mode runs", rb$status == 0)
check("binary files are n x n", file.size(f32_file) == 4 * n * n && file.size(u16_file) == 2 * n * n)
f32 <- matrix(readBin(f32_file, "double", n * n, size = 4, endian = "little"), n)
u16 <- matrix(readBin(u16_file, "integer", n * n, size = 2, signed = FALSE, endian = "little"), n)
check("binary correlations match within float precision", close_enough(f32, got, 1e-6))
check("binary observations match", identical(u16, matrix(as.integer(got_obs), n)))

# Overview instead of the heatmap; tables still written below the matrix limit.
wv <- new_dir("corr_overview")
rv <- run(BIN$correlation, c(input_args, "-o", wv, "-p", "t1", "--max_heatmap_samples", "5"))
check("overview mode runs", rv$status == 0)
check("tables still written when only the heatmap is skipped", file.exists(file.path(wv, "t1_correlations.tab")))
check("no heatmap above the heatmap limit", !file.exists(file.path(wv, "t1_extended.pdf")))
check("overview is one pixel per sample plus margins", identical(png_dims(file.path(wv, "t1_overview.png")), c(width = n + 300, height = n + 120)))
wv2 <- new_dir("corr_overview_small")
rv2 <- run(BIN$correlation, c(input_args, "-o", wv2, "-p", "t1", "--max_heatmap_samples", "5", "--overview_max_px", "10", "--block_size", "4"))
check("overview is capped at --overview_max_px", rv2$status == 0 && identical(png_dims(file.path(wv2, "t1_overview.png")), c(width = 310, height = 130)))

# Pool filter: plots cover the pool, tables cover everyone.
wf <- new_dir("corr_filter")
rf <- run(BIN$correlation, c(input_args, "-o", wf, "-p", "smp1", "-f"))
check("pool filter runs", rf$status == 0)
check("pool filter keeps tables for every sample", nrow(read_tab(file.path(wf, "smp1_correlations.tab"))) == n)
check("pool filter writes pool-level plots", file.exists(file.path(wf, "smp1_pool.pdf")))

# A binary file that doesn't match the sample table is rejected.
short <- file.path(d, "short_vaf.bin")
writeBin(readBin(file.path(d, "in_vaf.bin"), "raw", file.size(file.path(d, "in_vaf.bin")) - 8), short)
rt <- run(BIN$correlation, c("--vaf_bin", short, "--samples", file.path(d, "in_samples.tsv"), "-o", new_dir("corr_bad"), "-p", "t1"))
check("truncated binary matrix exits non-zero", rt$status != 0)

finish()
