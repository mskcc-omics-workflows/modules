# Module: gbcmsrs_dna

Count alleles in cfDNA/somatic DNA BAMs at known variant sites using gbcms.

Note: gbcms's read filters (--filter-duplicates/-secondary/-supplementary/-qc-failed)
default to ON. A pipeline that maps its own boolean params into ext.args must emit the
explicit --no-filter-x form when off, or the filter silently stays on since omitting
the flag just falls back to the CLI default. On Nextflow >=26.04 (strict parser), CLI
param overrides arrive as Strings, so `params.x ? 'a' : 'b'` sees "false" as truthy.
Example ext.args mapping:

ext.args = { [
    params.filter_qc_failed.toString() == 'true' ? '--filter-qc-failed' : '--no-filter-qc-failed',
].join(' ') }


**Keywords:**

| Keywords |
|----------|
| basecount |
| genotyping |
| dna |
| variants |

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
| variant_file | meta | map | Groovy Map containing sample information e.g. `[ id:'test' ]`  |  |
| variant_file | gbcms_out/*.{vcf,maf} | file | Variant file annotated with allele counts, strand information, and statistical annotations | gbcms_out/*.{vcf,maf} |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@shahr

## Maintainers

@buehlere, @shahr

