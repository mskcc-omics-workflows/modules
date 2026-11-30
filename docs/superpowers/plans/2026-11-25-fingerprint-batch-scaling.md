# Fingerprint batch scaling: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Run the all-samples path of `fingerprint_gbcms_batch` (`combine` → `correlation` → `mislabels`) on up to 50,000 samples × 18,517 loci, and wire the new size limits into TRACE.

**Architecture:**

- `complete_FP_table.R` fills a pre-allocated loci × samples matrix on parallel workers and writes it as a binary hand-off file, alongside an unchanged wide text table.
- `plot_gbcm.R` computes pairwise-complete Pearson correlations as BLAS matrix products over column blocks. It writes a summary, then either the full matrices or a pair list, plus optional binary matrices, then a heatmap or a PNG overview.
- `unexpected_match_mismatch.R` reads either the matrices or the pair list and summary. In both modes it produces byte-identical flagged-pair tables.

**Tech stack:**

- R 4.4 with `data.table`, `argparse`, `ggplot2`/`ggiraph`, and `parallel` from base R
- Nextflow DSL2
- nf-test 0.9.5
- TRACE (nf-core template 3.5.1)

**Spec:** `docs/superpowers/specs/2026-11-25-fingerprint-batch-scaling-design.md`. Read it first. It records every decision this plan implements.

---

## Ground rules for whoever executes this

- **Branches:**
  - `~/git/modules`: `feature/fingerprint_batch_scaling`, which was cut from `module/fingerprintparser`.
  - `~/git/trace_speedup`: `enhancement/fingerprint_batch_scaling`, which was cut from `origin/dev` and has **no upstream**.

  Check with `git -C <repo> branch --show-current` before every commit. Never commit to `module/fingerprintparser` or `dev`.

- **Pushing:** never push without asking the user first. Task 15 is an explicit stop.
- **No `rm` in Bash commands:** the user's hook blocks any command containing `rm ` (including `docker run --rm`). Tests write to R's `tempdir()`, which R cleans up itself. If something really needs deleting, ask the user.
- **Shell:** every Bash call runs in its own subshell, so `cd` does not carry over. Use `cd /Users/anoronha/git/modules && …` or `git -C`.
- **Data:** no real data anywhere, only the synthetic generators below. Never print patient or sample IDs from real files.
- **IRIS:** reach it only through `hpcgate`; never `ssh` or `scp`. If hpcgate says IRIS is unreachable, stop and tell the user.
- **Tool paths:**
  - R with every package the modules use: `~/miniforge/envs/fp-scaling/bin/Rscript`.
  - Nextflow 25.10.4, nf-test 0.9.5, Java and nf-core 3.2.0: `~/miniforge/envs/nf-core`.

  The nf-test commands below set `PATH` and `JAVA_HOME` inline.

- **The fingerprint nf-tests chain** `gbcms` → `vcfparser` → `combine` → …, and the docker profile runs `linux/amd64` images under emulation on this Mac. Allow several minutes per test file.

Define these once per shell call where needed:

```bash
RS=~/miniforge/envs/fp-scaling/bin/Rscript
NFENV="PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm"
```

## File map

**`~/git/modules`, created:**

| File                                                                    | Purpose                                                                                              |
| ----------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| `tests/fingerprint_scaling/helpers.R`                                   | Shared helpers: `run()`, `check()`, `same_bytes()`, `pdf_pages()`, `png_dims()` and the script paths |
| `tests/fingerprint_scaling/synthetic.R`                                 | Synthetic data: liftover map, fingerprint TSVs, binary VAF inputs, edge-case matrices                |
| `tests/fingerprint_scaling/reference/complete_FP_table_0.1.0.R`         | Frozen copy of the current script, used for characterization                                         |
| `tests/fingerprint_scaling/reference/plot_gbcm_0.2.0.R`                 | Frozen copy                                                                                          |
| `tests/fingerprint_scaling/reference/unexpected_match_mismatch_0.1.0.R` | Frozen copy                                                                                          |
| `tests/fingerprint_scaling/test_combine.R`                              | Checks for `complete_FP_table.R` 0.2.0                                                               |
| `tests/fingerprint_scaling/test_correlation.R`                          | Checks for `plot_gbcm.R` 0.3.0                                                                       |
| `tests/fingerprint_scaling/test_mislabels.R`                            | Checks for `unexpected_match_mismatch.R` 0.2.0                                                       |
| `tests/fingerprint_scaling/iris/blas_check.sbatch`                      | IRIS job that reports the container's BLAS library and its speed                                     |
| `tests/fingerprint_scaling/iris/make_scale_set.R`                       | Generates a synthetic set at real panel size on IRIS                                                 |
| `tests/fingerprint_scaling/iris/bundle_scale_test.sh`                   | Writes a self-contained scale-test job with the scripts embedded                                     |

**`~/git/modules`, modified:**

| File                                                                                                                                     | Change                                     |
| ---------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------ |
| `modules/msk/fingerprint/combine/resources/usr/bin/complete_FP_table.R`                                                                  | Rewritten as 0.2.0                         |
| `modules/msk/fingerprint/combine/main.nf`, `meta.yml`, `tests/main.nf.test`, `tests/main.nf.test.snap`                                   | New outputs, checksum pin                  |
| `modules/msk/fingerprint/correlation/resources/usr/bin/plot_gbcm.R`                                                                      | Rewritten as 0.3.0                         |
| `modules/msk/fingerprint/correlation/main.nf`, `meta.yml`, `tests/main.nf.test`, `tests/nextflow.config`, `tests/main.nf.test.snap`      | New inputs and outputs, large-cohort test  |
| `modules/msk/fingerprint/mislabels/resources/usr/bin/unexpected_match_mismatch.R`                                                        | Rewritten as 0.2.0                         |
| `modules/msk/fingerprint/mislabels/main.nf`, `meta.yml`, `tests/main.nf.test`, `tests/nextflow.config`, `tests/main.nf.test.snap`        | New input tuple, large-cohort test         |
| `subworkflows/msk/fingerprint_gbcms_batch/main.nf`, `meta.yml`, `tests/main.nf.test`, `tests/nextflow.config`, `tests/main.nf.test.snap` | Wiring, grouping, emits, large-cohort test |

**`~/git/trace_speedup`, modified:**

- `modules/msk/fingerprint/{combine,correlation,mislabels}/**`, `subworkflows/msk/fingerprint_gbcms_batch/**` and `modules.json`, all through `nf-core … update`
- `nextflow.config`, `nextflow_schema.json`, `conf/modules.config`, `docs/usage.md`, `CHANGELOG.md` and `tests/default.nf.test.snap`

---

### Task 0: Check the environment

**Files:** none

- [ ] **Step 1: Check the branches**

Run:

```bash
git -C /Users/anoronha/git/modules branch --show-current; git -C /Users/anoronha/git/trace_speedup branch --show-current
```

Expected: `feature/fingerprint_batch_scaling` and `enhancement/fingerprint_batch_scaling`.

- [ ] **Step 2: Check the R env**

Run:

```bash
~/miniforge/envs/fp-scaling/bin/Rscript -e 'for (p in c("argparse","data.table","dplyr","tidyverse","ggforce","ggiraph","htmlwidgets","reshape2","viridisLite","parallel")) stopifnot(requireNamespace(p, quietly = TRUE)); cat(R.version.string, "ok\n")'
```

Expected: `R version 4.4.3 (2025-02-28) ok`. If the env is missing, create it:

```bash
~/miniforge/bin/mamba create -y -n fp-scaling -c conda-forge -c bioconda r-base=4.4 r-argparse=2.3.1 r-data.table=1.17.8 r-dplyr=1.1.4 r-ggforce=0.5.0 r-ggiraph=0.8.12 r-gtools=3.9.5 r-htmlwidgets=1.6.4 r-plotly=4.11.0 r-plyr=1.8.9 r-reshape2=1.4.5 r-scales=1.4.0 r-tidyverse=2.0.0
```

- [ ] **Step 3: Check nf-test, Nextflow and Docker**

Run:

```bash
PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm bash -c 'nextflow -version | grep -i version; nf-test version | tail -1; nf-core --version | tail -1'; docker info --format '{{.ServerVersion}}'
```

Expected: Nextflow 25.10.4, nf-test 0.9.5, nf-core 3.2.0 and a Docker server version. If `nextflow` can't find Java, check that `JAVA_HOME/bin/java` exists, and stop and tell the user if it doesn't.

- [ ] **Step 4: Confirm the existing tests pass before any change**

Run:

```bash
cd /Users/anoronha/git/modules && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm nf-test test modules/msk/fingerprint/combine/tests/main.nf.test --profile docker
```

Expected: `SUCCESS: Executed 2 tests`. If it fails before any change, stop and report it. That's an environment problem, not something to fix here.

---

### Task 1: Check the container's BLAS library on IRIS (gate)

The spec makes this the first test. If the correlation container uses the reference BLAS, the matrix-multiplication method would be too slow, and the user must pick another container before going further.

**Files:**

- Create: `tests/fingerprint_scaling/iris/blas_check.sbatch`

- [ ] **Step 1: Write the job script**

```bash
#!/bin/bash
#SBATCH --job-name=fp_blas_check
#SBATCH --partition=cpushort
#SBATCH --cpus-per-task=8
#SBATCH --mem=16G
#SBATCH --time=00:45:00
#SBATCH --output=fp_blas_check_%j.log
# Reports which BLAS library the fingerprint correlation container uses, and how
# fast it multiplies matrices shaped like one block of the real panel.
set -euo pipefail
export SINGULARITY_CACHEDIR=${SINGULARITY_CACHEDIR:-$PWD/singularity_cache}
mkdir -p "$SINGULARITY_CACHEDIR"
IMG=docker://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-ggforce_pruned:5c045bc9fea1dbd5
singularity exec "$IMG" bash -c 'ls -l /opt/conda/lib/libblas* /opt/conda/lib/liblapack* 2>/dev/null; ls /opt/conda/conda-meta | grep -iE "blas|openblas|mkl|netlib" || true'
for t in 1 8; do
    OPENBLAS_NUM_THREADS=$t OMP_NUM_THREADS=$t MKL_NUM_THREADS=$t singularity exec "$IMG" Rscript -e '
        si <- sessionInfo(); cat("BLAS:", si$BLAS, "\nLAPACK:", si$LAPACK, "\n")
        set.seed(1); X <- matrix(runif(18517 * 2000), 18517)
        cat("threads", Sys.getenv("OPENBLAS_NUM_THREADS"), "crossprod 18517x2000 seconds:", system.time(crossprod(X))[["elapsed"]], "\n")'
done
```

- [ ] **Step 2: Submit it through hpcgate**

Run `hpcgate --help` once to confirm the subcommand syntax, then:

```bash
hpcgate run "mkdir -p /data1/core005/noronhaa/fp_scaling"
hpcgate submit --local /Users/anoronha/git/modules/tests/fingerprint_scaling/iris/blas_check.sbatch -D /data1/core005/noronhaa/fp_scaling
```

Expected: a SLURM job ID. Follow it with `hpcgate status` and read the log with `hpcgate tail /data1/core005/noronhaa/fp_scaling/fp_blas_check_<jobid>.log`.

- [ ] **Step 3: Decide**

The test passes if **both** of these hold:

- the `conda-meta` listing or the `libblas` symlink names OpenBLAS (or MKL);
- the 1-thread `crossprod` takes under 20 seconds.

The 8-thread run should be clearly faster than the 1-thread run. Record the lines `BLAS:`, the two timings, and the `conda-meta` match in the spec under `## Testing` item 1, as a sentence starting "Measured 2026-…:".

If the test doesn't pass, **stop**. Tell the user which BLAS library was found and the timings, and ask which container to use. Don't change containers on your own.

- [ ] **Step 4: Commit**

```bash
cd /Users/anoronha/git/modules && git add tests/fingerprint_scaling/iris/blas_check.sbatch docs/superpowers/specs/2026-11-25-fingerprint-batch-scaling-design.md && git commit -m "test: IRIS BLAS check for the fingerprint correlation container"
```

---

### Task 2: Test harness and frozen reference scripts

**Files:**

- Create: `tests/fingerprint_scaling/helpers.R`, `tests/fingerprint_scaling/synthetic.R`
- Create: the three `tests/fingerprint_scaling/reference/*` files

- [ ] **Step 1: Freeze the current scripts**

These are the versions on `module/fingerprintparser` at the spec commit. The characterization tests compare against them.

```bash
cd /Users/anoronha/git/modules && mkdir -p tests/fingerprint_scaling/reference && \
git show ec7c394:modules/msk/fingerprint/combine/resources/usr/bin/complete_FP_table.R > tests/fingerprint_scaling/reference/complete_FP_table_0.1.0.R && \
git show ec7c394:modules/msk/fingerprint/correlation/resources/usr/bin/plot_gbcm.R > tests/fingerprint_scaling/reference/plot_gbcm_0.2.0.R && \
git show ec7c394:modules/msk/fingerprint/mislabels/resources/usr/bin/unexpected_match_mismatch.R > tests/fingerprint_scaling/reference/unexpected_match_mismatch_0.1.0.R && \
grep -h '^# Version' tests/fingerprint_scaling/reference/*.R
```

Expected: `# Version: 0.1.0`, `# Version: 0.2.0`, `# Version: 0.1.0`.

- [ ] **Step 2: Write `tests/fingerprint_scaling/helpers.R`**

```r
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
```

- [ ] **Step 3: Write `tests/fingerprint_scaling/synthetic.R`**

```r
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
                     drop_frac = 0.05, extra = 3L) {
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
make_fp_set <- function(dir, sample_ids, patients, n_loci = 300L, seed = 1L, zero_pass = integer(0)) {
    set.seed(seed)
    mapper <- write_mapper(file.path(dir, "mapper.tsv"), n_loci)
    builds <- rep(c("hg19", "GRCh38", "grch37", "HG38"), length.out = length(sample_ids))
    files <- file.path(dir, paste0("fp_", seq_along(sample_ids), ".tsv"))
    for (i in seq_along(sample_ids)) {
        write_fp(files[i], sample_ids[i], mapper, builds[i], chr_prefix = i %% 3L == 0L, all_low = i %in% zero_pass)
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
```

- [ ] **Step 4: Smoke-test the harness**

Run:

```bash
cd /Users/anoronha/git/modules && ~/miniforge/envs/fp-scaling/bin/Rscript -e 'source("tests/fingerprint_scaling/helpers.R"); source("tests/fingerprint_scaling/synthetic.R"); d <- new_dir("smoke"); i <- make_fp_set(d, c("a","b"), c("p","q")); r <- run(REF$combine, c("-i", i, "-l", file.path(d, "mapper.tsv")), wd = d); check("reference combine runs", r$status == 0); check("wrote table", file.exists(file.path(d, "20DPfilter_ALL_FP.txt"))); finish()'
```

