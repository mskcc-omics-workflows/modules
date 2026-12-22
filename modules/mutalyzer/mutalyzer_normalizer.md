# Module: mutalyzer_normalizer

Normalize and predict a protein sequence from a HGVS notation variant

**Keywords:**

| Keywords |
|----------|
| annotation |
| fasta |
| gff3 |
| Ensembl |
| RefSeq |
| Mutalyzer |

## Tools

| Tool | Description | License | Homepage |
|------|-------------|---------|----------|
| mutalyzer | A tool primarily designed to check descriptions of sequence variants according to the Human Genome Sequence Variation Society (HGVS) guidelines. | MIT | None |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| mutalyzer_cache | file | Mutatalyzer cache to use with the normalizer | *.tar.gz |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| normalized_model | *.json | file | Mutatalyzer normalized result | *.json |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@nikhil

## Maintainers

@nikhil, @johnoooh

