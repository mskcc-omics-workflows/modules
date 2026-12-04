# Checks for unexpected_match_mismatch.R 0.2.0: byte-identical .txt output to
# 0.1.0, the same results from the matrices and from the pair list, and the
# new size limits.
source("tests/fingerprint_scaling/helpers.R")
source("tests/fingerprint_scaling/synthetic.R")

write_matrices <- function(dir, prefix, r, o) {
    write.table(r, file.path(dir, paste0(prefix, "_correlations.tab")), sep = "\t")
    write.table(o, file.path(dir, paste0(prefix, "_observations.tab")), sep = "\t")
}
write_sheet <- function(path, samples, patients, donor = rep("false", length(samples))) {
    write.csv(data.frame(sample = samples, patient = patients, is_donor = donor), path, row.names = FALSE, quote = FALSE)
}
stats_lines <- function(output) grep("pairs=", output, value = TRUE)

# Old and new on the same matrices: the .txt files must match byte for byte.
compare_with_reference <- function(label, dir, prefix, sheet) {
    old_w <- new_dir(paste0("mis_", label, "_old")); new_w <- new_dir(paste0("mis_", label, "_new"))
    common <- c("-i", sheet, "-c", file.path(dir, paste0(prefix, "_correlations.tab")),
                "-n", file.path(dir, paste0(prefix, "_observations.tab")))
    old <- run(REF$mislabels, c("-r", label, "-o", old_w, common))
    new <- run(BIN$mislabels, c("-r", label, "-o", new_w, common))
    check(paste(label, "- 0.1.0 runs"), old$status == 0)
    check(paste(label, "- 0.2.0 runs"), new$status == 0)
    for (f in c("_unexpected_match.txt", "_unexpected_mismatch.txt")) {
        check(paste(label, "-", f, "byte-identical to 0.1.0"), same_bytes(file.path(old_w, paste0(label, f)), file.path(new_w, paste0(label, f))))
    }
    check(paste(label, "- page counter reads 3 pages from a 0.1.0 PDF"), pdf_pages(file.path(old_w, paste0(label, "_unexpected_match.pdf"))) == 3)
    list(old = old_w, new = new_w, output = new$output)
}

# Probe 1: unsorted names, a mismatch, two cross-patient matches, one of them with
# a sample missing from the sheet.
set.seed(3)
probe <- new_dir("mis_probe")
s <- c("zeta", "alpha", "Mid", "beta", "gamma", "orphan")
pat <- c("p1", "p1", "p2", "p2", "p3", NA)
r <- matrix(runif(36, -0.2, 0.3), 6); r <- (r + t(r)) / 2; diag(r) <- 1
r[1, 2] <- r[2, 1] <- 0.95; r[3, 4] <- r[4, 3] <- 0.30
r[5, 1] <- r[1, 5] <- 0.88; r[6, 2] <- r[2, 6] <- 0.91
dimnames(r) <- list(s, s)
o <- matrix(sample(50:200, 36, TRUE), 6); o <- o + t(o); dimnames(o) <- list(s, s)
write_matrices(probe, "p", r, o)
write_sheet(file.path(probe, "sheet.csv"), s[!is.na(pat)], pat[!is.na(pat)])
p1 <- compare_with_reference("probe", probe, "p", file.path(probe, "sheet.csv"))
match_lines <- readLines(file.path(p1$new, "probe_unexpected_match.txt"))
check("sample missing from the sheet is left out", !any(grepl("orphan", match_lines)) && !any(grepl("^NA\t", match_lines)))

# Probe 2: many flagged pairs and names that sort differently in C order.
set.seed(5)
many <- new_dir("mis_many")
s <- c("s10", "S2", "b_1", "a-9", "Zed", "s1", "m3", "M3", "x", "aa", "A", "b")
r <- matrix(runif(144, 0.3, 0.99), 12); r <- (r + t(r)) / 2; diag(r) <- 1; dimnames(r) <- list(s, s)
o <- matrix(60L, 12, 12, dimnames = list(s, s))
write_matrices(many, "m", r, o)
write_sheet(file.path(many, "sheet.csv"), s, paste0("q", seq_along(s) %% 4))
compare_with_reference("many", many, "m", file.path(many, "sheet.csv"))

