# Module: facets

Algorithm to implement Fraction and Allele specific Copy number Estimate from Tumor/normal Sequencing.

**Keywords:**

| Keywords |
|----------|
| facets |
| pileup |
| Allele specific |
| Copy number |

## Tools

| Tool | Description | License | Homepage |
|------|-------------|---------|----------|
| facets-suite | An R package with functions to run | MIT | https://github.com/mskcc/facets-suite |
| facets | Algorithm to implement Fraction and Allele specific Copy number Estimate from Tumor/normal Sequencing. | None | https://github.com/mskcc/facets |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| purity_adjusted_seg | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| purity_adjusted_seg | *purity_diplogR.adjusted.seg | file | The purity adjusted seg file | *purity_diplogR.adjusted.seg |
| purity_unadjusted_seg | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| purity_unadjusted_seg | *purity_diplogR.unadjusted.seg | file | The purity unadjusted seg file | *purity_diplogR.unadjusted.seg |
| purity_r_data | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| purity_r_data | *_purity.?d* | file | The purity R data file | *_purity.?d* |
| purity_png | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| purity_png | *_purity*png | file | The purity png file. In legacy output the file would match *.CNCF.png | *_purity*png |
| purity_out | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| purity_out | *_purity.out | file | The purity out file. Only in legacy output mode. | *_purity.out |
| purity_cncf_txt | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| purity_cncf_txt | *_purity.cncf.txt | file | The purity cncf file. Only in legacy output mode. | *_purity.cncf.txt |
| hisens_adjusted_seg | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| hisens_adjusted_seg | *hisens_diplogR.adjusted.seg | file | The hisens adjusted seg file | *hisens_diplogR.adjusted.seg |
| hisens_unadjusted_seg | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| hisens_unadjusted_seg | *hisens_diplogR.unadjusted.seg | file | The hisens unadjusted seg file | *hisens_diplogR.unadjusted.seg |
| hisens_r_data | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| hisens_r_data | *_hisens.?d* | file | The hisens R data file | *_hisens.?d* |
| hisens_png | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| hisens_png | *_hisens*png | file | The hisens png file. In legacy output the file would match *.CNCF.png | *_hisens*png |
| hisens_out | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| hisens_out | *_hisens.out | file | The hisense out file. Only in legacy output mode. | *_hisens.out |
| hisens_cncf_txt | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| hisens_cncf_txt | *_hisens.cncf.txt | file | The hisens cncf file. Only in legacy output mode. | *_hisens.cncf.txt |
| qc_txt | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| qc_txt | *.qc.txt | file | The qc file | *.qc.txt |
| gene_level_txt | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| gene_level_txt | *.gene_level.txt | file | The gene level file | *.gene_level.txt |
| arm_level_txt | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| arm_level_txt | *.arm_level.txt | file | The arm level file | *.arm_level.txt |
| output_txt | meta | map | Groovy Map containing sample information e.g. `[ id:'pair_id' ]`  |  |
| output_txt | ${meta.id}.txt | file | The facets output log file. Format [id].txt | *.txt |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@nikhil

## Maintainers

@nikhil

