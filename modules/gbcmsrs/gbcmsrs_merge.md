# Module: gbcmsrs_merge

Merge per-BAM-type genotyped MAFs (e.g. duplex/simplex) produced by gbcms into a single type-prefixed output

**Keywords:**

| Keywords |
|----------|
| merge |
| genotyping |
| maf |
| duplex |

## Tools

| Tool | Description | License | Homepage |
|------|-------------|---------|----------|
| gbcms | A high-performance, orientation-aware genotype counting system for genomic variants (Rust rewrite of GetBaseCountsMultiSample) | AGPL-3.0 | https://github.com/msk-access/gbcms |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| meta | map | Groovy Map containing sample information e.g. `[ id:'test' ]`  |  |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| merged | meta | map | Groovy Map containing sample information e.g. `[ id:'test' ]`  |  |
| merged | *.merged.maf | file | Outer-joined MAF with type-prefixed count columns from all input MAFs | *.merged.maf |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@shahr

## Maintainers

@buehlere, @shahr

