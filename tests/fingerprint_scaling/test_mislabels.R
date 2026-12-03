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

# Wrong combinations of inputs.
sheet <- file.path(empty, "sheet.csv")
check("no pair input exits non-zero", run(BIN$mislabels, c("-r", "x", "-o", empty, "-i", sheet))$status != 0)
check("both pair inputs exit non-zero", run(BIN$mislabels, c("-r", "x", "-o", empty, "-i", sheet,
      "-c", file.path(empty, "e_correlations.tab"), "-n", file.path(empty, "e_observations.tab"),
      "-p", file.path(pair_w, "eq_pairs.tsv.gz"), "-s", file.path(pair_w, "eq_summary.tsv")))$status != 0)
check("pairs without a summary exit non-zero", run(BIN$mislabels, c("-r", "x", "-o", empty, "-i", sheet,
      "-p", file.path(pair_w, "eq_pairs.tsv.gz")))$status != 0)

finish()
