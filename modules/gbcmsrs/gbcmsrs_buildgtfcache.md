# Module: gbcmsrs_buildgtfcache

Pre-build the gbcms GTF index cache once for a cohort so that per-sample `gbcms rna` runs skip re-parsing the GTF

**Keywords:**

| Keywords |
|----------|
| cache |
| gtf |
| rna |
| index |

## Tools

| Tool | Description | License | Homepage |
|------|-------------|---------|----------|
| gbcms | A high-performance, orientation-aware genotype counting system for genomic variants (Rust rewrite of GetBaseCountsMultiSample) | AGPL-3.0 | https://github.com/msk-access/gbcms |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| variants | file | Variant file (VCF/MAF) for the cohort. Only its chromosome set is used, and it must be the same variant file the per-sample `gbcms rna` runs use so the cache key lines up. | *.{vcf,maf} |
| gtf | file | GTF annotation file (Ensembl/GENCODE) | *.gtf |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| cache_dir | gbcms_gtf_cache | directory | Directory containing the serialized GTF index cache. Point every per-sample `gbcms rna --gtf-cache-dir` at this same directory. | gbcms_gtf_cache |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@shahr

## Maintainers

@shahr

