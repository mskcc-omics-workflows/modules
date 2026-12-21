# Module: hlahd

HLA typing from paired-end FASTQ reads using HLA-HD.

Options:
  - `ext.args2` sets HLA-HD `-m`, the minimum read LENGTH (default 100).
    Reads shorter than this are discarded; a value above the input read
    length drops every read. It is not a read count or quality threshold.
  - `ext.args` is appended to the hlahd.sh command line.

Input FASTQ read names must NOT carry `/1` `/2` suffixes (e.g. from
`samtools fastq -N`): HLA-HD pairs mates by read name, and suffixed names
break pairing and produce false allele calls.


**Keywords:**

| Keywords |
|----------|
| HLA |
| immunology |
| typing |
| genomics |

## Tools

| Tool | Description | License | Homepage |
|------|-------------|---------|----------|
| hlahd | HLA-HD (HLA typing from High-quality Dictionary) performs HLA typing from paired-end FASTQ reads using bowtie2 alignment against HLA allele dictionaries. | ACADEMIC SOFTWARE LICENSE | https://w3.genome.med.kyoto-u.ac.jp/HLA-HD/ |

## Inputs

| Input | Type | Description | Pattern |
|-------|------|-------------|---------|
| meta | map | Groovy Map containing sample information e.g. `[ id:'sample1', single_end:false ]`  |  |

## Outputs

| Output | Suboutput | Type | Description | Pattern |
|--------|-----------|------|-------------|---------|
| result | meta | map | Groovy Map containing sample information e.g. `[ id:'sample1', single_end:false ]`  |  |
| result | ${prefix}/result/${prefix}_final.result.txt | file | Final HLA typing result file containing best-call alleles for all loci | **/result/*_final.result.txt |
| result_per_locus | meta | map | Groovy Map containing sample information e.g. `[ id:'sample1', single_end:false ]`  |  |
| result_per_locus | ${prefix}/result/${prefix}_*.est.txt | file | Per-locus HLA estimation files (one file per HLA gene) | **/result/*_*.est.txt |
| versions | versions.yml | file | File containing software versions | versions.yml |

## Authors

@johnoooh

## Maintainers

@johnoooh

