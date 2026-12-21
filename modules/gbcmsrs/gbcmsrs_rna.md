# Module: gbcmsrs_rna

Count alleles in RNA-seq BAMs at known variant sites with transcriptome-aware
filtering using gbcms.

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
| rna |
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
| gtf | file | Optional GTF annotation file (Ensembl/GENCODE) enabling exon boundary and splice junction awareness. Pass an empty list (`[]`) to omit. | *.gtf |
| rna_editing_db | file | Optional REDIportal TABLE1 file of known A-to-I RNA editing sites. Pass an empty list (`[]`) to omit. | *.{txt,txt.gz} |
| gtf_cache | directory | Optional prebuilt GTF index cache directory, as produced by GBCMSRS_BUILDGTFCACHE.out.cache_dir, avoiding a re-parse of the GTF for this sample. Pass an empty list (`[]`) to omit. Wiring the two modules together is a subworkflow-level concern. | gbcms_gtf_cache |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| variant_file | meta | map | Groovy Map containing sample information e.g. `[ id:'test' ]`  |  |
| variant_file | gbcms_out/*.{vcf,maf} | file | Variant file annotated with transcript-aware allele counts and RNA editing flags | gbcms_out/*.{vcf,maf} |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@shahr

## Maintainers

@buehlere, @shahr