Expected: two `PASS` lines and `all checks passed`.

- [ ] **Step 5: Commit**

```bash
cd /Users/anoronha/git/modules && git add tests/fingerprint_scaling/helpers.R tests/fingerprint_scaling/synthetic.R tests/fingerprint_scaling/reference && git commit -m "test: harness and frozen reference scripts for fingerprint scaling"
```

---

### Task 3: `combine` tests (they fail first)

**Files:**

- Create: `tests/fingerprint_scaling/test_combine.R`

- [ ] **Step 1: Write the test**

```r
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
```

- [ ] **Step 2: Run it and confirm it fails**

Run: `cd /Users/anoronha/git/modules && ~/miniforge/envs/fp-scaling/bin/Rscript tests/fingerprint_scaling/test_combine.R`

Expected:

- `FAIL` lines for `batch_samples.tsv` (cannot open) or the 0.2.0 checks, and the run ends with `check(s) failed`.
- Only the 0.1.0 checks pass.
- `fread` may raise an error that stops the script on the missing `batch_samples.tsv`, which counts as a fail.

- [ ] **Step 3: Commit the failing test**

```bash
cd /Users/anoronha/git/modules && git add tests/fingerprint_scaling/test_combine.R && git commit -m "test: characterization checks for complete_FP_table.R 0.2.0"
```

---

### Task 4: Implement `complete_FP_table.R` 0.2.0

**Files:**

- Modify (full rewrite): `modules/msk/fingerprint/combine/resources/usr/bin/complete_FP_table.R`

- [ ] **Step 1: Replace the script**

The file stays executable; check with `ls -l` after writing.

```r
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
input_table <- fread(args$input_table, header = TRUE) %>% arrange(patient, sample_id)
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
genotype <- matrix(NA_integer_, n_loci, n_samples)
genotype_levels <- character(0)
n_pass <- integer(n_samples)

# Read in batches so the forked workers' results never all sit in memory at once.
batch_size <- threads * 64L
for (first in seq(1L, n_samples, by = batch_size)) {
    idx <- first:min(n_samples, first + batch_size - 1L)
    results <- mclapply(idx, function(i) read_sample(input_table$fp_tsv[i], input_table$genome_build[i]),
                        mc.cores = threads)
    for (k in seq_along(idx)) {
        res <- results[[k]]
        if (inherits(res, "try-error")) stop(res)
        i <- idx[k]
        vaf[res$row, i] <- res$vaf
        new_levels <- setdiff(unique(res$genotype[!is.na(res$genotype)]), genotype_levels)
        genotype_levels <- c(genotype_levels, new_levels)
        genotype[res$row, i] <- match(res$genotype, genotype_levels)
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
fwrite(data.table(index = seq_along(present), sample = samples, patient = input_table$patient[present],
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
for (k in seq_along(present)) {
    set(wide, j = paste0("Genotype_", samples[k]), value = genotype_levels[genotype[, present[k]]])
}
for (k in seq_along(present)) {
    set(wide, j = paste0("VAF_", samples[k]), value = format_column(vaf[, present[k]]))
}

out_file <- paste(args$analysis_folder, "/", args$depth_filter, "DPfilter_ALL_FP.txt", sep = "")
message(paste("Output file: ", out_file, sep = ""))
fwrite(wide, out_file, sep = "\t", quote = FALSE, na = "NA", col.names = TRUE)

message("FP file completed")
```

- [ ] **Step 2: Run the tests**

Run: `cd /Users/anoronha/git/modules && ~/miniforge/envs/fp-scaling/bin/Rscript tests/fingerprint_scaling/test_combine.R`

Expected: every line `PASS`, then `all checks passed`.

If "wide table byte-identical" fails, find the first difference with:

```bash
~/miniforge/envs/fp-scaling/bin/Rscript -e 'a <- readLines(commandArgs(TRUE)[1]); b <- readLines(commandArgs(TRUE)[2]); i <- which(a != b)[1]; cat("line", i, "\n"); x <- strsplit(a[i], "\t")[[1]]; y <- strsplit(b[i], "\t")[[1]]; j <- which(x != y)[1]; print(c(column = j, old = x[j], new = y[j]))' <old_dir>/20DPfilter_ALL_FP.txt <new_dir>/20DPfilter_ALL_FP.txt
```

The directories are printed nowhere, so add `cat(old_w, new_w, "\n")` temporarily in `compare_with_reference` while debugging, and remove it before committing. Fix the script, not the test.

- [ ] **Step 3: Check the file mode and commit**

```bash
cd /Users/anoronha/git/modules && ls -l modules/msk/fingerprint/combine/resources/usr/bin/complete_FP_table.R && git add modules/msk/fingerprint/combine/resources/usr/bin/complete_FP_table.R && git commit -m "feat(fingerprint/combine): fill a matrix in parallel and write a binary VAF hand-off (0.2.0)"
```

Expected: the mode shows `-rwxr-xr-x`.

---

### Task 5: `combine` module, `meta.yml` and nf-test

**Files:**

- Modify: `modules/msk/fingerprint/combine/main.nf`
- Modify: `modules/msk/fingerprint/combine/meta.yml`
- Modify: `modules/msk/fingerprint/combine/tests/main.nf.test`
- Modify: `modules/msk/fingerprint/combine/tests/main.nf.test.snap`, regenerated

- [ ] **Step 1: Add the checksum pin to the test first**

In `modules/msk/fingerprint/combine/tests/main.nf.test`, replace the `then` block of `test("sarscov2 - bam")` with the one below. The checksum is the current snapshot's value, so the wide table must not change.

```groovy
        then {
            assertAll(
                { assert process.success },
                { assert path(process.out.combined_fp_tsv[0][1]).md5 == "66113c255cf1f52e27802183764a406d" },
                { assert process.out.vaf_bin.size() == 1 },
                { assert process.out.samples_tsv.size() == 1 },
                { assert snapshot(process.out).match() }
            )
        }
```

- [ ] **Step 2: Run it and confirm it fails**

Run:

```bash
cd /Users/anoronha/git/modules && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm nf-test test modules/msk/fingerprint/combine/tests/main.nf.test --profile docker
```

Expected: FAIL, because `process.out.vaf_bin` doesn't exist yet.

- [ ] **Step 3: Replace `modules/msk/fingerprint/combine/main.nf`**

```groovy
process FINGERPRINT_COMBINE {
    tag "$meta.id"
    label 'process_single'

    conda "${moduleDir}/environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'docker://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-plyr_r-tidyverse:8c0daffb3624cb66':
        'community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-plyr_r-tidyverse:8c0daffb3624cb66' }"
        //'	oras://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-plyr_r-tidyverse:d96a65055f79744c':


    input:
    tuple val(meta), path(fp_tsv), val(sample), val(genome_build), val(patient)
    path(liftover_loci_mapping)

    output:
    tuple val(meta), path("*DPfilter_ALL_FP.txt")                      , emit: combined_fp_tsv
    tuple val(meta), path("*_vaf.bin")                                 , emit: vaf_bin
    tuple val(meta), path("*_samples.tsv")                             , emit: samples_tsv
    tuple val("${task.process}"), val('complete_FP_table.R'), val('0.2.0'), emit: versions_combine, topic: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id ?: 'batch'}"
    """
    declare -a fp_tsv_list
    declare -a sample_list
    declare -a genome_build_list
    declare -a patient_list
    fp_tsv_list=(${fp_tsv.join(' ')})
    sample_list=(${sample.join(' ')})
    genome_build_list=(${genome_build.join(' ')})
    patient_list=(${patient.join(' ')})
    echo -e "sample_id\tgenome_build\tfp_tsv\tpatient" > input.tsv
    for i in \$(seq 0 1 \$((\${#fp_tsv_list[@]}-1)) ) ; do
        fp_tsv=\${fp_tsv_list[i]}
        sample=\${sample_list[i]}
        genome=\${genome_build_list[i]}
        patient=\${patient_list[i]}
        echo -e "\$sample\t\$genome\t\$fp_tsv\t\$patient"
    done >> input.tsv

    complete_FP_table.R \\
        -i input.tsv \\
        -l $liftover_loci_mapping \\
        -p ${prefix} \\
        -t ${task.cpus} \\
        $args
    """

    stub:
    def args = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id ?: 'batch'}"

    """
    echo $args

    touch XDPfilter_ALL_FP.txt
    touch ${prefix}_vaf.bin
    touch ${prefix}_samples.tsv
    """
}
```

- [ ] **Step 4: Replace `modules/msk/fingerprint/combine/meta.yml`**

```yaml
# yaml-language-server: $schema=https://raw.githubusercontent.com/nf-core/modules/master/modules/meta-schema.json
name: "fingerprint_combine"
description: |
  A module to combine multiple fingerprint TSV files into a single comprehensive
  table, with optional liftover of loci coordinates. It also writes the VAFs as a
  binary matrix, with a sample table, for FINGERPRINT_CORRELATION.
keywords:
  - fingerprint
  - qc
  - loci
  - tsv
  - correlation
tools:
  - "complete_FP_table.R":
      description: "A custom R script to combine fingerprint TSV files"
      homepage: "https://github.com/mskcc-omics-workflows/modules/tree/main/modules/msk/fingerprint/combine/meta.yml"
      identifier: ""
input:
  - - meta:
        type: map
        description: |
          Groovy Map containing sample information
          e.g. [ id:'test' ]
    - fp_tsv:
        type: file
        description: |
          Fingerprint TSV files to be combined.
          Structure: [ val(sample), val(genome_build), path(fp_tsv) ]
        ontologies: []
    - sample:
        type: string
        description: Sample identifier corresponding to each fingerprint TSV file.
    - genome_build:
        type: string
        description:
          Genome build (e.g., hg19, hg38) corresponding to each fingerprint
          TSV file.
    - patient:
        type: string
        description: |
          Patient identifier for each fingerprint TSV file. It sets the column
          order (patient, then sample) and is written to the sample table.
  - - liftover_loci_mapping:
        type: file
        description: |
          A TSV file mapping original loci to liftover loci.
          Format: original_chr, original_pos, liftover_chr, liftover_pos
        pattern: "*.tsv"
        ontologies:
          - edam: http://edamontology.org/format_3475 # TSV
output:
  combined_fp_tsv:
    - - meta:
          type: map
          description: |
            Groovy Map containing sample information
            e.g. [ id:'test' ]
      - "*DPfilter_ALL_FP.txt":
          type: file
          description: Wide table combining all input fingerprint TSV files.
          pattern: "*DPfilter_ALL_FP.txt"
          ontologies:
            - edam: http://edamontology.org/format_3750 # TSV
  vaf_bin:
    - - meta:
          type: map
          description: |
            Groovy Map containing sample information
            e.g. [ id:'test' ]
      - "*_vaf.bin":
          type: file
          description: |
            VAFs as a loci x samples matrix of little-endian float64 values,
            column-major, rows in the same order as the wide table, NA where a
            locus failed the depth filter or is missing.
          pattern: "*_vaf.bin"
  samples_tsv:
    - - meta:
          type: map
          description: |
            Groovy Map containing sample information
            e.g. [ id:'test' ]
      - "*_samples.tsv":
          type: file
          description: |
            One row per column of the binary matrix, with columns index, sample,
            patient and n_loci_passing.
          pattern: "*_samples.tsv"
          ontologies:
            - edam: http://edamontology.org/format_3475 # TSV
  versions_combine:
    - - ${task.process}:
          type: string
          description: The name of the process
      - complete_FP_table.R:
          type: string
          description: The name of the tool
      - 0.2.0:
          type: string
          description: Version of the custom script
authors:
  - "@anoronh4"
maintainers:
  - "@anoronh4"
```

- [ ] **Step 5: Regenerate the snapshot and review it**

Run:

```bash
cd /Users/anoronha/git/modules && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm nf-test test modules/msk/fingerprint/combine/tests/main.nf.test --profile docker --update-snapshot && git diff --stat modules/msk/fingerprint/combine/tests/main.nf.test.snap && git diff modules/msk/fingerprint/combine/tests/main.nf.test.snap | grep '^[-+] ' | grep -v timestamp
```

Expected: `SUCCESS: Executed 2 tests`. The checksum assertion passed, so the wide table is unchanged. The diff may only:

- add `vaf_bin` and `samples_tsv` entries and renumber the positional keys;
- change `0.1.0` to `0.2.0`;
- change the `meta` versions.

`0DPfilter_ALL_FP.txt:md5,66113c255cf1f52e27802183764a406d` must still be there.

- [ ] **Step 6: Commit**

```bash
cd /Users/anoronha/git/modules && git add modules/msk/fingerprint/combine && git commit -m "feat(fingerprint/combine): emit vaf_bin and samples_tsv; pin the wide table checksum"
```

---

### Task 6: `correlation` tests (they fail first)

**Files:**

- Create: `tests/fingerprint_scaling/test_correlation.R`

- [ ] **Step 1: Write the test**

```r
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
check("observations match crossprod(!is.na(x))", identical(unname(got_obs), unname(expected_obs)))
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
pairs <- fread(file.path(wp, "t1_pairs.tsv.gz"), colClasses = c(Sample1 = "character", Sample2 = "character"))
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
```

- [ ] **Step 2: Run it and confirm it fails**

Run: `cd /Users/anoronha/git/modules && ~/miniforge/envs/fp-scaling/bin/Rscript tests/fingerprint_scaling/test_correlation.R`

Expected: `full mode runs` FAILs, because the current script rejects `--vaf_bin`, and the script stops at the first `read_tab`. The `0.2.0 reference runs` check never runs, which is fine.

- [ ] **Step 3: Commit the failing test**

```bash
cd /Users/anoronha/git/modules && git add tests/fingerprint_scaling/test_correlation.R && git commit -m "test: checks for plot_gbcm.R 0.3.0"
```

---

### Task 7: Implement `plot_gbcm.R` 0.3.0

**Files:**

- Modify (full rewrite): `modules/msk/fingerprint/correlation/resources/usr/bin/plot_gbcm.R`

- [ ] **Step 1: Replace the script**

`calculate_point_size` and `static_plot` are copied unchanged from 0.2.0. The file stays executable.

