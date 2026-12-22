# Module: oncokb_mafannotate

Takes a Maf and annotates it using OncoKB.

**Keywords:**

| Keywords |
|----------|
| oncokb |
| maf |
| annotation |

## Tools

| Tool | Description | License | Homepage |
|------|-------------|---------|----------|
| oncokb | OncoKB is a precision oncology knowledge base that annotates the biological consequences and clinical implications (therapeutic, diagnostic, and prognostic) of genetic variants in cancer. In order to use this you must provide a config file containing your own oncoKB api key in the args. | GNU | None |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| meta | map | Groovy Map containing sample information. e.g. `[ id:'sample1']`  |  |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| oncokb_maf | meta | map | Groovy Map containing sample information e.g. `[ id:'sample1']`  |  |
| oncokb_maf | *.oncokb.maf | file | A maf file annotated by oncokb | *.{maf} |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@johnoooh

## Maintainers

@johnoooh