# Matrix mode and pair-list mode on the same samples give the same results.
X <- make_patient_matrix()
n <- ncol(X)
names_eq <- sprintf("smp%02d", seq_len(n))
pats_eq <- rep(paste0("pt", 1:8), each = 3)
eq <- new_dir("mis_eq_in")
write_vaf_input(eq, X, names_eq, pats_eq)
write_sheet(file.path(eq, "sheet.csv"), names_eq, pats_eq, ifelse(pats_eq == "pt5", "true", "false"))
corr_in <- c("--vaf_bin", file.path(eq, "in_vaf.bin"), "--samples", file.path(eq, "in_samples.tsv"), "--block_size", "5")
full_w <- new_dir("mis_eq_full"); pair_w <- new_dir("mis_eq_pairs")
check("correlation, full mode", run(BIN$correlation, c(corr_in, "-o", full_w, "-p", "eq", "--max_heatmap_samples", "1"))$status == 0)
check("correlation, pair mode", run(BIN$correlation, c(corr_in, "-o", pair_w, "-p", "eq", "--max_matrix_samples", "2"))$status == 0)

mm_w <- new_dir("mis_eq_matrix_out"); pm_w <- new_dir("mis_eq_pair_out")
mm <- run(BIN$mislabels, c("-r", "eq", "-o", mm_w, "-i", file.path(eq, "sheet.csv"),
                           "-c", file.path(full_w, "eq_correlations.tab"), "-n", file.path(full_w, "eq_observations.tab"),
                           "-s", file.path(full_w, "eq_summary.tsv")))
pm <- run(BIN$mislabels, c("-r", "eq", "-o", pm_w, "-i", file.path(eq, "sheet.csv"),
                           "-p", file.path(pair_w, "eq_pairs.tsv.gz"), "-s", file.path(pair_w, "eq_summary.tsv")))
check("mislabels, matrix mode", mm$status == 0)
check("mislabels, pair mode", pm$status == 0)
for (f in c("eq_unexpected_match.txt", "eq_unexpected_mismatch.txt")) {
    check(paste(f, "identical in both modes"), same_bytes(file.path(mm_w, f), file.path(pm_w, f)))
}
check("the planted match is flagged", any(grepl("smp04", readLines(file.path(mm_w, "eq_unexpected_match.txt")))))
check("the planted mismatch is flagged", any(grepl("smp09", readLines(file.path(mm_w, "eq_unexpected_mismatch.txt")))))
check("histogram and pool stats identical in both modes", length(stats_lines(mm$output)) == 2 &&
      identical(stats_lines(mm$output), stats_lines(pm$output)))
got <- read_tab(file.path(full_w, "eq_correlations.tab"))
same_pairs <- sum(upper.tri(got) & outer(pats_eq, pats_eq, "==") & !is.na(got))
check("self-comparisons are not counted", any(grepl(paste0("^unexpected_mismatch pairs=", same_pairs, " "), stats_lines(mm$output))))
check("matrix mode: 3-page PDFs", pdf_pages(file.path(mm_w, "eq_unexpected_match.pdf")) == 3 &&
      pdf_pages(file.path(mm_w, "eq_unexpected_mismatch.pdf")) == 3)
check("pair mode: match PDF has only the histogram", pdf_pages(file.path(pm_w, "eq_unexpected_match.pdf")) == 1)
check("pair mode: mismatch PDF keeps its scatter pages", pdf_pages(file.path(pm_w, "eq_unexpected_mismatch.pdf")) == 3)

lim_w <- new_dir("mis_eq_limit")
lim <- run(BIN$mislabels, c("-r", "eq", "-o", lim_w, "-i", file.path(eq, "sheet.csv"),
                            "-c", file.path(full_w, "eq_correlations.tab"), "-n", file.path(full_w, "eq_observations.tab"),
                            "--max_scatter_samples", "3"))