```r
#!/usr/bin/env Rscript

#-------------------------------------------------------------------------------
# Script: plot_gbcm.R
# Author: Hanan Salim
# Date:   2026-02-09
# Version: 0.3.0
#
# Description: This script takes the binary VAF matrix and sample table written
# by complete_FP_table.R (0.2.0 or later), computes pairwise-complete Pearson
# correlations block by block, and writes:
#   - <pool>_summary.tsv: counts of correlations rounded to 2 decimals, split
#     into same-patient, different-patient and self pairs (always)
#   - <pool>_correlations.tab and <pool>_observations.tab: the full matrices,
#     when the group has at most --max_matrix_samples samples
#   - <pool>_pairs.tsv.gz: every same-patient pair and every pair with a
#     correlation of at least --pair_floor, above --max_matrix_samples
#   - <pool>_correlations.f32 and <pool>_observations.u16: the full matrices,
#     column-major, with --binary_matrix
#   - pdf and html heatmaps, when at most --max_heatmap_samples samples are
#     plotted and the full matrices are held; otherwise <pool>_overview.png
#
#-------------------------------------------------------------------------------

rm(list=ls())

library(argparse, quietly = T)
library(plyr, quietly = T)
library(dplyr, quietly = T)
library(data.table, quietly = T)
library(tidyverse, quietly = T)
library(scales, quietly = T)
library(ggforce, quietly = T)
library(gtools, quietly = T)
library(htmlwidgets)
library(ggiraph)


`%notin%` <- Negate(`%in%`)
`%notlike%` <- Negate(`%like%`)


#function to size the dots
calculate_point_size <- function(x,y) {
    n_x <- length(unique(x))
    n_y <- length(unique(y))

    #define your plot size (in inches)
    plot_width_in <- 20
    plot_height_in <- 20

    #convert to mm (1 inch = 25.4 mm)
    plot_width_mm <- plot_width_in * 25.4
    plot_height_mm <- plot_height_in * 25.4

    #calculate tile size in mm
    tile_width_mm <- plot_width_mm / n_x
    tile_height_mm <- plot_height_mm / n_y

    #max circle diameter (fits inside smallest tile dimension)
    max_diameter_mm <- min(tile_width_mm, tile_height_mm)

    #approximate max point size for geom_point (radius in mm)
    max_point_size <- max_diameter_mm

    if (n_x < 3) {
        max_point_size = .7 * max_point_size
    }

    return(max_point_size)
}


#function to create static plots
static_plot <- function(data, max_point_size) {
    n = length(unique(data$Var1))
    legend_size = max_point_size * n * .4

    axis_text_size = if (n < 25) 14 else 10

    p <- ggplot(data, aes(x = Var1, y = Var2)) +
        geom_tile(color = "gray50", linewidth = 0.25, fill = NA) +
        geom_point_interactive(
            aes(size = log2_size,
                fill = value,
                tooltip = paste0(
                    "x: ", Var1, "\n",
                    "y: ", Var2, "\n",
                    "Loci Overlap: ", size, "\n",
                    "Correlation: ", round(value, 2)
                )),
            shape = 21,
            color="NA"
        ) +
        scale_x_discrete(limits = levels(data$Var1)) +
        scale_y_discrete(limits = rev(levels(data$Var2))) +
        scale_fill_viridis_c(
            name = "Correlation",
            option = "viridis",
            direction = -1,
            alpha = 0.75,
            begin = 0,
            end = 1,
            limits = c(-1, 1),
            breaks = seq(-1, 1, by = .25),
            guide = guide_colorbar(direction = "vertical",
                                   title.position = "top",
                                   barheight = unit(legend_size, "mm"),
                                   barwidth = unit(legend_size*.05, "mm")
            )) +
        scale_size_continuous(
            limits = c(0, 14.2),    #known max of log2(size)
            range = c(0, max_point_size),
            breaks = seq(2, 14, by = 4),
            name = "Loci Overlap (log2)",
            guide = guide_legend(direction = "vertical",
                                 title.position = "top",
                                 keyheight = unit(legend_size/4, "mm"),
                                                  override.aes = list(
                                                       color = "black",
                                                       stroke = 0.5
                                                   ))
        ) +
        labs(title = title) +
        theme_minimal() +
        theme(
            text = element_text(family = "Courier"),
            panel.grid = element_blank(),
            axis.text.x = element_text(angle = 90, hjust = 1, size = 10, color = "black"),
            axis.text.y = element_text(size = 10, color = "black"),
            axis.title = element_blank(),
            plot.title = element_text(hjust = 0.5, size = 24, margin = margin(b = 15)),
            legend.position = "right",
            legend.box = "horizontal",
            legend.box.just = "left",
            legend.title.align = 0.5,
            legend.spacing.x = unit(1, "cm"),
            aspect.ratio = 1
        )

    return(p)
}


parser = ArgumentParser(description = 'create correlation plots for a given sample')

parser$add_argument('-v', '--vaf_bin', required = TRUE,
                    help = 'binary VAF matrix from complete_FP_table.R')

parser$add_argument('--samples', required = TRUE,
                    help = 'sample table from complete_FP_table.R')

parser$add_argument('-o', '--analysis_folder', required = TRUE,
                    help = 'output folder')

parser$add_argument('-p', '--pool', required = FALSE,
                    default = "fp_plots",
                    help = 'pool ID')

parser$add_argument('-f', '--filter',
                    action = "store_true",
                    default = FALSE,
                    help = "create pool levelel plots instead of extended plots"
)

parser$add_argument('-s', '--self_contained',
		    action = "store_true",
		    default = FALSE,
		    help = "enable self-contained mode for interactive html plot")

parser$add_argument('--max_heatmap_samples', type = "integer", default = NULL,
                    help = "draw the pdf/html heatmap only when at most this many samples are plotted (default: no limit)")

parser$add_argument('--max_matrix_samples', type = "integer", default = NULL,
                    help = "write full correlation tables only up to this many samples; above it, write a pair list (default: no limit)")

parser$add_argument('--pair_floor', type = "double", default = 0.195,
                    help = "in the pair list, keep pairs from different patients at or above this correlation (default: 0.195)")

parser$add_argument('--binary_matrix', action = "store_true", default = FALSE,
                    help = "also write the full matrices as float32 and uint16 binary files")

parser$add_argument('--threads', type = "integer", default = 1,
                    help = "threads for data.table (BLAS threads come from OPENBLAS_NUM_THREADS)")

parser$add_argument('--block_size', type = "integer", default = 2000,
                    help = "samples per block in the correlation computation (default: 2000)")

parser$add_argument('--overview_max_px', type = "integer", default = 10000,
                    help = "largest overview image side in pixels (default: 10000)")

args = parser$parse_args()

outdir = args$analysis_folder
sample = args$pool
setDTthreads(max(1L, args$threads))

if (args$filter && identical(args$pool, "fp_plots")) {
    message("A pool ID is required to create pool level plots")
    quit(status = 1)
}


#read the binary VAF matrix
samples <- fread(args$samples, sep = "\t", colClasses = c(sample = "character", patient = "character"))
n <- nrow(samples)
if (n == 0) stop("No samples in ", args$samples)
n_loci <- file.size(args$vaf_bin) / (8 * n)
if (n_loci < 1 || n_loci != floor(n_loci)) {
    stop("Size of ", args$vaf_bin, " is not a whole number of loci for ", n, " samples")
}
X <- matrix(NA_real_, n_loci, n, dimnames = list(NULL, samples$sample))
con <- file(args$vaf_bin, "rb")
for (cols in split(seq_len(n), ceiling(seq_len(n) / 1000))) {
    X[, cols] <- readBin(con, "double", n = n_loci * length(cols), size = 8, endian = "little")
}
close(con)
patient <- samples$patient

title = paste("Pool:", sample,"; ", n_loci," Loci used",sep = "")

max_matrix <- if (is.null(args$max_matrix_samples)) Inf else args$max_matrix_samples
max_heatmap <- if (is.null(args$max_heatmap_samples)) Inf else args$max_heatmap_samples
write_matrix <- n <= max_matrix
plot_idx <- if (args$filter) which(grepl(args$pool, samples$sample)) else seq_len(n)
draw_heatmap <- write_matrix && length(plot_idx) > 0 && length(plot_idx) <= max_heatmap
draw_overview <- !draw_heatmap && length(plot_idx) > 0
type <- if (args$filter) "pool" else "extended"


#observed (0/1), zero-filled values and their squares for a block of samples
prep_block <- function(cols) {
    x <- X[, cols, drop = FALSE]
    m <- !is.na(x)
    z <- x
    z[!m] <- 0
    storage.mode(m) <- "double"
    list(m = m, z = z, z2 = z * z)
}

#pairwise-complete Pearson correlation between two blocks, as matrix products
#so that large cohorts use BLAS instead of cor()'s single-threaded loop
correlate_block <- function(a, b) {
    N <- crossprod(a$m, b$m)
    Sx <- crossprod(a$z, b$m)
    Sy <- crossprod(a$m, b$z)
    Sxx <- crossprod(a$z2, b$m)
    Syy <- crossprod(a$m, b$z2)
    Sxy <- crossprod(a$z, b$z)
    vx <- N * Sxx - Sx * Sx
    vy <- N * Syy - Sy * Sy
    r <- (N * Sxy - Sx * Sy) / sqrt(vx * vy)
    #fewer than 2 shared loci, or no variance on either side: NA, as cor() gives
    r[N < 2 | vx <= 1e-12 * N * Sxx | vy <= 1e-12 * N * Syy] <- NA
    r[!is.na(r) & r > 1] <- 1
    r[!is.na(r) & r < -1] <- -1
    list(r = r, n = N)
}

#counts of correlations rounded to 2 decimals: bins 1..201 are -1.00..1.00, 202 is NA
corr_bin <- function(r) {
    b <- as.integer(round(round(r, 2) * 100)) + 101L
    b[is.na(b)] <- 202L
    b
}
tally <- list(same_patient = numeric(202), different_patient = numeric(202), self = numeric(202))
add_tally <- function(category, r) {
    tally[[category]] <<- tally[[category]] + tabulate(corr_bin(r), nbins = 202L)
}

#write a tile into a column-major n x n binary file
write_columns <- function(con, values, rows, cols, size) {
    for (k in seq_along(cols)) {
        seek(con, ((cols[k] - 1) * n + (rows[1] - 1)) * size, rw = "write")
        v <- if (size == 2) as.integer(values[, k]) else as.double(values[, k])
        writeBin(v, con, size = size, endian = "little")
    }
}
if (args$binary_matrix) {
    f32 <- file(paste(outdir, "/", sample, "_correlations.f32", sep = ""), "w+b")
    u16 <- file(paste(outdir, "/", sample, "_observations.u16", sep = ""), "w+b")
}

#overview image: each pixel holds the highest correlation among the samples it covers
if (draw_overview) {
    n_plot <- length(plot_idx)
    n_px <- min(n_plot, args$overview_max_px)
    pixel <- rep(NA_integer_, n)
    pixel[plot_idx] <- as.integer(floor((seq_len(n_plot) - 1) * n_px / n_plot)) + 1L
    img <- matrix(NA_real_, n_px, n_px)
}
pool_max <- function(r, pr, pc) {
    keep_r <- which(!is.na(pr))
    keep_c <- which(!is.na(pc))
    if (!length(keep_r) || !length(keep_c)) return(NULL)
    r <- r[keep_r, keep_c, drop = FALSE]
    d <- data.table(pr = rep(pr[keep_r], times = length(keep_c)),
                    pc = rep(pc[keep_c], each = length(keep_r)),
                    v = as.vector(r))
    d[!is.na(v), .(v = max(v)), by = .(pr, pc)]
}
add_overview <- function(r, rows, cols) {
    for (d in list(pool_max(r, pixel[rows], pixel[cols]), pool_max(t(r), pixel[cols], pixel[rows]))) {
        if (is.null(d) || !nrow(d)) next
        ij <- cbind(d$pr, d$pc)
        img[ij] <<- pmax(img[ij], d$v, na.rm = TRUE)
    }
}


#compute block by block
if (write_matrix) {
    fp_matrix <- matrix(NA_real_, n, n, dimnames = list(samples$sample, samples$sample))
    observations <- matrix(0, n, n, dimnames = list(samples$sample, samples$sample))
}
pair_chunks <- list()
blocks <- split(seq_len(n), ceiling(seq_len(n) / max(1L, args$block_size)))
for (bi in seq_along(blocks)) {
    rows <- blocks[[bi]]
    a <- prep_block(rows)
    for (bj in bi:length(blocks)) {
        cols <- blocks[[bj]]
        b <- if (bj == bi) a else prep_block(cols)
        tile <- correlate_block(a, b)
        r <- tile$r
        obs <- tile$n
        same <- outer(patient[rows], patient[cols], "==")
        same[is.na(same)] <- FALSE
        if (bj == bi) {
            on_diag <- !is.na(diag(r))
            diag(r)[on_diag] <- 1
            upper <- upper.tri(r)
            add_tally("self", diag(r))
        } else {
            upper <- matrix(TRUE, length(rows), length(cols))
        }
        add_tally("same_patient", r[upper & same])
        add_tally("different_patient", r[upper & !same])
        if (write_matrix) {
            fp_matrix[rows, cols] <- r
            fp_matrix[cols, rows] <- t(r)
            observations[rows, cols] <- obs
            observations[cols, rows] <- t(obs)
        } else {
            keep <- which(upper & !is.na(r) & (same | r >= args$pair_floor), arr.ind = TRUE)
            if (nrow(keep)) {
                pair_chunks[[length(pair_chunks) + 1L]] <- data.table(
                    Sample1 = samples$sample[rows[keep[, 1]]],
                    Sample2 = samples$sample[cols[keep[, 2]]],
                    Correlation = r[keep],
                    Observation = obs[keep]
                )
            }
        }
        if (args$binary_matrix) {
            write_columns(f32, r, rows, cols, 4)
            write_columns(u16, obs, rows, cols, 2)
            if (bj != bi) {
                write_columns(f32, t(r), cols, rows, 4)
                write_columns(u16, t(obs), cols, rows, 2)
            }
        }
        if (draw_overview) add_overview(r, rows, cols)
    }
}
if (args$binary_matrix) {
    close(f32)
    close(u16)
}


#save tables before any plot, so a plot failure can't lose them
bins <- c(sprintf("%.2f", seq(-100, 100) / 100), "NA")
count_text <- function(x) format(x, scientific = FALSE, trim = TRUE)
summary_table <- rbind(
    data.table(category = c("n_samples", "n_loci"), bin = NA_character_, count = count_text(c(n, n_loci))),
    rbindlist(lapply(names(tally), function(k) data.table(category = k, bin = bins, count = count_text(tally[[k]]))))
)
fwrite(summary_table, paste(outdir, "/", sample, "_summary.tsv", sep = ""), sep = "\t", na = "NA")

if (write_matrix) {
    write.table(observations, paste(outdir,"/",sample, '_observations.tab', sep = ''), sep = '\t')
    write.table(fp_matrix, paste(outdir,"/",sample, '_correlations.tab', sep = ''), sep = '\t')
} else {
    pairs <- if (length(pair_chunks)) rbindlist(pair_chunks) else
        data.table(Sample1 = character(), Sample2 = character(), Correlation = numeric(), Observation = numeric())
    fwrite(pairs, paste(outdir, "/", sample, "_pairs.tsv.gz", sep = ""), sep = "\t", compress = "gzip")
}


if (draw_heatmap) {
    fp_long <- reshape2::melt(fp_matrix)
    obs_long <- reshape2::melt(observations)
    final <- data.frame(fp_long, size = obs_long$value)

    #calculate log2 size column
    final$log2_size <- log2(final$size)

    if (args$filter) {
        message("Creating pool level plots")
        final = final %>% filter(grepl(args$pool, Var1) & grepl(args$pool, Var2))
        final = droplevels(final)
    } else {
        message("Creating extended plots")
    }

    #get max point size
    max_point_size = calculate_point_size(final$Var1, final$Var2)

    #create static plot
    s <- static_plot(final, max_point_size)
    ggsave(paste(outdir,"/",sample,"_", type, '.pdf', sep = ""), plot = s, width = 25, height = 25, units = "in", device = cairo_pdf)

    #create interactive plot
    i = girafe(ggobj = s, width_svg = 25, height_svg = 25,
               options = list(opts_tooltip(css = "padding:5pt; font-size:16pt; color:white; background-color:black;")))
    saveWidget(i, paste(outdir,"/",sample,"_", type,'.html', sep = ""), selfcontained = args$self_contained)
}

if (draw_overview) {
    message("Drawing the cohort overview instead of the heatmap: ", length(plot_idx), " samples")
    colours <- viridisLite::viridis(256, direction = -1)
    shade <- matrix(colours[as.integer(round((pmin(pmax(img, -1), 1) + 1) / 2 * 255)) + 1L], nrow(img))
    shade[is.na(img)] <- "#BEBEBE"
    n_px <- nrow(img)
    png(paste(outdir, "/", sample, "_overview.png", sep = ""), width = n_px + 300, height = n_px + 120,
        type = if (capabilities("cairo")) "cairo" else getOption("bitmapType"))
    par(mar = c(0, 0, 0, 0))
    plot.new()
    plot.window(xlim = c(0, n_px + 300), ylim = c(0, n_px + 120), xaxs = "i", yaxs = "i")
    rasterImage(as.raster(shade), 0, 0, n_px, n_px, interpolate = FALSE)
    label_size <- max(1, n_px / 1500)
    text(n_px / 2, n_px + 60, paste(title, "; ", length(plot_idx), " samples", sep = ""), cex = label_size)
    rasterImage(as.raster(matrix(rev(colours), ncol = 1)), n_px + 60, n_px * 0.1, n_px + 110, n_px * 0.9, interpolate = FALSE)
    text(n_px + 200, n_px * c(0.1, 0.5, 0.9), c("-1", "0", "1"), cex = label_size)
    invisible(dev.off())
}
```

