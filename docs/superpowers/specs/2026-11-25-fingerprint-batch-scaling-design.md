# Fingerprint batch scaling: design

Date: 2026-11-25
Branch: `module/fingerprintparser`
Components: `fingerprint/combine`, `fingerprint/correlation`, `fingerprint/mislabels`, `subworkflows/msk/fingerprint_gbcms_batch`, and the TRACE pipeline that installs them (`~/git/trace_speedup`).

## Goal

Run the all-samples path of `fingerprint_gbcms_batch` (combine, then correlation, then mislabels) on up to 50,000 samples × 18,517 loci in one run. Runs below the new size limits keep today's outputs, apart from the changes listed under "Behaviour changes for small runs".

## Why the current code fails at scale

Times below were measured on a Mac (single thread, local disk, synthetic data at 18,517 loci). The 50,000-sample figures are extrapolated.

| Step                                                         | Today                                                      | Problem                                                  |
| ------------------------------------------------------------ | ---------------------------------------------------------- | -------------------------------------------------------- |
| `complete_FP_table.R`, reading samples                       | 104 ms/sample, about 90 min at 50,000                      | `separate`, `merge` and `str_replace` run on each sample |
| `complete_FP_table.R`, `rbind` in a loop                     | 130 s at 1,000; grows with samples² (about 90 h at 50,000) | each `rbind` copies the whole table built so far         |
| `plot_gbcm.R`, `cor(use = "pairwise.complete.obs")`          | about 50 min at 10,000; about 21 h at 50,000               | single-threaded                                          |
| `plot_gbcm.R` and `unexpected_match_mismatch.R`, long format | fails above about 46,340 samples                           | n² rows exceeds R's 2^31 row limit                       |
| `correlations.tab` written as text                           | about 45 GB at 50,000                                      | too large to write or to ingest                          |
| heatmap PDF/HTML                                             | 100M+ tiles, each with a tooltip                           | can't finish, and couldn't be read if it did             |
| `unexpected_match_mismatch.R:126`                            | per-row `apply()` builds the pair keys                     | hours at 10,000                                          |
| subworkflow `combine(ch_patients).filter`                    | samples × patients channel items                           | memory in the Nextflow head job                          |

On the same data, the matrix-multiplication form of pairwise-complete Pearson took 1–2 min extrapolated to 10,000 samples and matched `cor()` to 1.6e-14. Reading samples straight into a pre-allocated matrix took 16 ms/sample. The hand-off file between processes is not a bottleneck: re-reading it took 0.4–0.6 s at 1,000 samples.

## Decisions

1. **The processes stay separate.** Correlation is not moved into `combine`, because the hand-off is cheap.
2. **Parallelism is inside each task (approach A).** `combine` reads samples on several workers, and `correlation` uses multithreaded BLAS over column blocks. Work is not split across Nextflow tasks; that can be designed later if needed.
3. **`combine` keeps publishing today's wide table byte for byte.** It also writes a binary VAF matrix and a sample file for `correlation`.
4. **The detailed heatmap is skipped above `--max_heatmap_samples`.** A PNG overview is drawn instead.
5. **Text matrices are replaced above `--max_matrix_samples`** by a pair list and a summary. A compact binary matrix can be requested with `--binary_matrix` at any size.
6. **The pair list keeps all same-patient pairs plus any pair with r ≥ `--pair_floor`** (default 0.195, the unexpected-match cutoff). A ceiling at the mismatch cutoff was considered and rejected:
   - same-patient pairs are few, since their count grows with samples per patient and not with cohort size;
   - `mislabels` uses all of them;
   - `fingerprintdb` needs the high same-patient pairs to build clusters.
7. **The `mislabels` scatter pages are drawn only when the group is at or below `--max_scatter_samples` and every pair the page shows is available.** Above the scatter limit, the PDF holds only the histogram page.
8. **`mislabels` drops self-comparisons,** as its existing comment says it should.
9. **Mislabel cutoffs are unchanged** (match ≥ 0.195, mismatch ≤ 0.785, `Loci_Status` at 10 loci).
10. **Hand-off values are float64, not float32,** so correlations match today's values.

Leaving every new option unset reproduces today's behaviour, apart from the changes below.

## Behaviour changes for small runs

