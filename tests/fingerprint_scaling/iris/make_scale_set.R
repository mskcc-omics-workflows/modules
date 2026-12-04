# Generates a synthetic fingerprint set at the real panel size for the IRIS
# scale test: <out>/mapper.tsv, <out>/fp_<i>.tsv, <out>/input.tsv, <out>/sheet.csv.
# Usage: Rscript make_scale_set.R <out_dir> <n_samples> [threads]
script_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)))
source(file.path(script_dir, "synthetic.R"))
suppressPackageStartupMessages(library(parallel))

a <- commandArgs(TRUE)
out <- a[1]; n <- as.integer(a[2]); threads <- if (length(a) >= 3) as.integer(a[3]) else 8L
dir.create(out, recursive = TRUE, showWarnings = FALSE)
mapper <- write_mapper(file.path(out, "mapper.tsv"), 18517L)
ids <- sprintf("syn%06d", seq_len(n))
patients <- sprintf("pt%06d", (seq_len(n) - 1L) %/% 3L + 1L)
builds <- rep(c("GRCh37", "GRCh38"), length.out = n)
files <- file.path(normalizePath(out), paste0("fp_", seq_len(n), ".tsv"))
invisible(mclapply(seq_len(n), function(i) {
    set.seed(i)
    write_fp(files[i], ids[i], mapper, builds[i])
    NULL
}, mc.cores = threads))
fwrite(data.table(sample_id = ids, genome_build = builds, fp_tsv = files, patient = patients),
       file.path(out, "input.tsv"), sep = "\t")
write.csv(data.frame(sample = ids, patient = patients, is_donor = "false"), file.path(out, "sheet.csv"),
          row.names = FALSE, quote = FALSE)
cat("wrote", n, "samples to", out, "\n")