- [ ] **Step 2: Run the tests**

Run: `cd /Users/anoronha/git/modules && ~/miniforge/envs/fp-scaling/bin/Rscript tests/fingerprint_scaling/test_correlation.R`

Expected: every line `PASS`, then `all checks passed`.

If "correlations match cor()" fails, print `which(is.na(got) != is.na(expected), arr.ind = TRUE)`. Most likely an edge column (3–8) disagrees on NA, which means the variance threshold in `correlate_block` needs adjusting, not the test.

- [ ] **Step 3: Commit**

```bash
cd /Users/anoronha/git/modules && ls -l modules/msk/fingerprint/correlation/resources/usr/bin/plot_gbcm.R && git add modules/msk/fingerprint/correlation/resources/usr/bin/plot_gbcm.R && git commit -m "feat(fingerprint/correlation): blocked BLAS correlations, summary, pair list, binary matrices and overview (0.3.0)"
```

---

### Task 8: `correlation` module, `meta.yml` and nf-test

**Files:**

- Modify: `modules/msk/fingerprint/correlation/main.nf`, `meta.yml`
- Modify: `modules/msk/fingerprint/correlation/tests/main.nf.test`, `tests/nextflow.config`
- Modify: `modules/msk/fingerprint/correlation/tests/main.nf.test.snap`, regenerated

- [ ] **Step 1: Replace `tests/nextflow.config`**

```groovy
params.fp_large = false

process {
    withName: 'FINGERPRINT_COMBINE' {
        ext.args = "-d 0"
    }
    withName: 'FINGERPRINT_VCFPARSER' {
        ext.args = "-d 0"
    }
    withName: 'FINGERPRINT_CORRELATION' {
        ext.args = { params.fp_large ? "--max_heatmap_samples 1 --max_matrix_samples 1 --binary_matrix" : "--self_contained" }
    }
}
```

- [ ] **Step 2: Replace `tests/main.nf.test`**

```groovy
nextflow_process {

    name "Test Process FINGERPRINT_CORRELATION"
    script "../main.nf"
    process "FINGERPRINT_CORRELATION"
    config "./nextflow.config"

    tag "modules"
    tag "modules_msk"
    tag "fingerprint"
    tag "fingerprint/correlation"
    tag "fingerprint/combine"
    tag "gbcms"
    tag "fingerprint/vcfparser"

    test("sarscov2 - bam") {
        setup {
            run("GBCMS"){
                script "../../../gbcms/main.nf"
                process {
                    """
                    input[0] = Channel.of(
                                [
                                    [ id:'test', sample:'test' ], // meta map
                                    file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam'], checkIfExists: true),
                                    file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam_bai'], checkIfExists: true),
                                    file(params.test_data['sarscov2']['illumina']['test_vcf'], checkIfExists: true),
                                    "variant_file.vcf"
                                ],
                                [
                                    [ id:'test2', sample:'test2' ], // meta map
                                    file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam'], checkIfExists: true),
                                    file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam_bai'], checkIfExists: true),
                                    file(params.test_data['sarscov2']['illumina']['test_vcf'], checkIfExists: true),
                                    "variant_file.vcf"
                                ],
                    )
                    input[1] = file(params.test_data['sarscov2']['genome']['genome_fasta'], checkIfExists: true)
                    input[2] = file(params.test_data['sarscov2']['genome']['genome_fasta_fai'], checkIfExists: true)
                    """
                }
            }
            run("FINGERPRINT_VCFPARSER"){
                script "../../vcfparser/main.nf"
                process {
                    """
                    input[0] = GBCMS.out.variant_file
                    """
                }
            }
            run("FINGERPRINT_COMBINE"){
                script "../../combine/main.nf"
                process {
                    """
                    input[0] = FINGERPRINT_VCFPARSER.out.tsv
                        .map{ meta, tsv ->
                            [[id:meta.pool], tsv, meta.id, "hg19", "default"]
                        }.groupTuple(by:[0])
                    input[1] = file("$baseDir/modules/msk/fingerprint/combine/tests/loci_mapping.tsv", checkIfExists:true)
                    """
                }
            }
        }
        when {
            process {
                """
                input[0] = FINGERPRINT_COMBINE.out.combined_fp_tsv
                    .join(FINGERPRINT_COMBINE.out.vaf_bin)
                    .join(FINGERPRINT_COMBINE.out.samples_tsv)
                input[1] = ""
                """
            }
        }

        then {
            assert process.success
            assertAll(
                { assert path(process.out.observations_tab[0][1]).md5 == "858d6d115a4da81652bb98dcc8b8077f" },
                { assert process.out.heatmap_pdf.size() == 1 },
                { assert process.out.overview_png == [] },
                { assert process.out.pairs_tsv == [] },
                { assert snapshot(
                    process.out.correlations_tab,
                    process.out.observations_tab,
                    process.out.summary_tsv,
                    process.out.versions_correlation
                ).match() }
            )
        }

    }

    test("sarscov2 - bam - large cohort settings") {
        setup {
            run("GBCMS"){
                script "../../../gbcms/main.nf"
                process {
                    """
                    input[0] = Channel.of(
                                [
                                    [ id:'test', sample:'test' ], // meta map
                                    file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam'], checkIfExists: true),
                                    file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam_bai'], checkIfExists: true),
                                    file(params.test_data['sarscov2']['illumina']['test_vcf'], checkIfExists: true),
                                    "variant_file.vcf"
                                ],
                                [
                                    [ id:'test2', sample:'test2' ], // meta map
                                    file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam'], checkIfExists: true),
                                    file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam_bai'], checkIfExists: true),
                                    file(params.test_data['sarscov2']['illumina']['test_vcf'], checkIfExists: true),
                                    "variant_file.vcf"
                                ],
                    )
                    input[1] = file(params.test_data['sarscov2']['genome']['genome_fasta'], checkIfExists: true)
                    input[2] = file(params.test_data['sarscov2']['genome']['genome_fasta_fai'], checkIfExists: true)
                    """
                }
            }
            run("FINGERPRINT_VCFPARSER"){
                script "../../vcfparser/main.nf"
                process {
                    """
                    input[0] = GBCMS.out.variant_file
                    """
                }
            }
            run("FINGERPRINT_COMBINE"){
                script "../../combine/main.nf"
                process {
                    """
                    input[0] = FINGERPRINT_VCFPARSER.out.tsv
                        .map{ meta, tsv ->
                            [[id:meta.pool], tsv, meta.id, "hg19", "default"]
                        }.groupTuple(by:[0])
                    input[1] = file("$baseDir/modules/msk/fingerprint/combine/tests/loci_mapping.tsv", checkIfExists:true)
                    """
                }
            }
        }
        when {
            params {
                fp_large = true
            }
            process {
                """
                input[0] = FINGERPRINT_COMBINE.out.combined_fp_tsv
                    .join(FINGERPRINT_COMBINE.out.vaf_bin)
                    .join(FINGERPRINT_COMBINE.out.samples_tsv)
                input[1] = ""
                """
            }
        }

        then {
            assert process.success
            assertAll(
                { assert process.out.correlations_tab == [] },
                { assert process.out.observations_tab == [] },
                { assert process.out.heatmap_pdf == [] },
                { assert process.out.overview_png.size() == 1 },
                { assert snapshot(
                    path(process.out.pairs_tsv[0][1]).linesGzip,
                    process.out.summary_tsv,
                    process.out.binary_matrix,
                    process.out.versions_correlation
                ).match() }
            )
        }

    }

    test("sarscov2 - bam - stub") {

        options "-stub"

        when {
            process {
                """
                input[0] = [
                    [id:'thispool'],
                    file("$baseDir/modules/msk/fingerprint/combine/tests/loci_mapping.tsv", checkIfExists:true),
                    file("$baseDir/modules/msk/fingerprint/combine/tests/loci_mapping.tsv", checkIfExists:true),
                    file("$baseDir/modules/msk/fingerprint/combine/tests/loci_mapping.tsv", checkIfExists:true)
                ]
                input[1] = ""
                """
            }
        }

        then {
            assert process.success
            assertAll(
                { assert snapshot(
                    process.out.correlations_tab,
                    process.out.observations_tab,
                    process.out.summary_tsv,
                    process.out.versions_correlation
                ).match() }
            )
        }

    }

}
```

- [ ] **Step 3: Run it and confirm it fails**

Run:

```bash
cd /Users/anoronha/git/modules && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm nf-test test modules/msk/fingerprint/correlation/tests/main.nf.test --profile docker
```

Expected: FAIL, because the module still takes a 2-element tuple and has no `summary_tsv`.

- [ ] **Step 4: Replace `modules/msk/fingerprint/correlation/main.nf`**

```groovy
process FINGERPRINT_CORRELATION {
    tag {"$prefix"}
    label 'process_single'

    conda "${moduleDir}/environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'docker://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-ggforce_pruned:5c045bc9fea1dbd5':
        'community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-ggforce_pruned:5c045bc9fea1dbd5' } "
        // 'oras://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-ggforce_pruned:8211a2010a4712ea':

    input:
    tuple val(meta), path(combined_fp_tsv), path(vaf_bin), path(samples_tsv)
    val(filter_term)

    output:
    tuple val(meta), path("*_summary.tsv")                                         , emit: summary_tsv
    tuple val(meta), path("*.pdf")                                                 , emit: heatmap_pdf, optional: true
    tuple val(meta), path("*.html")                                                , emit: heatmap_html, optional: true
    tuple val(meta), path("${prefix}*_files")                                      , emit: heatmap_html_bundle_files, optional: true
    tuple val(meta), path("*_overview.png")                                        , emit: overview_png, optional: true
    tuple val(meta), path("*_observations.tab")                                    , emit: observations_tab, optional: true
    tuple val(meta), path("*_correlations.tab")                                    , emit: correlations_tab, optional: true
    tuple val(meta), path("*_pairs.tsv.gz")                                        , emit: pairs_tsv, optional: true
    tuple val(meta), path("*_correlations.f32"), path("*_observations.u16")        , emit: binary_matrix, optional: true
    tuple val("${task.process}"), val('plot_gbcm.R'), val("0.3.0"), topic: versions, emit: versions_correlation

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args ?: ''
    prefix = meta.id ?: "batch"
    def pool_arg = "-p ${meta.id ?: "batch"}"
    filter_args = (filter_term && filter_term != "") ? pool_arg + " -f" : pool_arg
    """
    export XDG_CACHE_HOME=\$PWD/fontconfig-cache ; mkdir -p \$XDG_CACHE_HOME
    export OPENBLAS_NUM_THREADS=${task.cpus} OMP_NUM_THREADS=${task.cpus} MKL_NUM_THREADS=${task.cpus}

    plot_gbcm.R \\
        --vaf_bin ${vaf_bin} \\
        --samples ${samples_tsv} \\
        -o ./ \\
        ${filter_args} \\
        --threads ${task.cpus} \\
        ${args}
    """

    stub:
    def args = task.ext.args ?: ''
    prefix = meta.id ?: "batch"
    """
    touch ${prefix}_summary.tsv
    touch ${prefix}.pdf
    touch ${prefix}.html
    touch ${prefix}_observations.tab
    touch ${prefix}_correlations.tab
    """
}
```

- [ ] **Step 5: Replace `modules/msk/fingerprint/correlation/meta.yml`**