check("scatter limit: histogram-only PDFs", lim$status == 0 &&
      pdf_pages(file.path(lim_w, "eq_unexpected_match.pdf")) == 1 && pdf_pages(file.path(lim_w, "eq_unexpected_mismatch.pdf")) == 1)
check("scatter limit doesn't change the tables", same_bytes(file.path(lim_w, "eq_unexpected_match.txt"), file.path(mm_w, "eq_unexpected_match.txt")))

# No same-patient pairs at all.
empty <- new_dir("mis_empty")
r <- matrix(c(1, 0.98, 0.98, 1), 2, dimnames = list(c("u", "v"), c("u", "v")))
write_matrices(empty, "e", r, matrix(30, 2, 2, dimnames = dimnames(r)))
write_sheet(file.path(empty, "sheet.csv"), c("u", "v"), c("1", "2"))
re <- run(BIN$mislabels, c("-r", "e", "-o", empty, "-i", file.path(empty, "sheet.csv"),
                           "-c", file.path(empty, "e_correlations.tab"), "-n", file.path(empty, "e_observations.tab")))
check("a group with no same-patient pairs runs", re$status == 0)
check("its mismatch table is the header only", length(readLines(file.path(empty, "e_unexpected_mismatch.txt"))) == 1)
check("its mismatch PDF exists", pdf_pages(file.path(empty, "e_unexpected_mismatch.pdf")) >= 1)

# 0.1.0 byte-identity with donors. read.csv keeps the true/false column as text, so
# "true" matches in both versions; the "unknown" values are only a non-donor filler.
donor_flags <- ifelse(seq_along(s) %% 3 == 0, "true", "unknown")
write_sheet(file.path(many, "donor_sheet.csv"), s, paste0("q", seq_along(s) %% 4), donor_flags)
dn <- compare_with_reference("donor", many, "m", file.path(many, "donor_sheet.csv"))
check("donor case: Donor Present is reported", any(grepl("Donor Present", readLines(file.path(dn$new, "donor_unexpected_match.txt")))))

# A blank patient means "no patient": the sample is dropped, as in 0.1.0, not pooled with
# other blanks. c correlates highly with everything, so a shared blank patient would show.
blank <- new_dir("mis_blank")
s <- c("a", "b", "c", "d")
r <- matrix(0.05, 4, 4, dimnames = list(s, s)); diag(r) <- 1
r["a", "b"] <- r["b", "a"] <- 0.30
r["c", c("a", "b", "d")] <- r[c("a", "b", "d"), "c"] <- 0.95
write_matrices(blank, "b", r, matrix(80, 4, 4, dimnames = dimnames(r)))
write_sheet(file.path(blank, "sheet.csv"), s, c("1", "1", "", "2"))
bl <- compare_with_reference("blank", blank, "b", file.path(blank, "sheet.csv"))
check("blank patient: the sample is left out of the tables",
      !any(grepl("(^|\t)c(\t|$)", readLines(file.path(bl$new, "blank_unexpected_match.txt")))))
blank_pairs <- file.path(blank, "bp_pairs.tsv.gz")
con <- gzfile(blank_pairs, "w")
writeLines(c("Sample1\tSample2\tCorrelation\tObservation",
             "a\tb\t0.3\t80", "a\tc\t0.95\t80", "b\tc\t0.95\t80", "c\td\t0.95\t80"), con)
close(con)
blank_summary <- file.path(blank, "bp_summary.tsv")
writeLines(c("category\tbin\tcount", "n_samples\t\t4"), blank_summary)
bpm <- new_dir("mis_blank_pair")
bpr <- run(BIN$mislabels, c("-r", "blank", "-o", bpm, "-i", file.path(blank, "sheet.csv"), "-p", blank_pairs, "-s", blank_summary))
check("blank patient: pair mode runs", bpr$status == 0)
check("blank patient: the tables are the same in pair mode",
      same_bytes(file.path(bl$new, "blank_unexpected_match.txt"), file.path(bpm, "blank_unexpected_match.txt")) &&
      same_bytes(file.path(bl$new, "blank_unexpected_mismatch.txt"), file.path(bpm, "blank_unexpected_mismatch.txt")))

