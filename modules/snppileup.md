# Module: snppileup

Calculate snp pileups from a bam pair

**Keywords:**

| Keywords |
|----------|
| snp |
| pileup |
| bams |
| dbsnp |

## Tools

| Tool | Description | License | Homepage |
|------|-------------|---------|----------|
| htstools | Contains tools to process bam files for downstream copy number analysis. | None | https://github.com/mskcc/htstools |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| meta1 | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| pileup | meta | file | The pileup file | *.snp_pileup.gz |
| pileup | *.snp_pileup.gz | file | The pileup file | *.snp_pileup.gz |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@nikhil

## Maintainers

@nikhil

