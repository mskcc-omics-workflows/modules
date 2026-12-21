# Module: pvmaf_concat

a flexible command for concatenating maf files

**Keywords:**

| Keywords |
|----------|
| sort |
| example |
| genomics |

## Tools

| Tool | Description | License | Homepage |
|------|-------------|---------|----------|
| pvmaf | provides a variety of commands for manipulating mafs. | MIT | https://github.com/msk-access/postprocessing_variant_calls |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| meta | map | Groovy Map containing sample information e.g. `[ id:'sample1', patient:'patient1' ]`  |  |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| maf | meta | map | Groovy Map containing sample information e.g. `[ id:'sample1', patient:'patient1' ]`  |  |
| maf | *.maf | file | concatenated maf file | *.{maf} |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@buehlere

## Maintainers

@buehlere