- **New outputs:** `combine` writes `<id>_vaf.bin` and `<id>_samples.tsv`, and `correlation` writes `<id>_summary.tsv`.
- **Last digit of `_correlations.tab`:** the matrix-multiplication method differs from `cor()` by about 1e-14. `write.table` prints 15 significant digits, so the last digit of some values changes and the snapshots need updating. `mislabels` rounds to 2 decimals first, so a flag changes only if a value sits exactly on a rounding edge.
- **`mislabels` PDFs:** self-pairs are no longer counted, so the mismatch histogram and the "Pool Mean − SD" annotation change. The `.txt` tables don't change, because a self-pair correlates at 1.0 and can never be flagged.
- **Empty sets:** with self-pairs gone, a group can have no same-patient pairs at all; 0.1.0 never hit that case because self-pairs were always there. In 0.2.0 an empty set gives a histogram of zero counts and no per-patient page, instead of an error.
- **Constant samples:** when a sample's VAFs are constant on the loci it shares with another sample, at a value not exactly representable in binary (0.3, say), 0.3.0 reports NA for that pair. 0.2.0 reported a value near 0, and a diagonal of 1 when the sample is constant everywhere. With few shared loci, this can happen in real data.
- **`complete_FP_table.R --depth_filter`:** now parsed as an integer. Today a value passed on the command line is compared as text, so `DP >= "20"` fails for a depth of 100. Runs using the default are unaffected.
- **Version strings:**
  - `complete_FP_table.R` 0.2.0
  - `plot_gbcm.R` 0.3.0 (the module currently reports `0.1.0` for script 0.2.0)
  - `unexpected_match_mismatch.R` 0.2.0

## Data flow

```
fp.tsv × N ─► COMBINE ─┬─ <dp>DPfilter_ALL_FP.txt   published, byte-identical to today
                       ├─ <id>_vaf.bin              loci × samples, float64, NA kept
                       └─ <id>_samples.tsv          column order and patient
                ▼
           CORRELATION
               always:            <id>_summary.tsv
               n ≤ matrix limit:  <id>_correlations.tab, <id>_observations.tab   (today's format)
               n > matrix limit:  <id>_pairs.tsv.gz
               --binary_matrix:   <id>_correlations.f32, <id>_observations.u16
               n ≤ heatmap limit and full matrix held: <id>_<type>.pdf, .html   (today)
               otherwise:         <id>_overview.png
                ▼
           MISLABELS   reads the matrices, or the pair list and summary
```

`n` is the number of samples in the group. With `-f`, the tables still cover every sample, as they do today. The filter only selects which samples are plotted, and `--max_heatmap_samples` counts those.

**Unchanged and verified during planning:** 0.1.0 already leaves out pairs involving a sample missing from the sample sheet, because its `data.table` subsetting treats an NA condition as FALSE. 0.1.0 also orients and orders flagged pairs in a fixed way: `Sample2` is the name that sorts first in C (byte) order, and rows are sorted by `Sample2`, then `Sample1`, in that order. 0.2.0 keeps both behaviours.

## Component: `fingerprint/combine` (`complete_FP_table.R` 0.2.0)

**Arguments:** today's arguments, plus `--threads N` (default 1) and `--prefix` (default `batch`, which names the two new files). `--depth_filter` becomes an integer. Samples with no loci passing the filter are left out of all three outputs, as 0.1.0 leaves them out of the table.

**Steps:**

1. Read `input.tsv` and validate every row before reading any sample file:
   - the genome build is one of hg19, hg38, GRCh37 or GRCh38 (case-insensitive);
   - the file exists;
   - no sample ID is repeated.

   Report every problem at once and exit non-zero.

2. Read the liftover map and build `Loci_hg19` / `Loci_hg38` as today. If either column has duplicates, stop with an error; the TRACE map is one-to-one at 18,517 rows.
3. Sort the samples by `patient`, then `sample_id`, as today. This sets the column order.
4. Allocate a loci × samples float64 matrix filled with NA. Rows follow the order `merge(hg19_hg38_mapper, wide, all.x = TRUE)` produces today.
5. Read the samples with `parallel::mclapply` using `--threads` workers. Each worker applies today's per-sample rules and returns row indices, VAFs and genotypes:
   - parse `REF:n ALT:m` into a depth (a missing second count is 0);
   - keep loci with depth ≥ `depth_filter`;
   - set a missing VAF to 0 on loci that pass;
   - remove the first `chr`;
   - look up the row for the sample's build;
   - round VAFs to 5 decimals.

   Loci that fail the filter or are missing from the sample stay NA. The main process fills the VAF matrix and a matching genotype store.