```yaml
# yaml-language-server: $schema=https://raw.githubusercontent.com/nf-core/modules/master/modules/meta-schema.json
name: "fingerprint_correlation"
description: "Generate fingerprint correlation tables, summaries and plots from the binary VAF matrix FINGERPRINT_COMBINE writes"
keywords:
  - fingerprint
  - correlation
  - qc
  - heatmap
tools:
  - "plot_gbcm.R":
      description: "In-house R script for fingerprint correlations and plots"
      homepage: ""
      documentation: ""
      tool_dev_url: ""
      doi: ""
      licence: null
      identifier: null

input:
  - - meta:
        type: map
        description: |
          Groovy Map containing sample information
          e.g. `[ id:'pool1' ]`
    - combined_fp_tsv:
        type: file
        description: Combined fingerprint TSV from FINGERPRINT_COMBINE (staged, not read)
        pattern: "*DPfilter_ALL_FP.txt"
    - vaf_bin:
        type: file
        description: Binary VAF matrix from FINGERPRINT_COMBINE
        pattern: "*_vaf.bin"
    - samples_tsv:
        type: file
        description: Sample table from FINGERPRINT_COMBINE (column order and patients)
        pattern: "*_samples.tsv"
  - - filter_term:
        type: string
        description: Optional filter term to create pool-level plots. Tables still cover every sample.
output:
  summary_tsv:
    - - meta:
          type: map
          description: |
            Groovy Map containing sample information
      - "*_summary.tsv":
          type: file
          description: |
            Counts of correlations rounded to 2 decimals (bins -1.00 to 1.00 and NA)
            for same-patient, different-patient and self pairs, plus n_samples and
            n_loci rows. Always written.
  heatmap_pdf:
    - - meta:
          type: map
      - "*.pdf":
          type: file
          description: PDF heatmap, written when at most --max_heatmap_samples samples are plotted
  heatmap_html:
    - - meta:
          type: map
      - "*.html":
          type: file
          description: Interactive HTML heatmap, written with the PDF
  heatmap_html_bundle_files:
    - - meta:
          type: map
      - "${prefix}*_files":
          type: directory
          description: Supporting files for the HTML heatmap when it is not self-contained
  overview_png:
    - - meta:
          type: map
      - "*_overview.png":
          type: file
          description: |
            Cohort overview drawn instead of the heatmap: one pixel per sample up to
            10,000 samples, otherwise the highest correlation per block of samples
  observations_tab:
    - - meta:
          type: map
      - "*_observations.tab":
          type: file
          description: Loci overlap matrix, written when the group has at most --max_matrix_samples samples
  correlations_tab:
    - - meta:
          type: map
      - "*_correlations.tab":
          type: file
          description: Correlation matrix, written when the group has at most --max_matrix_samples samples
  pairs_tsv:
    - - meta:
          type: map
      - "*_pairs.tsv.gz":
          type: file
          description: |
            Above --max_matrix_samples: every same-patient pair and every pair with a
            correlation of at least --pair_floor (Sample1, Sample2, Correlation, Observation)
  binary_matrix:
    - - meta:
          type: map
      - "*_correlations.f32":
          type: file
          description: Correlation matrix as little-endian float32, column-major, NaN for NA (with --binary_matrix)
      - "*_observations.u16":
          type: file
          description: Loci overlap matrix as little-endian uint16, column-major (with --binary_matrix)
  versions_correlation:
    - - ${task.process}:
          type: string
          description: The name of the process
      - plot_gbcm.R:
          type: string
          description: The name of the tool
      - 0.3.0:
          type: string
          description: Version of the custom script
authors:
  - "@anoronh4"
maintainers:
  - "@anoronh4"
```

- [ ] **Step 6: Regenerate the snapshot and review it**

Run:

```bash
cd /Users/anoronha/git/modules && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm nf-test test modules/msk/fingerprint/correlation/tests/main.nf.test --profile docker --update-snapshot && git diff modules/msk/fingerprint/correlation/tests/main.nf.test.snap | grep '^[-+] ' | grep -v timestamp
```

Expected: `SUCCESS: Executed 3 tests`. The observations checksum pin passed. In the diff, `batch_correlations.tab` may change checksum (the last digit and the exact-1 diagonal); that is the only allowed change to an existing value. Also expect:

- `0.1.0` changed to `0.3.0`;
- new `summary_tsv` and large-test entries;
- the `meta` versions.

Open the large test's `linesGzip` entry in the snapshot. It should be a header plus one row for `test`/`test2`, since both are patient `default`.

- [ ] **Step 7: Commit**

```bash
cd /Users/anoronha/git/modules && git add modules/msk/fingerprint/correlation && git commit -m "feat(fingerprint/correlation): read the binary hand-off; optional outputs for large cohorts"
```

---

### Task 9: `mislabels` tests (they fail first)

**Files:**

- Create: `tests/fingerprint_scaling/test_mislabels.R`

- [ ] **Step 1: Write the test**

```r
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
```

- [ ] **Step 2: Run it and confirm it fails**

Run: `cd /Users/anoronha/git/modules && ~/miniforge/envs/fp-scaling/bin/Rscript tests/fingerprint_scaling/test_mislabels.R`

Expected: FAILs for the pair-mode, stats-line, scatter-limit, empty-set and argument checks. The probe byte-identity checks may already pass, since the matrix logic is unchanged.

- [ ] **Step 3: Commit the failing test**

```bash
cd /Users/anoronha/git/modules && git add tests/fingerprint_scaling/test_mislabels.R && git commit -m "test: checks for unexpected_match_mismatch.R 0.2.0"
```

---

### Task 10: Implement `unexpected_match_mismatch.R` 0.2.0

**Files:**

- Modify (full rewrite): `modules/msk/fingerprint/mislabels/resources/usr/bin/unexpected_match_mismatch.R`

- [ ] **Step 1: Replace the script**

```r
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


sample_sheet = read.csv(samplesheetpath,header = T, sep = ",", check.names = F)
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

if (matrix_mode) {
  read_matrix <- function(path) as.matrix(read.csv(path, header = T, sep = "\t", check.names = F))
  correlation_m <- read_matrix(args$correlations)
  observation_m <- read_matrix(args$observations)[rownames(correlation_m), colnames(correlation_m), drop = FALSE]
  upper <- which(upper.tri(correlation_m), arr.ind = TRUE)
  pairs <- orient_pairs(rownames(correlation_m)[upper[, 1]], colnames(correlation_m)[upper[, 2]],
                        correlation_m[upper], observation_m[upper])
  n_samples <- nrow(correlation_m)
} else {
  pair_file <- fread(args$pairs, sep = "\t", colClasses = c(Sample1 = "character", Sample2 = "character"))
  pairs <- orient_pairs(pair_file$Sample1, pair_file$Sample2, pair_file$Correlation, pair_file$Observation)
  summary_table <- fread(args$summary, sep = "\t", colClasses = "character", na.strings = "")
  n_samples <- as.numeric(summary_table[category == "n_samples", count])
}

## Data clean-out
### 1. Same sample-to-sample comparisons are not reported
### 2. Each pair appears once (see orient_pairs)
pairs <- pairs[!is.na(Correlation) & !is.na(Observation) & Sample1 != Sample2]
pairs[, Correlation := round(as.numeric(Correlation), 2)]

lookup <- function(s, column) sample_sheet[[column]][match(s, sample_sheet$Sample)]
pairs[, `:=`(Patient1 = lookup(Sample1, "Patient"), Donor_Status1 = lookup(Sample1, "Transplant"),
             Patient2 = lookup(Sample2, "Patient"), Donor_Status2 = lookup(Sample2, "Transplant"))]
### 3. Samples missing from the sample sheet have no patient and are left out
pairs <- pairs[!is.na(Patient1) & !is.na(Patient2)]

## Analysis organization
### 1. Unexpected match: Sample 1 and Sample 2 are coming from DIFFERENT Patient ID
### 2. Unexpected mismatch: Sample 1 and Sample 2 are coming from the SAME Patient ID

unexpected_match = pairs[Patient1 != Patient2]
unexpected_mismatch = pairs[Patient1 == Patient2]

## Counts of each rounded correlation: the form both modes share for the plots
count_values <- function(x) {
  if (!length(x)) return(data.table(value = numeric(), n = numeric()))
  data.table(value = x)[, .(n = as.numeric(.N)), by = value]
}
summary_counts <- function(category_name) {
  d <- summary_table[category == category_name & !is.na(bin) & bin != "NA",
                     .(value = as.numeric(bin), n = as.numeric(count))]
  d[n > 0]
}
if (matrix_mode) {
  match_counts <- count_values(unexpected_match$Correlation)
  mismatch_counts <- count_values(unexpected_mismatch$Correlation)
} else {
  match_counts <- summary_counts("different_patient")
  mismatch_counts <- summary_counts("same_patient")
}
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
                  round(counts_mean(d), 2), round(counts_sd(d), 2), paste(intervals_df$n, collapse = ",")))
}

max_scatter <- if (is.null(args$max_scatter_samples)) Inf else args$max_scatter_samples
draw_mismatch_scatter <- n_samples <= max_scatter
draw_match_scatter <- draw_mismatch_scatter && matrix_mode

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
unexpected_match_sample[, key := paste(Sample1, Sample2, sep=":")]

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
unexpected_mismatch_sample[, key := paste(Sample1, Sample2, sep=":")]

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
```

- [ ] **Step 2: Run the tests**

Run: `cd /Users/anoronha/git/modules && ~/miniforge/envs/fp-scaling/bin/Rscript tests/fingerprint_scaling/test_mislabels.R`

Expected: every line `PASS`, then `all checks passed`.

If a byte-identity check fails, diff the two `.txt` files with `diff <old> <new>` after printing their directories temporarily. The usual causes:

- row order or orientation, which means checking `orient_pairs` against the rule in the spec;
- the printing of a `Mean_*` constant, which means keeping the arithmetic exactly as written above.

- [ ] **Step 3: Run all three R test files together**

Run:

```bash
cd /Users/anoronha/git/modules && for t in combine correlation mislabels; do ~/miniforge/envs/fp-scaling/bin/Rscript tests/fingerprint_scaling/test_$t.R | tail -1; done
```

Expected: `all checks passed` three times.

- [ ] **Step 4: Commit**

```bash
cd /Users/anoronha/git/modules && ls -l modules/msk/fingerprint/mislabels/resources/usr/bin/unexpected_match_mismatch.R && git add modules/msk/fingerprint/mislabels/resources/usr/bin/unexpected_match_mismatch.R && git commit -m "feat(fingerprint/mislabels): read matrices or pair list, drop self-pairs, scatter limit (0.2.0)"
```

---

### Task 11: `mislabels` module, `meta.yml` and nf-test

**Files:**

- Modify: `modules/msk/fingerprint/mislabels/main.nf`, `meta.yml`
- Modify: `modules/msk/fingerprint/mislabels/tests/main.nf.test`, `tests/nextflow.config`
- Modify: `modules/msk/fingerprint/mislabels/tests/main.nf.test.snap`, regenerated

- [ ] **Step 1: Replace `tests/nextflow.config`**

```groovy
params.fp_large = false

process {
    withName: 'FINGERPRINT_COMBINE' {
        ext.args = "-d 0"
    }
    withName: 'FINGERPRINT_VCFPARSER' {
        ext.args = "-d 0"
    }
    withName: 'FINGERPRINT_CORRELATION' {
        ext.args = { params.fp_large ? "--max_heatmap_samples 1 --max_matrix_samples 1" : "" }
    }
    withName: 'FINGERPRINT_MISLABELS' {
        ext.args = { params.fp_large ? "--max_scatter_samples 1" : "" }
    }
}
```

- [ ] **Step 2: Replace `tests/main.nf.test`**

The setup is the existing one, with the correlation input updated. Both real tests pin the existing `.txt` checksums: the flags must not change in either mode.

```groovy
nextflow_process {

    name "Test Process FINGERPRINT_MISLABELS"
    script "../main.nf"
    process "FINGERPRINT_MISLABELS"
    config "./nextflow.config"

    tag "modules"
    tag "modules_msk"
    tag "fingerprint"
    tag "fingerprint/mislabels"
    tag "fingerprint/correlation"
    tag "fingerprint/combine"
    tag "gbcms"
    tag "fingerprint/vcfparser"

    test("sarscov2 - bam") {
        setup {
            run("GBCMS") {
                script "../../../gbcms/main.nf"
                process {
                    """
                    input[0] = Channel.of(
                        [
                            [ id:'test', sample:'test' ],
                            file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam'], checkIfExists: true),
                            file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam_bai'], checkIfExists: true),
                            file(params.test_data['sarscov2']['illumina']['test_vcf'], checkIfExists: true),
                            "variant_file.vcf"
                        ],
                        [
                            [ id:'test2', sample:'test2' ],
                            file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam'], checkIfExists: true),
                            file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam_bai'], checkIfExists: true),
                            file(params.test_data['sarscov2']['illumina']['test_vcf'], checkIfExists: true),
                            "variant_file.vcf"
                        ],
                    )
                    input[1] = file(params.test_data['sarscov2']['genome']['genome_fasta'], checkIfExists: true)
                    input[2] = file(params.test_data['sarscov2']['genome']['genome_fasta_fai'], checkIfExists: true)
                    """
                }
            }
            run("FINGERPRINT_VCFPARSER") {
                script "../../vcfparser/main.nf"
                process {
                    """
                    input[0] = GBCMS.out.variant_file
                    """
                }
            }
            run("FINGERPRINT_COMBINE") {
                script "../../combine/main.nf"
                process {
                    """
                    input[0] = FINGERPRINT_VCFPARSER.out.tsv
                        .map{ meta, tsv ->
                            [[id:meta.pool], tsv, meta.id, "hg19", "default"]
                        }.groupTuple(by:[0])
                    input[1] = file("$baseDir/modules/msk/fingerprint/combine/tests/loci_mapping.tsv", checkIfExists:true)
                    """
                }
            }
            run("FINGERPRINT_CORRELATION") {
                script "../../correlation/main.nf"
                process {
                    """
                    input[0] = FINGERPRINT_COMBINE.out.combined_fp_tsv
                        .join(FINGERPRINT_COMBINE.out.vaf_bin)
                        .join(FINGERPRINT_COMBINE.out.samples_tsv)
                    input[1] = ""
                    """
                }
            }
        }

        when {
            process {
                """
                input[0] = FINGERPRINT_CORRELATION.out.summary_tsv
                    .join(FINGERPRINT_CORRELATION.out.correlations_tab, remainder: true)
                    .join(FINGERPRINT_CORRELATION.out.observations_tab, remainder: true)
                    .join(FINGERPRINT_CORRELATION.out.pairs_tsv, remainder: true)
                    .map { meta, summary, correlations, observations, pairs ->
                        [meta, summary, correlations ?: [], observations ?: [], pairs ?: []]
                    }
                input[1] = file("$baseDir/modules/msk/fingerprint/mislabels/tests/sample_sheet.csv", checkIfExists: true)
                """
            }
        }

        then {
            assertAll(
                { assert process.success },
                { assert path(process.out.unexpected_match_txt[0][1]).md5 == "14af9ffece921578088528e9c1663886" },
                { assert path(process.out.unexpected_mismatch_txt[0][1]).md5 == "d5c8b66fd71b1e4b20ee403d822cd7b9" },
                { assert snapshot(
                    process.out.unexpected_match_txt,
                    process.out.unexpected_mismatch_txt,
                    process.out.versions_mislabels
                ).match() }
            )
        }

    }

    test("sarscov2 - bam - large cohort settings") {
        setup {
            run("GBCMS") {
                script "../../../gbcms/main.nf"
                process {
                    """
                    input[0] = Channel.of(
                        [
                            [ id:'test', sample:'test' ],
                            file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam'], checkIfExists: true),
                            file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam_bai'], checkIfExists: true),
                            file(params.test_data['sarscov2']['illumina']['test_vcf'], checkIfExists: true),
                            "variant_file.vcf"
                        ],
                        [
                            [ id:'test2', sample:'test2' ],
                            file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam'], checkIfExists: true),
                            file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam_bai'], checkIfExists: true),
                            file(params.test_data['sarscov2']['illumina']['test_vcf'], checkIfExists: true),
                            "variant_file.vcf"
                        ],
                    )
                    input[1] = file(params.test_data['sarscov2']['genome']['genome_fasta'], checkIfExists: true)
                    input[2] = file(params.test_data['sarscov2']['genome']['genome_fasta_fai'], checkIfExists: true)
                    """
                }
            }
            run("FINGERPRINT_VCFPARSER") {
                script "../../vcfparser/main.nf"
                process {
                    """
                    input[0] = GBCMS.out.variant_file
                    """
                }
            }
            run("FINGERPRINT_COMBINE") {
                script "../../combine/main.nf"
                process {
                    """
                    input[0] = FINGERPRINT_VCFPARSER.out.tsv
                        .map{ meta, tsv ->
                            [[id:meta.pool], tsv, meta.id, "hg19", "default"]
                        }.groupTuple(by:[0])
                    input[1] = file("$baseDir/modules/msk/fingerprint/combine/tests/loci_mapping.tsv", checkIfExists:true)
                    """
                }
            }
            run("FINGERPRINT_CORRELATION") {
                script "../../correlation/main.nf"
                process {
                    """
                    input[0] = FINGERPRINT_COMBINE.out.combined_fp_tsv
                        .join(FINGERPRINT_COMBINE.out.vaf_bin)
                        .join(FINGERPRINT_COMBINE.out.samples_tsv)
                    input[1] = ""
                    """
                }
            }
        }

        when {
            params {
                fp_large = true
            }
            process {
                """
                input[0] = FINGERPRINT_CORRELATION.out.summary_tsv
                    .join(FINGERPRINT_CORRELATION.out.correlations_tab, remainder: true)
                    .join(FINGERPRINT_CORRELATION.out.observations_tab, remainder: true)
                    .join(FINGERPRINT_CORRELATION.out.pairs_tsv, remainder: true)
                    .map { meta, summary, correlations, observations, pairs ->
                        [meta, summary, correlations ?: [], observations ?: [], pairs ?: []]
                    }
                input[1] = file("$baseDir/modules/msk/fingerprint/mislabels/tests/sample_sheet.csv", checkIfExists: true)
                """
            }
        }

        then {
            assertAll(
                { assert process.success },
                { assert path(process.out.unexpected_match_txt[0][1]).md5 == "14af9ffece921578088528e9c1663886" },
                { assert path(process.out.unexpected_mismatch_txt[0][1]).md5 == "d5c8b66fd71b1e4b20ee403d822cd7b9" },
                { assert process.out.unexpected_match_pdf.size() == 1 }
            )
        }

    }

    test("sarscov2 - bam - stub") {

        options "-stub"

        when {
            process {
                """
                input[0] = [
                    [id:'thispool'],
                    file("$baseDir/modules/msk/fingerprint/mislabels/tests/correlations.tab", checkIfExists: true),
                    file("$baseDir/modules/msk/fingerprint/mislabels/tests/correlations.tab", checkIfExists: true),
                    file("$baseDir/modules/msk/fingerprint/mislabels/tests/observations.tab", checkIfExists: true),
                    []
                ]
                input[1] = file("$baseDir/modules/msk/fingerprint/mislabels/tests/sample_sheet.csv", checkIfExists: true)
                """
            }
        }

        then {
            assertAll(
                { assert process.success },
                { assert snapshot(process.out).match() }
            )
        }

    }

}
```

