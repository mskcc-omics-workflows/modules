# Checks for complete_FP_table.R 0.2.0: the wide table must match 0.1.0 byte
# for byte, and the binary hand-off must agree with it.
source("tests/fingerprint_scaling/helpers.R")
source("tests/fingerprint_scaling/synthetic.R")

compare_with_reference <- function(label, sample_ids, patients, zero_pass = integer(0),
                                   extra_args = character(0), seed = 1L) {
    d <- new_dir(paste0("combine_", label))
    input <- make_fp_set(d, sample_ids, patients, seed = seed, zero_pass = zero_pass)
    mapper <- file.path(d, "mapper.tsv")
    old_w <- new_dir(paste0("combine_", label, "_old"))
    new_w <- new_dir(paste0("combine_", label, "_new"))
    old <- run(REF$combine, c("-i", input, "-l", mapper, extra_args), wd = old_w)
    new <- run(BIN$combine, c("-i", input, "-l", mapper, "-p", "batch", "-t", "2", extra_args), wd = new_w)
    check(paste(label, "- 0.1.0 runs"), old$status == 0)
    check(paste(label, "- 0.2.0 runs"), new$status == 0)
    txt <- list.files(old_w, pattern = "DPfilter_ALL_FP\\.txt$")
    check(paste(label, "- wide table byte-identical to 0.1.0"),
          length(txt) == 1 && same_bytes(file.path(old_w, txt), file.path(new_w, txt)))
    list(dir = new_w, txt = file.path(new_w, txt), input = input, mapper = mapper)
}

check_handoff <- function(label, res) {
    wide <- fread(res$txt, sep = "\t", na.strings = "NA")
    vaf_cols <- grep("^VAF_", names(wide), value = TRUE)
    txt_vaf <- as.matrix(wide[, lapply(.SD, as.numeric), .SDcols = vaf_cols])
    samples <- fread(file.path(res$dir, "batch_samples.tsv"), sep = "\t",
                     colClasses = c(sample = "character", patient = "character"))
    bin_file <- file.path(res$dir, "batch_vaf.bin")
    bin <- matrix(readBin(bin_file, "double", n = file.size(bin_file) / 8, size = 8, endian = "little"), nrow(wide))
    check(paste(label, "- samples.tsv follows the table's column order"), identical(paste0("VAF_", samples$sample), vaf_cols))
    check(paste(label, "- one binary column per sample"), ncol(bin) == nrow(samples))
    check(paste(label, "- binary matrix agrees with the table"), close_enough(bin, txt_vaf, 1e-12))
    check(paste(label, "- n_loci_passing counts observed loci"),
          identical(as.integer(samples$n_loci_passing), as.integer(colSums(!is.na(bin)))))
    check(paste(label, "- index runs 1..n"), identical(as.integer(samples$index), seq_len(nrow(samples))))
    samples
}

set.seed(99)
ids_a <- sample(c(paste0("S", 1:15), paste0("s", 1:10), paste0("t_", 1:10), "Zed", "alpha", "M3", "m3", "x.1"))
pats_a <- sample(rep(c("P10", "P2", "p3", "P4", "007"), length.out = length(ids_a)))
a <- compare_with_reference("character ids", ids_a, pats_a, zero_pass = 7L)
sa <- check_handoff("character ids", a)
check("a sample with no passing loci is left out", !(ids_a[7] %in% sa$sample))

b <- compare_with_reference("numeric ids", as.character(101:112), as.character(rep(1:4, 3)), seed = 2L)
check_handoff("numeric ids", b)

compare_with_reference("depth 0", ids_a[1:12], pats_a[1:12], extra_args = c("-d", "0"), seed = 3L)

# --depth_filter is an integer now: passing the default explicitly changes nothing.
dd <- new_dir("combine_depth")
input <- make_fp_set(dd, ids_a[1:12], pats_a[1:12], seed = 4L)
w1 <- new_dir("combine_depth_default"); w2 <- new_dir("combine_depth_20"); w3 <- new_dir("combine_threads_3")
r1 <- run(BIN$combine, c("-i", input, "-l", file.path(dd, "mapper.tsv")), wd = w1)
r2 <- run(BIN$combine, c("-i", input, "-l", file.path(dd, "mapper.tsv"), "-d", "20"), wd = w2)
r3 <- run(BIN$combine, c("-i", input, "-l", file.path(dd, "mapper.tsv"), "-t", "3"), wd = w3)
check("-d 20 gives the default table", r1$status == 0 && r2$status == 0 &&
      same_bytes(file.path(w1, "20DPfilter_ALL_FP.txt"), file.path(w2, "20DPfilter_ALL_FP.txt")))
check("1 and 3 threads give identical outputs", r3$status == 0 && all(vapply(
    c("20DPfilter_ALL_FP.txt", "batch_vaf.bin", "batch_samples.tsv"),
    function(f) same_bytes(file.path(w1, f), file.path(w3, f)), logical(1))))

# Every input problem is reported together, before any sample is read.
bad <- new_dir("combine_bad")
input <- make_fp_set(bad, c("A", "B", "C"), c("p", "p", "q"), seed = 5L)
tab <- fread(input)
tab$sample_id[2] <- "A"
tab$genome_build[3] <- "hg17"
tab <- rbind(tab, data.table(sample_id = "D", genome_build = "hg19", fp_tsv = file.path(bad, "missing.tsv"), patient = "q"))
fwrite(tab, file.path(bad, "bad_input.tsv"), sep = "\t")
r <- run(BIN$combine, c("-i", file.path(bad, "bad_input.tsv"), "-l", file.path(bad, "mapper.tsv")), wd = bad)
check("invalid input exits non-zero", r$status != 0)
check("duplicate sample reported", any(grepl("Duplicate sample_id: A", r$output, fixed = TRUE)))
check("unknown build reported", any(grepl("Genome build not recognized: hg17", r$output, fixed = TRUE)))
check("missing file reported", any(grepl("File does not exist: .*missing\\.tsv", r$output)))

m <- fread(file.path(bad, "mapper.tsv"))
dup <- copy(m[1]); dup$GRCH38_POS <- dup$GRCH38_POS + 1L
fwrite(rbind(m, dup), file.path(bad, "dup_mapper.tsv"), sep = "\t")
r <- run(BIN$combine, c("-i", input, "-l", file.path(bad, "dup_mapper.tsv")), wd = bad)
check("a loci map that isn't one-to-one exits non-zero", r$status != 0 && any(grepl("one-to-one", r$output)))

finish()