6. Write `<dp>DPfilter_ALL_FP.txt` byte-identical to today:
   - columns `Loci_hg19`, `Loci_hg38`, every `Genotype_<sample>`, then every `VAF_<sample>`;
   - numbers formatted per column as `apply(df, 2, as.character)` formats them today (`as.matrix` calls `format()` per column, padding to a common width and number of decimals);
   - `NA` where values are missing;
   - tab-separated, unquoted, with no row names.
7. Write `<id>_vaf.bin`: the VAF matrix as raw float64 (`writeBin`, little-endian), column-major, rows in the same order as step 6.
8. Write `<id>_samples.tsv` with columns `index, sample, patient, n_loci_passing`, in column order. `patient` is the value `combine` received, which is `meta.patient ?: meta.sample` in the subworkflow.

**Module:**

- New outputs `vaf_bin` and `samples_tsv`.
- The script gets `--threads ${task.cpus}`.
- The label stays `process_single`, and pipelines raise resources per alias.
- The stub creates all three outputs.
- `meta.yml` is updated to match.

## Component: `fingerprint/correlation` (`plot_gbcm.R` 0.3.0)

**Input:** `tuple val(meta), path(combined_fp_tsv), path(vaf_bin), path(samples_tsv)` and `val(filter_term)`. The script reads `vaf_bin` and `samples_tsv`. `combined_fp_tsv` stays an input so the interface remains readable, but the script doesn't parse it. The loci count is the file size divided by 8 × the sample count; the script stops if that doesn't divide exactly.

**Arguments:**

- `-t` becomes `--vaf_bin`, plus `--samples`.
- `-o`, `-p`, `-f` and `-s` are kept.
- New: `--max_heatmap_samples`, `--max_matrix_samples`, `--pair_floor` (default 0.195), `--binary_matrix` and `--threads`.
- New, mainly for tests: `--block_size` (default 2000) and `--overview_max_px` (default 10000).
- The limits default to unset, meaning no limit.

**Pool filter (`-f`):** as today, the filter selects the plotted samples (`grepl(pool, name)`). The tables, summary and pair list cover every sample.

**Correlation:**

- Split the columns into blocks of about 2,000. For each block pair (bi ≤ bj), with `M` the 0/1 observed matrix and `Z` the values with NA set to 0:
  - `N = MᵢᵀMⱼ`
  - `Sx = ZᵢᵀMⱼ`
  - `Sy = MᵢᵀZⱼ`
  - `Sxx = (Zᵢ²)ᵀMⱼ`
  - `Syy = Mᵢᵀ(Zⱼ²)`
  - `Sxy = ZᵢᵀZⱼ`
  - `r = (N·Sxy − Sx·Sy) / sqrt((N·Sxx − Sx²)(N·Syy − Sy²))`
- `r` is NA when N < 2 or either variance term is at or below 1e-12 of N·Sxx, which counts as zero (after each column is centred on its own mean). Otherwise `r` is clamped to [−1, 1].
- The diagonal is set to exactly 1 where the variance is positive, matching `cor()`.
- The observations matrix is `N`, the same values as today's `crossprod(!is.na(x))`.
- The module exports `OPENBLAS_NUM_THREADS`, `OMP_NUM_THREADS` and `MKL_NUM_THREADS` as `task.cpus`.

**Outputs, in order** (every table is written before any plot):

1. **`<id>_summary.tsv`, always.** One row per category × bin.
   - **Category:** `same_patient`, `different_patient` or `self`, using the patients in `samples_tsv`.
   - **Bin:** `r` rounded to 2 decimals, from −1.00 to 1.00, or `NA`.
   - **Count:** each unordered pair once (i < j), with self-pairs counted only in `self`.

   Two extra rows, with `category` set to `n_samples` and `n_loci`, carry those counts.

