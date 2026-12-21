# Module: gbcmsrs_normalize

Normalize variants (left-align and validate REF against the reference genome) without counting, using gbcms

**Keywords:**

| Keywords |
|----------|
| normalize |
| variants |
| vcf |
| maf |

## Tools

| Tool | Description | License | Homepage |
|------|-------------|---------|----------|
| gbcms | A high-performance, orientation-aware genotype counting system for genomic variants (Rust rewrite of GetBaseCountsMultiSample) | AGPL-3.0 | https://github.com/msk-access/gbcms |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| meta | map | Groovy Map containing sample information e.g. `[ id:'test' ]`  |  |
| fasta | file | Reference genome FASTA file | *.{fasta,fa} |
| fasta_fai | file | Index of the reference genome FASTA file | *.fai |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| normalized | meta | map | Groovy Map containing sample information e.g. `[ id:'test' ]`  |  |
| normalized | *.normalized.tsv | file | TSV file with original and left-aligned/normalized variant coordinates | *.normalized.tsv |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@shahr

## Maintainers

@buehlere, @shahr