# Numeric-looking sample names keep their zeros. 0.1.0 fails on these, so there is no reference run.
num <- new_dir("mis_numeric")
s <- c("010", "002", "a1", "b1")
r <- matrix(0.05, 4, 4, dimnames = list(s, s)); diag(r) <- 1
r["010", "002"] <- r["002", "010"] <- 0.90
r["010", "a1"] <- r["a1", "010"] <- 0.20
write_matrices(num, "n", r, matrix(80, 4, 4, dimnames = dimnames(r)))
write_sheet(file.path(num, "sheet.csv"), s, c("7", "8", "7", "8"))
rn <- run(BIN$mislabels, c("-r", "n", "-o", num, "-i", file.path(num, "sheet.csv"),
                           "-c", file.path(num, "n_correlations.tab"), "-n", file.path(num, "n_observations.tab")))
check("numeric-looking names: runs", rn$status == 0)
check("numeric-looking names: 010 and 002 are in the match table",
      any(grepl("^010\t002\t|^002\t010\t", readLines(file.path(num, "n_unexpected_match.txt")))))
check("numeric-looking names: 010 is in the mismatch table",
      any(grepl("010", readLines(file.path(num, "n_unexpected_mismatch.txt")))))

# Pair mode with a sample missing from the sheet: no crash, the sample is absent, and
# matrix mode gives the same tables.
gone <- "smp04"
keep <- names_eq != gone
write_sheet(file.path(eq, "sheet_missing.csv"), names_eq[keep], pats_eq[keep])
miss_p <- new_dir("mis_miss_pair"); miss_m <- new_dir("mis_miss_matrix")
mp <- run(BIN$mislabels, c("-r", "eq", "-o", miss_p, "-i", file.path(eq, "sheet_missing.csv"),
                           "-p", file.path(pair_w, "eq_pairs.tsv.gz"), "-s", file.path(pair_w, "eq_summary.tsv")))
mx <- run(BIN$mislabels, c("-r", "eq", "-o", miss_m, "-i", file.path(eq, "sheet_missing.csv"),
                           "-c", file.path(full_w, "eq_correlations.tab"), "-n", file.path(full_w, "eq_observations.tab")))
check("pair mode with a sample missing from the sheet runs", mp$status == 0 && mx$status == 0)
check("the missing sample is in neither table",
      !any(grepl(gone, c(readLines(file.path(miss_p, "eq_unexpected_match.txt")), readLines(file.path(miss_p, "eq_unexpected_mismatch.txt"))))))
check("the missing samples are counted in a message", any(grepl("1 of 24 samples are missing", mp$output)))
check("matrix and pair mode give the same tables with a missing sample",
      same_bytes(file.path(miss_p, "eq_unexpected_match.txt"), file.path(miss_m, "eq_unexpected_match.txt")) &&
      same_bytes(file.path(miss_p, "eq_unexpected_mismatch.txt"), file.path(miss_m, "eq_unexpected_mismatch.txt")))

# Scatter limit in pair mode, and the boundary: a group exactly at the limit is drawn.
lp_w <- new_dir("mis_limit_pair")
lp <- run(BIN$mislabels, c("-r", "eq", "-o", lp_w, "-i", file.path(eq, "sheet.csv"),
                           "-p", file.path(pair_w, "eq_pairs.tsv.gz"), "-s", file.path(pair_w, "eq_summary.tsv"),
                           "--max_scatter_samples", "3"))
check("pair mode, scatter limit below n: 1-page PDFs", lp$status == 0 &&
      pdf_pages(file.path(lp_w, "eq_unexpected_match.pdf")) == 1 && pdf_pages(file.path(lp_w, "eq_unexpected_mismatch.pdf")) == 1)