2. **`_correlations.tab` and `_observations.tab`, when n ≤ `--max_matrix_samples`.** The full matrices, written with `write.table(..., sep = "\t")` as today.
3. **`<id>_pairs.tsv.gz`, when n > `--max_matrix_samples`.** Columns are `Sample1 Sample2 Correlation Observation`, with i < j in column order and correlations written to 15 significant digits. The rows are written with `write.table` through one open gzip connection, the same conversion the `.tab` matrices use, so `mislabels` rounds the same values in both modes. `fwrite` with `append` and `compress = "gzip"` was tried and produced corrupt files in data.table 1.17.8. It holds every same-patient pair and any pair with `r ≥ --pair_floor`, streamed block by block.
4. **`<id>_correlations.f32` and `<id>_observations.u16`, when `--binary_matrix` is set.** Correlations are little-endian float32 with NaN for NA; observations are uint16 (they can't exceed 18,517). Both are column-major in `samples_tsv` order and written block by block.
5. **`<id>_<type>.pdf` and `.html`, when n ≤ `--max_heatmap_samples` and n ≤ `--max_matrix_samples`.** Today's plots, drawn from today's long-format data.
6. **`<id>_overview.png`, otherwise.** Same viridis scale (−1 to 1, `direction = -1`), NA in grey, and a title with the group and loci count.
   - Up to 10,000 samples the image is one pixel per sample.
   - Above that, it is capped at 10,000 px a side, and each pixel shows the highest `r` in its block of samples.
   - It is built block by block, so the full matrix is never held.

**Module:**

- New outputs `summary_tsv`, `pairs_tsv`, `overview_png` and `binary_matrix`.
- Every output not produced at all sizes is `optional: true`, including `heatmap_pdf`, `heatmap_html`, `correlations_tab` and `observations_tab`.
- The version string is corrected.
- The stub and `meta.yml` are updated.

## Component: `fingerprint/mislabels` (`unexpected_match_mismatch.R` 0.2.0)

**Input:** `tuple val(meta), path(summary_tsv), path(correlations_tab), path(observations_tab), path(pairs_tsv)` and `path(sample_sheet)`. An input that doesn't apply is passed as `[]`. The script needs either both matrices or the pair list, and stops if it gets neither or both.

**Arguments:** new `-s/--summary` (required with `--pairs`; in matrix mode the group size comes from the matrix), `-p/--pairs` and `--max_scatter_samples` (unset means no limit). `-r`, `-o`, `-i`, `-c` and `-n` are kept. For each set, the script writes one line to stderr giving the pair count, pool mean and SD, and interval counts, so tests can compare the two modes without reading PDFs.

**Matrix mode:**

- Build the pair table from the upper triangle (i < j) of the two matrices. This replaces the `melt` of both triangles and the `apply()` key loop.
- Self-pairs are dropped.
- Join the sample sheet as today (patients padded with `str_pad` to 8 characters, donor status).
- Drop pairs where either sample is missing from the sheet.
- The histograms and pool mean and SD are computed from this table, as today.

**Pair-list mode:**

- Flagged pairs come from `pairs.tsv.gz`, with the same join and flagging rules.
- The histograms and pool mean and SD come from the `same_patient` and `different_patient` bins in `summary.tsv`. Self-pairs are ignored.
- Known difference: a sample without a patient counts as its own patient in the summary, so its pairs appear in the different-patient histogram. It is missing from the sample sheet, so it never appears in the tables.
- Known difference: the summary and pair list group samples by the patient text in `samples.tsv`, while mislabels groups by the zero-padded sheet patient. So `123` and `0123`, which mislabels counts as one patient, are two patients in the pair list, and a low-correlation pair between them is missed in pair mode.
- Known difference: mislabels now reads sample and patient as text, so patients are compared as text. Surrounding spaces, or more than 8 digits with leading zeros (`00012345678` vs `12345678`), no longer match the way they did when `read.csv` parsed them as numbers.

**Both modes:**

- Cutoffs, `Loci_Status`, `Donor_Status` and the `.txt` columns are unchanged.
- The overall and per-patient scatter pages are drawn only when the group is at or below `--max_scatter_samples` and every pair the page shows is available. In pair-list mode, the match scatter is therefore never drawn; the mismatch scatter follows the scatter limit.
- Threshold lines and labels are drawn once, from constants, instead of once per row.
- Each PDF always contains at least the histogram page.

## Subworkflow: `fingerprint_gbcms_batch`

- **Correlation inputs:** `combined_fp_tsv`, `vaf_bin` and `samples_tsv`, joined on `meta`.
- **Mislabels input:** built from the `FINGERPRINT_CORRELATION_ALL` outputs with `join(..., remainder: true)`. Missing optional outputs become `[]`.
- **Pool and patient grouping:** the requested IDs are collected into a set. Samples whose `meta.pool` (or `meta.patient`) is in the set are kept, then grouped with `groupTuple`. This replaces `combine(...).filter` and produces identical groups.
- **New emits:** `summary_tsv`, `pairs_tsv`, `overview_png` and `binary_matrix` for the all-samples group.
- **`meta.yml`** is updated.

## TRACE (`~/git/trace_speedup`)

- **Module copies:** update the three modules and the subworkflow from this branch with `nf-core modules update` / `nf-core subworkflows update`, which also refreshes `modules.json`.
- **New parameters** in `nextflow.config` and `nextflow_schema.json`:

  | Parameter             | Default |
  | --------------------- | ------- |
  | `max_heatmap_samples` | 500     |
  | `max_matrix_samples`  | 10000   |
  | `max_scatter_samples` | 500     |
  | `binary_matrix`       | false   |

- **`conf/modules.config`:**
  - `ext.args` for `FINGERPRINT_COMBINE_ALL|POOLS|PATIENTS` passes `--threads`.
  - The existing `FINGERPRINT_CORRELATION_ALL|POOLS|PATIENTS` block keeps `--self_contained` and adds the new options.
  - `FINGERPRINT_MISLABELS` gets `--max_scatter_samples`.
- **Resources:** CPUs and a memory closure for `FINGERPRINT_COMBINE_ALL` and `FINGERPRINT_CORRELATION_ALL`, scaled by the number of input samples. The values come from the scale test.
- **IRIS time cap:** `max_time = 2.h` limits every task. If the scale test shows a 50,000-sample task needs longer, the pipeline docs say to raise `--max_time` for that run.
- **Pipeline test:** update the pipeline nf-test snapshot.

## Testing

1. **BLAS check:** on IRIS, time a 2,000 × 18,517 `crossprod` inside the correlation container and record which BLAS library R uses. If it is the reference BLAS, choose a container with OpenBLAS before continuing. Measured 2026-12-03, IRIS job 16512147: R reports `BLAS: /opt/conda/lib/libopenblasp-r0.3.30.so`. `libblas` links to OpenBLAS 0.3.30 (conda `libopenblas-0.3.30-pthreads`, `libblas-3.11.0-5_openblas`). The crossprod took 0.84 s on 1 thread and 0.18 s on 8. Passed.
2. **`combine` characterization:**
   - the existing `combine` snapshot of `DPfilter_ALL_FP.txt` must not change;
   - on a synthetic 300-sample set with mixed builds, NAs and failed loci, old and new script outputs must match byte for byte;
   - `vaf_bin` must equal the VAF columns of the text table.
3. **Correlation accuracy:** against `cor(use = "pairwise.complete.obs")` on synthetic data, the maximum absolute difference is < 1e-12, including zero-variance samples, pairs with fewer than 2 shared loci and samples that are entirely NA. The observations must be identical.
4. **Same flags in both modes:** on one dataset, `mislabels` output from matrix mode and from pair-list mode (forced by `--max_matrix_samples 2`) must match exactly. The `.txt` files must be identical, and the histogram counts and pool mean and SD must be equal.
5. **`mislabels` characterization:** on synthetic matrices, including a sample missing from the sheet and names that sort differently in C order than in locale order, 0.2.0's `.txt` files must match 0.1.0's byte for byte.
6. **nf-test:**
   - keep each component's existing tests;
   - add a large-cohort test per module, with the limits set low in the test `nextflow.config`, so the PNG, pair list, summary and binary branches all run;
   - update the snapshots and review every diff against this spec;
   - keep tags accurate, since the `fingerprint/*` tests chain from `gbcms`.
7. **Scale run:** synthetic sets of 10,000 and 50,000 samples at 18,517 loci, run on IRIS through `hpcgate submit`. Record wall time and peak memory for each step, and use them to set TRACE's resource values. Real data is not used in testing.

   **Status, 2026-12-03: not run.** `hpcgate submit` refused the bundled job script (built by `tests/fingerprint_scaling/iris/bundle_scale_test.sh`) as "rule-check answer text", which looks like a false positive on the embedded R code. The refusal has been reported to the tacet maintainer.

   Until the run happens, TRACE's resource values come from code-review measurements and estimates at 50,000 samples:

   | Step                                       | Peak memory  | Basis     |
   | ------------------------------------------ | ------------ | --------- |
   | `combine`                                  | about 23 GB  | estimated |
   | `correlation`                              | about 10 GB  | estimated |
   | `mislabels`, matrix mode at 10,000 samples | 8.5 GB       | measured  |
   | `mislabels`, pair mode                     | about 6.4 GB | estimated |

   Replace these with measured values once the scale test can run.

## Error handling

- Each script validates its inputs up front and exits non-zero with a clear message.
- Tables are written before plots.
- No partial output is cleaned up after a failure.

## Out of scope

- `fingerprintdb` reading `pairs.tsv.gz`. Above `max_matrix_samples`, TRACE produces no `all_correlations.tab`, so this is needed before such runs are ingested.
- Splitting `combine` or `correlation` across Nextflow tasks.
- Changes to the mislabel cutoffs.
- The out-of-date paths in `.github/skip_nf_test.json` and the Nextflow 24.10 `topic: versions` question.