- [ ] **Step 3: Run it and confirm it fails**

Run:

```bash
cd /Users/anoronha/git/modules && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm nf-test test modules/msk/fingerprint/mislabels/tests/main.nf.test --profile docker
```

Expected: FAIL, because the module still takes a 3-element tuple.

- [ ] **Step 4: Replace `modules/msk/fingerprint/mislabels/main.nf`**

```groovy
process FINGERPRINT_MISLABELS {
    tag "$meta.id"
    label 'process_single'

    conda "${moduleDir}/environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'docker://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-plyr_r-tidyverse:8c0daffb3624cb66':
        'community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-plyr_r-tidyverse:8c0daffb3624cb66' }"

    input:
    tuple val(meta), path(summary_tsv), path(correlations_tab), path(observations_tab), path(pairs_tsv)
    path(sample_sheet)

    output:
    tuple val(meta), path("*_unexpected_match.pdf"),    emit: unexpected_match_pdf
    tuple val(meta), path("*_unexpected_match.txt"),    emit: unexpected_match_txt
    tuple val(meta), path("*_unexpected_mismatch.pdf"), emit: unexpected_mismatch_pdf
    tuple val(meta), path("*_unexpected_mismatch.txt"), emit: unexpected_mismatch_txt
    tuple val("${task.process}"), val('unexpected_match_mismatch.R'), val("0.2.0"), emit: versions_mislabels, topic: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args   = task.ext.args   ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    prefix = (prefix && prefix != "") ? prefix : "batch"
    def pair_inputs = correlations_tab ? "-c ${correlations_tab} -n ${observations_tab}" : "-p ${pairs_tsv}"
    """
    unexpected_match_mismatch.R \\
        -r ${prefix} \\
        -o ./ \\
        -i ${sample_sheet} \\
        -s ${summary_tsv} \\
        ${pair_inputs} \\
        ${args}
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch ${prefix}_unexpected_match.pdf
    touch ${prefix}_unexpected_match.txt
    touch ${prefix}_unexpected_mismatch.pdf
    touch ${prefix}_unexpected_mismatch.txt
    """
}
```

- [ ] **Step 5: Update `modules/msk/fingerprint/mislabels/meta.yml`**

Change `version: "0.1.0"` to `version: "0.2.0"`. Under `versions_mislabels`, change the key `0.1.0:` to `0.2.0:`. Replace the whole `input:` section with:

```yaml
input:
  - - meta:
        type: map
        description: |
          Groovy Map containing sample information
          e.g. `[ id:'pool1' ]`
    - summary_tsv:
        type: file
        description: Correlation summary from FINGERPRINT_CORRELATION (needed with pairs_tsv)
        pattern: "*_summary.tsv"
        ontologies:
          - edam: http://edamontology.org/format_3475
    - correlations_tab:
        type: file
        description: Fingerprint correlations matrix from FINGERPRINT_CORRELATION, or [] to use pairs_tsv
        pattern: "*_correlations.tab"
        ontologies:
          - edam: http://edamontology.org/format_3475
    - observations_tab:
        type: file
        description: Fingerprint observations matrix from FINGERPRINT_CORRELATION, or [] to use pairs_tsv
        pattern: "*_observations.tab"
        ontologies:
          - edam: http://edamontology.org/format_3475
    - pairs_tsv:
        type: file
        description: Pair list from FINGERPRINT_CORRELATION for large cohorts, or [] to use the matrices
        pattern: "*_pairs.tsv.gz"
  - - sample_sheet:
        type: file
        description: CSV sample sheet with columns sample, patient, is_donor
        pattern: "*.csv"
        ontologies:
          - edam: http://edamontology.org/format_3752
```

In `unexpected_match_pdf` and `unexpected_mismatch_pdf`, change the description to: "PDF of unexpected match (or mismatch) plots. Scatter pages are drawn only when the group has at most --max_scatter_samples samples and every pair is available; the histogram page is always drawn."

- [ ] **Step 6: Regenerate the snapshot and review it**

Run:

```bash
cd /Users/anoronha/git/modules && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm nf-test test modules/msk/fingerprint/mislabels/tests/main.nf.test --profile docker --update-snapshot && git diff modules/msk/fingerprint/mislabels/tests/main.nf.test.snap | grep '^[-+] ' | grep -v timestamp
```

Expected: `SUCCESS: Executed 3 tests`. Both checksum pins passed in both modes. The snapshot diff may only change `0.1.0` to `0.2.0` and the `meta` versions.

- [ ] **Step 7: Commit**

```bash
cd /Users/anoronha/git/modules && git add modules/msk/fingerprint/mislabels && git commit -m "feat(fingerprint/mislabels): take summary and either matrices or pair list"
```

---

### Task 12: Subworkflow `fingerprint_gbcms_batch`

**Files:**

- Modify: `subworkflows/msk/fingerprint_gbcms_batch/main.nf`, `meta.yml`
- Modify: `subworkflows/msk/fingerprint_gbcms_batch/tests/main.nf.test`, `tests/nextflow.config`
- Modify: `subworkflows/msk/fingerprint_gbcms_batch/tests/main.nf.test.snap`, if the new test adds an entry

- [ ] **Step 1: Replace `tests/nextflow.config`**

```groovy
params.fp_large = false

process {
    withName: 'FINGERPRINT_CONTAMINATION' {
        ext.args = "-d 0"
    }

    withName: 'FINGERPRINT_VCFPARSER' {
        ext.args = "-d 0"
    }

    withName: 'FINGERPRINT_COMBINE' {
        ext.args = "-d 0"
    }

    withName: 'FINGERPRINT_CORRELATION.*' {
        ext.args = { params.fp_large ? "--max_heatmap_samples 1 --max_matrix_samples 1" : "" }
    }

    withName: 'FINGERPRINT_MISLABELS' {
        ext.args = { params.fp_large ? "--max_scatter_samples 1" : "" }
    }
}
```

- [ ] **Step 2: Add a large-cohort test to `tests/main.nf.test`**

Insert this test before the file's final closing `}`. It reuses the "with patient" setup, and the checksums are the current snapshot's values, so the same pairs get flagged end to end.

```groovy
    test("sarscov2 - bam - single_end - with patient - large cohort settings") {

        setup {
            run("GBCMS"){
                script "../../../../modules/msk/gbcms/main.nf"
                process {
                    """
                    input[0] = Channel.of(
                                [
                                    [ id:'test', sample:'test', patient: 1 ], // meta map
                                    file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam'], checkIfExists: true),
                                    file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam_bai'], checkIfExists: true),
                                    file(params.test_data['sarscov2']['illumina']['test_vcf'], checkIfExists: true),
                                    "variant_file.vcf"
                                ],
                                [
                                    [ id:'test2', sample:'test2', patient: 2 ], // meta map
                                    file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam'], checkIfExists: true),
                                    file(params.test_data['sarscov2']['illumina']['test_single_end_sorted_bam_bai'], checkIfExists: true),
                                    file(params.test_data['sarscov2']['illumina']['test_vcf'], checkIfExists: true),
                                    "variant_file.vcf"
                                ],
                    )
                    input[1] = file(params.test_data['sarscov2']['genome']['genome_fasta'], checkIfExists: true)
                    input[2] = file(params.test_data['sarscov2']['genome']['genome_fasta_fai'], checkIfExists: true)
                    """
                }
            }
            run("FINGERPRINT_VCFPARSER"){
                script "../../../../modules/msk/fingerprint/vcfparser/main.nf"
                process {
                    """
                    input[0] = GBCMS.out.variant_file
                    """
                }
            }
        }

        when {
            params {
                fp_large = true
            }
            workflow {
                """
                input[0] = FINGERPRINT_VCFPARSER.out.tsv
                input[1] = [file("$baseDir/modules/msk/fingerprint/combine/tests/loci_mapping.tsv", checkIfExists:true)]
                input[2] = "hg19"
                input[3] = Channel.empty()
                input[4] = Channel.of(1, 2)
                """
            }
        }

        then {
            assertAll(
                { assert workflow.success },
                { assert workflow.out.pairs_tsv.size() == 1 },
                { assert workflow.out.overview_png.size() == 1 },
                { assert workflow.out.combined_fp_tsv_patients.size() == 2 },
                { assert path(workflow.out.unexpected_match_txt[0][1]).md5 == "14af9ffece921578088528e9c1663886" },
                { assert path(workflow.out.unexpected_mismatch_txt[0][1]).md5 == "d5c8b66fd71b1e4b20ee403d822cd7b9" }
            )
        }

    }
```

- [ ] **Step 3: Run it and confirm the new test fails**

Run:

```bash
cd /Users/anoronha/git/modules && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm nf-test test subworkflows/msk/fingerprint_gbcms_batch/tests/main.nf.test --profile docker
```

Expected: FAIL, because correlation now needs a 4-element tuple, so every test fails.

- [ ] **Step 4: Replace `subworkflows/msk/fingerprint_gbcms_batch/main.nf`**