bm_w <- new_dir("mis_boundary_matrix"); bp_w <- new_dir("mis_boundary_pair")
bm <- run(BIN$mislabels, c("-r", "eq", "-o", bm_w, "-i", file.path(eq, "sheet.csv"),
                           "-c", file.path(full_w, "eq_correlations.tab"), "-n", file.path(full_w, "eq_observations.tab"),
                           "--max_scatter_samples", as.character(n)))
bp <- run(BIN$mislabels, c("-r", "eq", "-o", bp_w, "-i", file.path(eq, "sheet.csv"),
                           "-p", file.path(pair_w, "eq_pairs.tsv.gz"), "-s", file.path(pair_w, "eq_summary.tsv"),
                           "--max_scatter_samples", as.character(n)))
check("limit equal to n: matrix mode draws both scatter pages", bm$status == 0 &&
      pdf_pages(file.path(bm_w, "eq_unexpected_match.pdf")) == 3 && pdf_pages(file.path(bm_w, "eq_unexpected_mismatch.pdf")) == 3)
check("limit equal to n: pair mode draws the mismatch scatter pages", bp$status == 0 &&
      pdf_pages(file.path(bp_w, "eq_unexpected_mismatch.pdf")) == 3)
lo_w <- new_dir("mis_boundary_below")
lo <- run(BIN$mislabels, c("-r", "eq", "-o", lo_w, "-i", file.path(eq, "sheet.csv"),
                           "-c", file.path(full_w, "eq_correlations.tab"), "-n", file.path(full_w, "eq_observations.tab"),
                           "--max_scatter_samples", as.character(n - 1)))
check("limit one below n: histogram-only PDFs", lo$status == 0 &&
      pdf_pages(file.path(lo_w, "eq_unexpected_match.pdf")) == 1 && pdf_pages(file.path(lo_w, "eq_unexpected_mismatch.pdf")) == 1)

# An empty pair list (header only) runs and writes header-only tables.
ep_w <- new_dir("mis_empty_pairlist")
empty_pairs <- file.path(ep_w, "none_pairs.tsv.gz")
con <- gzfile(empty_pairs, "w"); writeLines("Sample1\tSample2\tCorrelation\tObservation", con); close(con)
ep <- run(BIN$mislabels, c("-r", "none", "-o", ep_w, "-i", file.path(eq, "sheet.csv"),
                           "-p", empty_pairs, "-s", file.path(pair_w, "eq_summary.tsv")))
check("an empty pair list runs", ep$status == 0)
check("an empty pair list writes header-only tables",
      length(readLines(file.path(ep_w, "none_unexpected_match.txt"))) == 1 &&
      length(readLines(file.path(ep_w, "none_unexpected_mismatch.txt"))) == 1)

# A summary without an n_samples row stops before anything is written.
ns_w <- new_dir("mis_no_nsamples")
sm <- fread(file.path(pair_w, "eq_summary.tsv"), sep = "\t", colClasses = "character", na.strings = "")
fwrite(sm[category != "n_samples"], file.path(ns_w, "bad_summary.tsv"), sep = "\t")
ns <- run(BIN$mislabels, c("-r", "ns", "-o", ns_w, "-i", file.path(eq, "sheet.csv"),
                           "-p", file.path(pair_w, "eq_pairs.tsv.gz"), "-s", file.path(ns_w, "bad_summary.tsv")))
check("a summary without n_samples exits non-zero", ns$status != 0)
check("and writes nothing", !file.exists(file.path(ns_w, "ns_unexpected_match.txt")) && !file.exists(file.path(ns_w, "ns_unexpected_match.pdf")))

