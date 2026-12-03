# Shared helpers for the fingerprint scaling tests. Run every test from the repo root:
#   ~/miniforge/envs/fp-scaling/bin/Rscript tests/fingerprint_scaling/test_<name>.R
# Tests write only under tempdir(), which R removes when it exits.
suppressPackageStartupMessages(library(data.table))

if (!file.exists("modules/msk/fingerprint/combine/main.nf")) stop("Run the tests from the repo root")

RSCRIPT <- file.path(R.home("bin"), "Rscript")
BIN <- list(
    combine     = "modules/msk/fingerprint/combine/resources/usr/bin/complete_FP_table.R",
    correlation = "modules/msk/fingerprint/correlation/resources/usr/bin/plot_gbcm.R",
    mislabels   = "modules/msk/fingerprint/mislabels/resources/usr/bin/unexpected_match_mismatch.R"
)
REF <- list(
    combine     = "tests/fingerprint_scaling/reference/complete_FP_table_0.1.0.R",
    correlation = "tests/fingerprint_scaling/reference/plot_gbcm_0.2.0.R",
    mislabels   = "tests/fingerprint_scaling/reference/unexpected_match_mismatch_0.1.0.R"
)

n_failed <- 0L
check <- function(desc, ok) {
    if (isTRUE(ok)) {
        cat("PASS", desc, "\n")
    } else {
        cat("FAIL", desc, "\n")
        n_failed <<- n_failed + 1L
    }
}
finish <- function() {
    if (n_failed > 0L) {
        cat(n_failed, "check(s) failed\n")
        quit(save = "no", status = 1)
    }
    cat("all checks passed\n")
}

# Runs an R script with the same Rscript, in `wd` if given. Returns the exit
# status and the combined stdout/stderr lines.
run <- function(script, args, wd = NULL) {
    script <- normalizePath(script)
    if (!is.null(wd)) {
        old <- setwd(wd)
        on.exit(setwd(old))
    }
    out <- suppressWarnings(system2(RSCRIPT, c(script, args), stdout = TRUE, stderr = TRUE))
    status <- attr(out, "status")
    list(status = if (is.null(status)) 0L else status, output = out)
}

# system2() doesn't quote arguments, so directory names keep to [A-Za-z0-9_].
new_dir <- function(name) {
    d <- file.path(tempdir(), gsub("[^A-Za-z0-9]+", "_", name))
    dir.create(d, recursive = TRUE, showWarnings = FALSE)
    normalizePath(d)
}

same_bytes <- function(a, b) {
    file.exists(a) && file.exists(b) && file.size(a) == file.size(b) &&
        identical(readBin(a, "raw", file.size(a)), readBin(b, "raw", file.size(b)))
}

# Same NA positions, and every other value within `tol`.
close_enough <- function(a, b, tol) {
    a <- unname(as.matrix(a)); b <- unname(as.matrix(b))
    identical(dim(a), dim(b)) && identical(is.na(a), is.na(b)) &&
        (all(is.na(a)) || max(abs(a - b), na.rm = TRUE) < tol)
}

read_tab <- function(path) as.matrix(read.csv(path, header = TRUE, sep = "\t", check.names = FALSE))

# Page count of a PDF written by R's pdf() or cairo_pdf().
pdf_pages <- function(path) {
    x <- suppressWarnings(readLines(path, warn = FALSE))
    sum(grepl("/Type\\s*/Page(?![s])", x, perl = TRUE, useBytes = TRUE))
}

# Width and height from a PNG's IHDR chunk.
png_dims <- function(path) {
    b <- as.integer(readBin(path, "raw", 24))
    c(width = sum(b[17:20] * 256^(3:0)), height = sum(b[21:24] * 256^(3:0)))
}
