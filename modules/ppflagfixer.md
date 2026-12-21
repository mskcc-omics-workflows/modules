# Module: ppflagfixer

pplag-fixer for a single bam file

**Keywords:**

| Keywords |
|----------|
| ppflag |
| fixer |
| bams |

## Tools

| Tool | Description | License | Homepage |
|------|-------------|---------|----------|
| htstools | Contains tools to process bam files for downstream copy number analysis. | None | https://github.com/mskcc/htstools |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| meta | map | Groovy Map containing sample information e.g. `[ id:'sample_name' ]`  |  |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| ppflag_bam | meta | map | Groovy Map containing sample information e.g. `[ id:'sample_name' ]`  |  |
| ppflag_bam | ppflag.*.bam | file | Sorted BAM/CRAM/SAM file | *.{bam,cram,sam} |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@huyu335

## Maintainers

@huyu335