# Scale: 2,000 samples in matrix mode. The scatter pages are skipped (--max_scatter_samples)
# because 2 million points per page is not what this checks. The .txt tables must be
# identical in matrix and pair mode, and identical to 0.1.0 on the same matrices.
set.seed(9)
n_big <- 2000L
n_loci <- 300L
n_pat <- n_big / 2
base <- matrix(runif(n_loci * n_pat), n_loci)
base[, 2 * (1:20)] <- base[, 2 * (1:20) - 1]  # 20 patients share a genotype with their neighbour
Xb <- base[, rep(seq_len(n_pat), each = 2)] + matrix(rnorm(n_loci * n_big, sd = 0.05), n_loci)
Xb <- pmin(pmax(Xb, 0), 1)
Xb[sample(length(Xb), 2000)] <- NA
names_big <- sprintf("smp%04d", seq_len(n_big))
pats_big <- rep(sprintf("pt%04d", seq_len(n_pat)), each = 2)
big <- new_dir("mis_scale_in")
write_vaf_input(big, Xb, names_big, pats_big)
write_sheet(file.path(big, "sheet.csv"), names_big, pats_big)
big_in <- c("--vaf_bin", file.path(big, "in_vaf.bin"), "--samples", file.path(big, "in_samples.tsv"), "--block_size", "500")
bf_w <- new_dir("mis_scale_full"); bpl_w <- new_dir("mis_scale_pairs")
check("scale: correlation, full mode", run(BIN$correlation, c(big_in, "-o", bf_w, "-p", "big", "--max_heatmap_samples", "1"))$status == 0)
check("scale: correlation, pair mode", run(BIN$correlation, c(big_in, "-o", bpl_w, "-p", "big", "--max_matrix_samples", "2"))$status == 0)
bm_out <- new_dir("mis_scale_matrix_out"); bp_out <- new_dir("mis_scale_pair_out"); bo_out <- new_dir("mis_scale_old_out")
t_new <- system.time(
    bmm <- run(BIN$mislabels, c("-r", "big", "-o", bm_out, "-i", file.path(big, "sheet.csv"),
                                "-c", file.path(bf_w, "big_correlations.tab"), "-n", file.path(bf_w, "big_observations.tab"),
                                "--max_scatter_samples", "100")))
cat("scale: 0.2.0 matrix mode took", round(t_new[["elapsed"]], 1), "seconds\n")
bpp <- run(BIN$mislabels, c("-r", "big", "-o", bp_out, "-i", file.path(big, "sheet.csv"),
                            "-p", file.path(bpl_w, "big_pairs.tsv.gz"), "-s", file.path(bpl_w, "big_summary.tsv"),
                            "--max_scatter_samples", "100"))
bold <- run(REF$mislabels, c("-r", "big", "-o", bo_out, "-i", file.path(big, "sheet.csv"),
                             "-c", file.path(bf_w, "big_correlations.tab"), "-n", file.path(bf_w, "big_observations.tab")))
check("scale: matrix mode finishes", bmm$status == 0)
check("scale: pair mode finishes", bpp$status == 0)
check("scale: 0.1.0 finishes", bold$status == 0)
check("scale: some matches are flagged", length(readLines(file.path(bm_out, "big_unexpected_match.txt"))) > 1)
for (f in c("big_unexpected_match.txt", "big_unexpected_mismatch.txt")) {
    check(paste("scale:", f, "identical in both modes"), same_bytes(file.path(bm_out, f), file.path(bp_out, f)))
    check(paste("scale:", f, "byte-identical to 0.1.0"), same_bytes(file.path(bm_out, f), file.path(bo_out, f)))
}
check("scale: stats lines identical in both modes", length(stats_lines(bmm$output)) == 2 &&
      identical(stats_lines(bmm$output), stats_lines(bpp$output)))

# Wrong combinations of inputs.
sheet <- file.path(empty, "sheet.csv")
check("no pair input exits non-zero", run(BIN$mislabels, c("-r", "x", "-o", empty, "-i", sheet))$status != 0)
check("both pair inputs exit non-zero", run(BIN$mislabels, c("-r", "x", "-o", empty, "-i", sheet,
      "-c", file.path(empty, "e_correlations.tab"), "-n", file.path(empty, "e_observations.tab"),
      "-p", file.path(pair_w, "eq_pairs.tsv.gz"), "-s", file.path(pair_w, "eq_summary.tsv")))$status != 0)
check("pairs without a summary exit non-zero", run(BIN$mislabels, c("-r", "x", "-o", empty, "-i", sheet,
      "-p", file.path(pair_w, "eq_pairs.tsv.gz")))$status != 0)

finish()
