# Module: salmon_quant

gene/transcript quantification with Salmon

**Keywords:**

| Keywords |
|----------|
| index |
| fasta |
| genome |
| reference |

## Tools

| Tool | Description | License | Homepage |
|------|-------------|---------|----------|
| salmon | Salmon is a tool for wicked-fast transcript quantification from RNA-seq data  | GPL-3.0-or-later | https://salmon.readthedocs.io/en/latest/salmon.html |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| meta | map | Groovy Map containing sample information e.g. [ id:'test', single_end:false ]  |  |
| index | file | The index file |  |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| results | meta | directory | Folder containing the quantification results for a specific sample | ${prefix}.salmon.quant |
| results | ${meta.id}.salmon.quant | directory | Folder containing the quantification results for a specific sample | ${prefix}.salmon.quant |
| quant | meta | file | File containing the sample quantification results | ${meta.id}.quant.sf |
| quant | ${meta.id}.quant.sf | file | File containing the sample quantification results | ${meta.id}.quant.sf |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@nikhil

## Maintainers

@nikhil