```groovy
include { FINGERPRINT_COMBINE           as FINGERPRINT_COMBINE_ALL            } from '../../../modules/msk/fingerprint/combine/main'
include { FINGERPRINT_COMBINE           as FINGERPRINT_COMBINE_POOLS          } from '../../../modules/msk/fingerprint/combine/main'
include { FINGERPRINT_COMBINE           as FINGERPRINT_COMBINE_PATIENTS       } from '../../../modules/msk/fingerprint/combine/main'
include { FINGERPRINT_CORRELATION       as FINGERPRINT_CORRELATION_ALL           } from '../../../modules/msk/fingerprint/correlation/main'
include { FINGERPRINT_CORRELATION       as FINGERPRINT_CORRELATION_POOLS         } from '../../../modules/msk/fingerprint/correlation/main'
include { FINGERPRINT_CORRELATION       as FINGERPRINT_CORRELATION_PATIENTS      } from '../../../modules/msk/fingerprint/correlation/main'
include { FINGERPRINT_MISLABELS         } from '../../../modules/msk/fingerprint/mislabels/main'

workflow FINGERPRINT_GBCMS_BATCH {

    take:
    ch_fp                    // channel: [ val(meta), tsv ]
    ch_liftover_loci_mapping // channel: [ liftover_loci_mapping ]
    default_genome
    ch_pool                  // channel: [ poolid ]
    ch_patients              // channel: [ patientid ]

    main:

    ch_sample_sheet = ch_fp
        .filter { meta, tsv -> meta.patient != null }
        .map { meta, tsv ->
            def is_donor = meta.is_donor != null ? meta.is_donor : false
            "${meta.sample},${meta.patient},${is_donor}\n"
        }
        .collectFile(
            name: 'sample_sheet.csv',
            seed: 'sample,patient,is_donor\n',
            newLine: false,
            sort: true
        )

    // All samples combined into a single group
    FINGERPRINT_COMBINE_ALL(
        ch_fp
            .map { meta, tsv ->
                [[id:"all"], tsv, meta.id, meta.genome ?: default_genome, meta.patient ?: meta.sample]
            }.groupTuple(by:[0]),
        ch_liftover_loci_mapping.first()
    )

    // Samples grouped by pool. The requested pools are collected into one set,
    // so each sample is checked once instead of being paired with every pool.
    ch_pool_ids = ch_pool.unique().collect().map { ids -> [ids as Set] }
    FINGERPRINT_COMBINE_POOLS(
        ch_fp
            .combine(ch_pool_ids)
            .filter { meta, tsv, pool_ids ->
                pool_ids.contains(meta.pool)
            }
            .map { meta, tsv, pool_ids ->
                [[id:meta.pool], tsv, meta.id, meta.genome ?: default_genome, meta.patient ?: meta.sample]
            }.groupTuple(by:[0]),
        ch_liftover_loci_mapping.first()
    )

    // Samples grouped by patient, the same way
    ch_patient_ids = ch_patients.unique().map { patient -> patient.toString() }.collect().map { ids -> [ids as Set] }
    FINGERPRINT_COMBINE_PATIENTS(
        ch_fp
            .combine(ch_patient_ids)
            .filter { meta, tsv, patient_ids ->
                meta.patient != null && patient_ids.contains(meta.patient.toString())
            }.map { meta, tsv, patient_ids ->
                [[id:meta.patient.toString()], tsv, meta.id, meta.genome ?: default_genome, meta.patient ?: meta.sample]
            }.groupTuple(by:[0]),
        ch_liftover_loci_mapping.first()
    )

    FINGERPRINT_CORRELATION_ALL(
        FINGERPRINT_COMBINE_ALL.out.combined_fp_tsv
            .join(FINGERPRINT_COMBINE_ALL.out.vaf_bin)
            .join(FINGERPRINT_COMBINE_ALL.out.samples_tsv),
        []
    )

    FINGERPRINT_CORRELATION_POOLS(
        FINGERPRINT_COMBINE_POOLS.out.combined_fp_tsv
            .join(FINGERPRINT_COMBINE_POOLS.out.vaf_bin)
            .join(FINGERPRINT_COMBINE_POOLS.out.samples_tsv),
        []
    )

    FINGERPRINT_CORRELATION_PATIENTS(
        FINGERPRINT_COMBINE_PATIENTS.out.combined_fp_tsv
            .join(FINGERPRINT_COMBINE_PATIENTS.out.vaf_bin)
            .join(FINGERPRINT_COMBINE_PATIENTS.out.samples_tsv),
        []
    )

    // Matrices for groups up to max_matrix_samples, the pair list above it
    FINGERPRINT_MISLABELS(
        FINGERPRINT_CORRELATION_ALL.out.summary_tsv
            .join(FINGERPRINT_CORRELATION_ALL.out.correlations_tab, remainder: true)
            .join(FINGERPRINT_CORRELATION_ALL.out.observations_tab, remainder: true)
            .join(FINGERPRINT_CORRELATION_ALL.out.pairs_tsv, remainder: true)
            .map { meta, summary, correlations, observations, pairs ->
                [meta, summary, correlations ?: [], observations ?: [], pairs ?: []]
            },
        ch_sample_sheet
            .filter { csv -> csv.readLines().size() >= 3 }
            .first()
    )

    emit:
    combined_fp_tsv_all      = FINGERPRINT_COMBINE_ALL.out.combined_fp_tsv          // channel: [ val(meta), tsv ]
    combined_fp_tsv_pools    = FINGERPRINT_COMBINE_POOLS.out.combined_fp_tsv        // channel: [ val(meta), tsv ]
    combined_fp_tsv_patients = FINGERPRINT_COMBINE_PATIENTS.out.combined_fp_tsv     // channel: [ val(meta), tsv ]
    summary_tsv              = FINGERPRINT_CORRELATION_ALL.out.summary_tsv          // channel: [ val(meta), tsv ]
    pairs_tsv                = FINGERPRINT_CORRELATION_ALL.out.pairs_tsv            // channel: [ val(meta), tsv.gz ]
    overview_png             = FINGERPRINT_CORRELATION_ALL.out.overview_png         // channel: [ val(meta), png ]
    binary_matrix            = FINGERPRINT_CORRELATION_ALL.out.binary_matrix        // channel: [ val(meta), f32, u16 ]
    unexpected_match_pdf     = FINGERPRINT_MISLABELS.out.unexpected_match_pdf       // channel: [ val(meta), pdf ]
    unexpected_match_txt     = FINGERPRINT_MISLABELS.out.unexpected_match_txt       // channel: [ val(meta), txt ]
    unexpected_mismatch_pdf  = FINGERPRINT_MISLABELS.out.unexpected_mismatch_pdf   // channel: [ val(meta), pdf ]
    unexpected_mismatch_txt  = FINGERPRINT_MISLABELS.out.unexpected_mismatch_txt   // channel: [ val(meta), txt ]
}
```

- [ ] **Step 5: Update `subworkflows/msk/fingerprint_gbcms_batch/meta.yml`**

Replace the `output:` section with:

```yaml
output:
  - combined_fp_tsv_all:
      type: file
      description: |
        Combined fingerprint table for all samples
        Structure: [ val(meta), path(combined_fp_tsv) ]
      pattern: "*DPfilter_ALL_FP.txt"
  - combined_fp_tsv_pools:
      type: file
      description: |
        Combined fingerprint table per pool
        Structure: [ val(meta), path(combined_fp_tsv) ]
      pattern: "*DPfilter_ALL_FP.txt"
  - combined_fp_tsv_patients:
      type: file
      description: |
        Combined fingerprint table per patient
        Structure: [ val(meta), path(combined_fp_tsv) ]
      pattern: "*DPfilter_ALL_FP.txt"
  - summary_tsv:
      type: file
      description: |
        Correlation summary for all samples
        Structure: [ val(meta), path(summary_tsv) ]
      pattern: "*_summary.tsv"
  - pairs_tsv:
      type: file
      description: |
        Pair list for all samples, when the group is above max_matrix_samples
        Structure: [ val(meta), path(pairs_tsv) ]
      pattern: "*_pairs.tsv.gz"
  - overview_png:
      type: file
      description: |
        Cohort overview for all samples, when the heatmap is skipped
        Structure: [ val(meta), path(overview_png) ]
      pattern: "*_overview.png"
  - binary_matrix:
      type: file
      description: |
        Correlation and loci overlap matrices as binary files, with --binary_matrix
        Structure: [ val(meta), path(f32), path(u16) ]
      pattern: "*_{correlations.f32,observations.u16}"
  - unexpected_match_pdf:
      type: file
      description: |
        Unexpected match plots
        Structure: [ val(meta), path(pdf) ]
      pattern: "*_unexpected_match.pdf"
  - unexpected_match_txt:
      type: file
      description: |
        Flagged unexpected matches
        Structure: [ val(meta), path(txt) ]
      pattern: "*_unexpected_match.txt"
  - unexpected_mismatch_pdf:
      type: file
      description: |
        Unexpected mismatch plots
        Structure: [ val(meta), path(pdf) ]
      pattern: "*_unexpected_mismatch.pdf"
  - unexpected_mismatch_txt:
      type: file
      description: |
        Flagged unexpected mismatches
        Structure: [ val(meta), path(txt) ]
      pattern: "*_unexpected_mismatch.txt"
```

- [ ] **Step 6: Run the tests, without updating snapshots**

Run:

```bash
cd /Users/anoronha/git/modules && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm nf-test test subworkflows/msk/fingerprint_gbcms_batch/tests/main.nf.test --profile docker
```

Expected: `SUCCESS: Executed 3 tests`. The two existing tests must pass against the **unchanged** snapshot. Their snapshots cover only the combined table and the mislabel `.txt` files, which must not change. The new test has no snapshot call.

If an existing test fails on its snapshot, don't update it. Find out which output changed and why.

- [ ] **Step 7: Commit**

```bash
cd /Users/anoronha/git/modules && git add subworkflows/msk/fingerprint_gbcms_batch && git commit -m "feat(fingerprint_gbcms_batch): wire binary hand-off and pair list; group pools and patients without a cross product"
```

---

### Task 13: Lint, formatting, and every fingerprint test

**Files:** whatever lint reports, limited to the components above

- [ ] **Step 1: nf-core lint for the three modules and the subworkflow**

Run:

```bash
cd /Users/anoronha/git/modules && for m in fingerprint/combine fingerprint/correlation fingerprint/mislabels; do PATH=$HOME/miniforge/envs/nf-core/bin:$PATH nf-core modules --git-remote https://github.com/mskcc-omics-workflows/modules.git -b feature/fingerprint_batch_scaling lint $m 2>&1 | tail -25; done; PATH=$HOME/miniforge/envs/nf-core/bin:$PATH nf-core subworkflows --git-remote https://github.com/mskcc-omics-workflows/modules.git -b feature/fingerprint_batch_scaling lint fingerprint_gbcms_batch 2>&1 | tail -25
```

Expected: no `[✗]` failures. The branch isn't on the remote yet. If lint refuses to run for that reason, run it with `-b module/fingerprintparser`, which only selects the remote for metadata; the local files are what get linted. Note that in the final report.

