# Module: genotypevariants_all

write your description here

**Keywords:**

| Keywords |
|----------|
| genotype |
| bams |
| maf |

## Tools

| Tool | Description | License | Homepage |
|------|-------------|---------|----------|
| genotypevariants | module supports genotyping and merging small variants (SNV and INDELS). | MIT | None |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| meta | map | Groovy Map containing sample information e.g. `[ id:'sample1', patient:'patient_1' ]`  |  |
| fasta | file | The reference fasta file | *.fasta |
| fai | file | Index of reference fasta file | *.fasta.fai |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| maf | meta | map | Groovy Map containing sample information e.g. `[ id:'sample1', patient:'patient_1' ]`  |  |
| maf | *.maf | file | Genotyped maf for each bam provided and a merged genotyped maf. The mafs will be labelled with patient identifier or sample identifier as the prefix, and end with the type of bam (duplex, simplex, or standard). The sample identifier is prioritized. | *.{mafs} |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@buehlere

## Maintainers

@buehlere

