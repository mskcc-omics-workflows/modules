# Subworkflow: hlahd_from_bam

Extract the HLA region from a coordinate-sorted BAM file, optionally revert
base quality score recalibration with GATK4 RevertSam, convert to paired
FASTQ files with samtools fastq, and run HLA-HD for high-resolution HLA
typing.

Configuration notes:
  - SAMTOOLS_VIEW `ext.args` must restrict to the HLA region (e.g.
    `-b chr6:28000000-34000000`, or `-b 6:28000000-34000000` for b37
    contig names); without it HLA-HD runs on the whole BAM.
  - Do not pass `-N` in SAMTOOLS_FASTQ `ext.args`: `/1` `/2` read-name
    suffixes break HLA-HD mate pairing and produce false allele calls.
  - HLAHD `ext.args2` sets HLA-HD `-m`, the minimum read LENGTH (default
    100), not a read count; see the hlahd module.


**Keywords:**

| Keywords |
|----------|
| HLA |
| typing |
| BAM |
| immunology |
| samtools |
| gatk4 |

## Components

| Components |
| ---------- |
| samtools/view |
| gatk4/revertsam |
| samtools/collate |
| samtools/fastq |
| hlahd |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| meta | map | Groovy Map containing sample information. e.g. [ id:'sample_01', single_end:false ]  |  |
| bam | file | Input BAM file. Must be coordinate-sorted and indexed.  | *.bam |
| bai | file | BAM index file. | *.bai |
| skip_revert_sam | boolean | When true, skip the GATK4 RevertSam step. Set to true if the BAM was not processed with base quality score recalibration (BQSR), or if original base qualities have already been restored.  |  |

## Outputs

| Output | Type | Description | Pattern |
|--------|------|-------------|---------|
| result | map | Groovy Map containing sample information. Tab-separated HLA allele calls for all typed loci produced by HLA-HD. One file per sample.  | **/result/*_final.result.txt |
| result_per_locus | map | Groovy Map containing sample information. Per-locus HLA estimation files produced by HLA-HD.  | **/result/*_*.est.txt |
| versions | file | File containing software versions for all tools used. | versions.yml |

## Authors

@johnoooh