Fix failures in `meta.yml` or `main.nf` (usually a `meta.yml` output key that doesn't match the `main.nf` pattern). List warnings in the final report without fixing them, unless they're in lines this plan added.

- [ ] **Step 2: Prettier**

Run:

```bash
cd /Users/anoronha/git/modules && prettier --check modules/msk/fingerprint/*/meta.yml subworkflows/msk/fingerprint_gbcms_batch/meta.yml docs/superpowers/specs/2026-11-25-fingerprint-batch-scaling-design.md docs/superpowers/plans/2026-11-25-fingerprint-batch-scaling.md
```

Expected: `All matched files use Prettier code style!`. If not, run `prettier --write` on the files it lists and check the diff is formatting only.

- [ ] **Step 3: Every test tagged with a changed component**

Run:

```bash
cd /Users/anoronha/git/modules && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm nf-test test --tag fingerprint/combine --profile docker
```

Expected: SUCCESS for every test, including `fingerprint/correlation`, `fingerprint/mislabels` and the subworkflow, which carry the tag. `fingerprint/vcfparser` and `fingerprint/contamination` don't depend on `combine` and were not changed.

- [ ] **Step 4: Commit any lint or format fixes**

```bash
cd /Users/anoronha/git/modules && git status --short && git add -u modules/msk/fingerprint subworkflows/msk/fingerprint_gbcms_batch docs/superpowers && git commit -m "chore: lint and format fixes for fingerprint scaling" || echo "nothing to commit"
```

---

### Task 14: Scale test on IRIS

**Files:**

- Create: `tests/fingerprint_scaling/iris/make_scale_set.R`
- Create: `tests/fingerprint_scaling/iris/bundle_scale_test.sh`

- [ ] **Step 1: Write `tests/fingerprint_scaling/iris/make_scale_set.R`**

```r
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
```

- [ ] **Step 2: Write `tests/fingerprint_scaling/iris/bundle_scale_test.sh`**

```bash
#!/usr/bin/env bash
# Writes a self-contained SLURM job for the IRIS scale test, with the three
# module scripts and the generators embedded, so nothing needs copying to IRIS.
# Usage: bundle_scale_test.sh <out.sbatch> <n_samples>
set -euo pipefail
out=$1
n=$2
repo=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
embed() {
    printf "cat > bin/%s <<'FP_EMBED_EOF'\n" "$(basename "$1")"
    cat "$repo/$1"
    printf "FP_EMBED_EOF\n"
}
{
    cat <<EOF
#!/bin/bash
#SBATCH --job-name=fp_scale_${n}
#SBATCH --partition=cpu
#SBATCH --cpus-per-task=8
#SBATCH --mem=96G
#SBATCH --time=12:00:00
#SBATCH --output=fp_scale_${n}_%j.log
set -euo pipefail
N=${n}
mkdir -p bin
EOF
    embed modules/msk/fingerprint/combine/resources/usr/bin/complete_FP_table.R
    embed modules/msk/fingerprint/correlation/resources/usr/bin/plot_gbcm.R
    embed modules/msk/fingerprint/mislabels/resources/usr/bin/unexpected_match_mismatch.R
    embed tests/fingerprint_scaling/synthetic.R
    embed tests/fingerprint_scaling/iris/make_scale_set.R
    cat <<'EOF'
export SINGULARITY_CACHEDIR=${SINGULARITY_CACHEDIR:-$PWD/singularity_cache}
mkdir -p "$SINGULARITY_CACHEDIR" "out_${N}"
COMBINE_IMG=docker://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-plyr_r-tidyverse:8c0daffb3624cb66
CORR_IMG=docker://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-ggforce_pruned:5c045bc9fea1dbd5
export OPENBLAS_NUM_THREADS=8 OMP_NUM_THREADS=8 MKL_NUM_THREADS=8
step() {
    local name=$1; shift
    /usr/bin/time -v -o "time_${N}_${name}.txt" "$@"
    echo "== ${name}: $(grep -E 'Elapsed \(wall|Maximum resident' "time_${N}_${name}.txt" | tr -s ' ' | tr '\n' ' ')"
}
step generate singularity exec "$CORR_IMG" Rscript bin/make_scale_set.R "data_${N}" "${N}" 8
step combine singularity exec "$COMBINE_IMG" Rscript bin/complete_FP_table.R \
    -i "data_${N}/input.tsv" -l "data_${N}/mapper.tsv" -o "out_${N}" -p all -t 8
step correlation singularity exec "$CORR_IMG" Rscript bin/plot_gbcm.R \
    --vaf_bin "out_${N}/all_vaf.bin" --samples "out_${N}/all_samples.tsv" -o "out_${N}" -p all \
    --max_heatmap_samples 500 --max_matrix_samples 10000 --threads 8
if [ -f "out_${N}/all_correlations.tab" ]; then
    PAIR_INPUT="-c out_${N}/all_correlations.tab -n out_${N}/all_observations.tab"
else
    PAIR_INPUT="-p out_${N}/all_pairs.tsv.gz"
fi
step mislabels singularity exec "$COMBINE_IMG" Rscript bin/unexpected_match_mismatch.R \
    -r all -o "out_${N}" -i "data_${N}/sheet.csv" -s "out_${N}/all_summary.tsv" ${PAIR_INPUT} --max_scatter_samples 500
ls -l "out_${N}"
du -sh "data_${N}" "out_${N}"
EOF
} > "$out"
echo "wrote $out"
```

- [ ] **Step 3: Check disk space, build both jobs and submit them**

Run:

```bash
hpcgate disk
chmod +x /Users/anoronha/git/modules/tests/fingerprint_scaling/iris/bundle_scale_test.sh
S=/private/tmp/claude-503/-Users-anoronha-git-modules/77bef599-9483-4852-ae97-0c6cdb910901/scratchpad
/Users/anoronha/git/modules/tests/fingerprint_scaling/iris/bundle_scale_test.sh $S/fp_scale_10000.sbatch 10000
/Users/anoronha/git/modules/tests/fingerprint_scaling/iris/bundle_scale_test.sh $S/fp_scale_50000.sbatch 50000
hpcgate submit --local $S/fp_scale_10000.sbatch -D /data1/core005/noronhaa/fp_scaling
hpcgate submit --local $S/fp_scale_50000.sbatch -D /data1/core005/noronhaa/fp_scaling
```

The 50,000-sample job needs about 27 GB for inputs plus about 20 GB of outputs under `/data1/core005/noronhaa/fp_scaling`. If `hpcgate disk` shows less than 80 GB free there, submit only the 10,000-sample job and ask the user before the second one.

Expected: two job IDs. Follow them with `hpcgate status`.

- [ ] **Step 4: Read the results**

When each job finishes, read its log with `hpcgate tail /data1/core005/noronhaa/fp_scaling/fp_scale_<n>_<jobid>.log`. Each `== <step>:` line gives the wall time and the maximum resident set size.

Check:

- the 10,000-sample run wrote `all_correlations.tab`, `all_summary.tsv` and `all_overview.png`, and no PDF heatmap;
- the 50,000-sample run wrote `all_pairs.tsv.gz` and no `.tab` files;
- `mislabels` finished in both.

If a step failed, read the log, fix the script with a new failing check in the matching `test_*.R` first, then rerun Tasks 10–13 as needed and resubmit.

- [ ] **Step 5: Record the results in the spec and set TRACE's resource values**

Add a table under `## Testing` item 7 in the spec, with the wall time and peak RSS per step at 10,000 and 50,000 samples, dated. Then work out the coefficients Task 15 uses:

- `combine_gb_per_sample` = (peak RSS of `combine` at 50,000, in GB) / 50000 × 1.25, rounded up to 4 decimals;
- `correlation_factor` = (peak RSS of `correlation` at 50,000, in bytes) / (size of `all_vaf.bin` at 50,000) × 1.25, rounded up to 1 decimal.

Write both numbers in the spec next to the table. If either step's wall time at 50,000 exceeds 2 hours, say so in the spec. TRACE's docs will then tell users to raise `--max_time`.

- [ ] **Step 6: Ask the user about the scale-test data**

The synthetic data under `/data1/core005/noronhaa/fp_scaling` (`data_*`, `out_*`, `singularity_cache`) is about 50 GB. Ask the user whether to keep it or delete it. Deletion is a recursive delete, which the user reviews. Don't delete it yourself.

- [ ] **Step 7: Commit**

```bash
cd /Users/anoronha/git/modules && git add tests/fingerprint_scaling/iris docs/superpowers/specs/2026-11-25-fingerprint-batch-scaling-design.md && git commit -m "test: IRIS scale test for the fingerprint batch path; record timings"
```

---

### Task 15: STOP. Ask to push the modules branch

TRACE installs modules from the remote, so the modules branch has to be on GitHub before Task 16.

- [ ] **Step 1: Summarize and ask**

Show the user:

- `git -C /Users/anoronha/git/modules log --oneline module/fingerprintparser..feature/fingerprint_batch_scaling`;
- that every R check and nf-test passed (give the counts);
- the scale-test numbers.

Then ask: "Can I push `feature/fingerprint_batch_scaling` to `origin` (mskcc-omics-workflows/modules)? TRACE needs it on the remote to update its modules."

- [ ] **Step 2: Push only after a yes**

```bash
git -C /Users/anoronha/git/modules push -u origin feature/fingerprint_batch_scaling
```

If the user says no, stop the plan here and report where things stand.

---

### Task 16: TRACE: update modules, add parameters and resources

**Files (all in `~/git/trace_speedup`):**

- Modify, through nf-core: `modules/msk/fingerprint/{combine,correlation,mislabels}/**`, `subworkflows/msk/fingerprint_gbcms_batch/**`, `modules.json`
- Modify: `nextflow.config`, `nextflow_schema.json`, `conf/modules.config`, `docs/usage.md`, `CHANGELOG.md`, `tests/default.nf.test.snap`

- [ ] **Step 1: Update the subworkflow and its modules from the pushed branch**

Run:

```bash
cd /Users/anoronha/git/trace_speedup && git branch --show-current && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH nf-core subworkflows --git-remote https://github.com/mskcc-omics-workflows/modules.git -b feature/fingerprint_batch_scaling update fingerprint_gbcms_batch --update-deps --no-preview
```

Expected: the branch prints as `enhancement/fingerprint_batch_scaling`, then nf-core reports the subworkflow and the three modules updated. If it prompts, accept the update for those four components only.

Then verify:

```bash
cd /Users/anoronha/git/trace_speedup && for m in combine correlation mislabels; do diff -rq modules/msk/fingerprint/$m /Users/anoronha/git/modules/modules/msk/fingerprint/$m; done; diff -rq subworkflows/msk/fingerprint_gbcms_batch /Users/anoronha/git/modules/subworkflows/msk/fingerprint_gbcms_batch; grep -A3 '"fingerprint/combine"\|"fingerprint_gbcms_batch"' modules.json | grep -E 'branch|git_sha'
```

Expected: no `diff` output, and `modules.json` shows branch `feature/fingerprint_batch_scaling` with the pushed SHA for those components. If nf-core fails or prompts in a way you can't answer, stop and report BLOCKED with its output.

- [ ] **Step 2: Add the parameters to `nextflow.config`**

In the `params` block, right after the line `    self_contained             = true`, add:

```groovy

    // Large cohort limits for the batch fingerprint steps
    max_heatmap_samples        = 500
    max_matrix_samples         = 10000
    max_scatter_samples        = 500
    binary_matrix              = false
```

- [ ] **Step 3: Add the parameters to `nextflow_schema.json`**

Insert this object in `$defs`, directly after the closing `},` of `"input_output_options"` (the line before `"reference_genome_options": {`):

```json
        "large_cohort_options": {
            "title": "Large cohort options",
            "type": "object",
            "fa_icon": "fas fa-users",
            "description": "Limits that keep the batch fingerprint steps fast, and their outputs readable, for large runs.",
            "properties": {
                "max_heatmap_samples": {
                    "type": "integer",
                    "default": 500,
                    "minimum": 1,
                    "description": "Draw the pdf/html correlation heatmap only for groups with at most this many samples. Larger groups get a PNG overview instead.",
                    "fa_icon": "fas fa-th"
                },
                "max_matrix_samples": {
                    "type": "integer",
                    "default": 10000,
                    "minimum": 1,
                    "description": "Write full correlation and observation matrices only for groups with at most this many samples. Larger groups get a pair list (every same-patient pair and every pair with correlation of at least 0.195) and a summary instead.",
                    "fa_icon": "fas fa-table"
                },
                "max_scatter_samples": {
                    "type": "integer",
                    "default": 500,
                    "minimum": 1,
                    "description": "Draw the per-pair scatter pages of the mislabel PDFs only for groups with at most this many samples. The histogram page is always drawn.",
                    "fa_icon": "fas fa-braille"
                },
                "binary_matrix": {
                    "type": "boolean",
                    "default": false,
                    "description": "Also write the full correlation (float32) and observation (uint16) matrices as binary files, at any group size.",
                    "fa_icon": "fas fa-file-code"
                }
            }
        },
```

In `allOf`, add a reference right after the `input_output_options` one:

```json
        {
            "$ref": "#/$defs/large_cohort_options"
        },
```

Then validate the JSON: `~/miniforge/envs/fp-scaling/bin/Rscript -e 'jsonlite::fromJSON("nextflow_schema.json"); cat("valid\n")'`, run from `~/git/trace_speedup`. Expected: `valid`.

- [ ] **Step 4: Update `conf/modules.config`**

Replace the existing `withName: 'FINGERPRINT_CORRELATION_ALL|FINGERPRINT_CORRELATION_POOLS|FINGERPRINT_CORRELATION_PATIENTS'` block with:

```groovy
    withName: 'FINGERPRINT_CORRELATION_ALL|FINGERPRINT_CORRELATION_POOLS|FINGERPRINT_CORRELATION_PATIENTS' {
        ext.args = {
            [
                params.self_contained      ? "--self_contained" : "",
                params.max_heatmap_samples ? "--max_heatmap_samples ${params.max_heatmap_samples}" : "",
                params.max_matrix_samples  ? "--max_matrix_samples ${params.max_matrix_samples}" : "",
                params.binary_matrix       ? "--binary_matrix" : ""
            ].findAll { it }.join(' ')
        }
        publishDir = [
            path: { "${params.outdir}/fingerprint_correlation" },
            mode: params.publish_dir_mode,
            saveAs: { filename -> filename.equals('versions.yml') ? null : filename }
        ]
    }

    withName: 'FINGERPRINT_MISLABELS' {
        ext.args = { params.max_scatter_samples ? "--max_scatter_samples ${params.max_scatter_samples}" : "" }
    }

    // The all-samples steps scale with the run size. Memory per sample comes from
    // the IRIS scale test (spec, Testing item 7).
    withName: 'FINGERPRINT_COMBINE_ALL' {
        cpus   = 8
        memory = { "${((4 + Math.ceil(fp_tsv.size() * COMBINE_GB_PER_SAMPLE)) as long) * task.attempt} GB" }
    }

    withName: 'FINGERPRINT_CORRELATION_ALL' {
        cpus   = 8
        memory = { "${((4 + Math.ceil(vaf_bin.size() * CORRELATION_FACTOR / 1e9)) as long) * task.attempt} GB" }
    }
```

Then replace the two placeholders with the numbers Task 14 Step 5 recorded in the spec: `COMBINE_GB_PER_SAMPLE` with `combine_gb_per_sample` (for example `0.0006`) and `CORRELATION_FACTOR` with `correlation_factor` (for example `3.0`). Check with `grep -n 'COMBINE_GB_PER_SAMPLE\|CORRELATION_FACTOR' conf/modules.config` that none remain. Expected: no output.

- [ ] **Step 5: Document the parameters**

At the end of `docs/usage.md`, add:

```markdown
## Large cohorts

The batch fingerprint steps (combine, correlation, mislabels) run on every sample in the run together, so their cost grows with the number of samples. Four parameters keep large runs fast and their outputs usable:

| Parameter               | Default | Effect                                                                                                                                                                                            |
| ----------------------- | ------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `--max_heatmap_samples` | 500     | Above this, the pdf/html heatmap is replaced by `<group>_overview.png`.                                                                                                                           |
| `--max_matrix_samples`  | 10000   | Above this, `<group>_correlations.tab` and `<group>_observations.tab` are replaced by `<group>_pairs.tsv.gz` (every same-patient pair, plus every pair with correlation ≥ 0.195) and the summary. |
| `--max_scatter_samples` | 500     | Above this, the mislabel PDFs keep only their histogram page. The flagged-pair tables are unaffected.                                                                                             |
| `--binary_matrix`       | false   | Also write the full matrices as `<group>_correlations.f32` (float32) and `<group>_observations.u16` (uint16), column-major in the order of `<group>_samples.tsv`.                                 |

The mislabel cutoffs don't change with these settings: the same pairs are flagged whether `mislabels` reads the matrices or the pair list. On IRIS, every task is capped by `--max_time` (2 h by default); raise it for runs larger than the measured limits in the scale test.
```

Then run `prettier --write docs/usage.md` from `~/git/trace_speedup` to align the table.

- [ ] **Step 6: Changelog**

In `CHANGELOG.md`, under `### \`Added\``, add a bullet after the `#7` one:

```markdown
- Large-cohort limits for the batch fingerprint steps (`--max_heatmap_samples`, `--max_matrix_samples`, `--max_scatter_samples`, `--binary_matrix`), with fingerprint modules updated to scale to 50,000 samples
```

- [ ] **Step 7: Run the pipeline test and review the snapshot**

Run:

```bash
cd /Users/anoronha/git/trace_speedup && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm nf-test test tests/default.nf.test --profile +docker
```

Expected: the test runs and fails only on the snapshot, because of new files (`*_vaf.bin`, `*_samples.tsv`, `*_summary.tsv`) and changed versions. If the workflow itself fails, stop and debug; don't update the snapshot.

Then:

```bash
cd /Users/anoronha/git/trace_speedup && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH JAVA_HOME=$HOME/miniforge/envs/nf-core/lib/jvm nf-test test tests/default.nf.test --profile +docker --update-snapshot && git diff tests/default.nf.test.snap | grep '^[-+] ' | grep -v timestamp | head -60
```

Expected: the diff includes:

- new file names and checksums;
- version changes (`complete_FP_table.R: 0.2.0`, `plot_gbcm.R: 0.3.0`, `unexpected_match_mismatch.R: 0.2.0`);
- possibly changed `*_correlations.tab` checksums (last digit).

`*_unexpected_match.txt`, `*_unexpected_mismatch.txt` and `*DPfilter_ALL_FP.txt` checksums must **not** change. If one does, stop and investigate.

- [ ] **Step 8: Lint and commit**

Run:

```bash
cd /Users/anoronha/git/trace_speedup && prettier --check nextflow_schema.json docs/usage.md CHANGELOG.md && PATH=$HOME/miniforge/envs/nf-core/bin:$PATH nf-core pipelines lint --dir . 2>&1 | tail -20
```

Expected: prettier passes, and lint reports no new failures compared with `dev`. If unsure, run the same lint on a `dev` checkout through `git stash` and compare. List warnings in the report.

```bash
cd /Users/anoronha/git/trace_speedup && git branch --show-current && git add -A modules subworkflows modules.json nextflow.config nextflow_schema.json conf/modules.config docs/usage.md CHANGELOG.md tests/default.nf.test.snap && git diff --cached --stat && git commit -m "feat: large-cohort limits for batch fingerprinting; update fingerprint modules"
```

Expected: the branch is `enhancement/fingerprint_batch_scaling`. Don't push. TRACE's push and PR are the user's call. Ask them, and remind them that `gh` needs the work account and the remote uses the `github-work` SSH alias.

---

### Task 17: Final review

- [ ] **Step 1: Whole-branch review**

Use superpowers:requesting-code-review on:

- `module/fingerprintparser..feature/fingerprint_batch_scaling` in `~/git/modules`;
- `origin/dev..enhancement/fingerprint_batch_scaling` in `~/git/trace_speedup`.

Check against the spec. Fix Critical and Important findings test-first, following the tasks above.

- [ ] **Step 2: Report**

Tell the user:

- what changed;
- the test results (R check counts, nf-test counts);
- the scale-test table;
- lint warnings left as they were;
- anything the plan expected but didn't find.

Leave the open items for them:

- the TRACE push and PR;
- deleting the IRIS scale-test data;
- `fingerprintdb` support for `pairs.tsv.gz` (out of scope).
