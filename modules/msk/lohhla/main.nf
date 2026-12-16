process LOHHLA {
    tag "$meta.id"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'docker://ghcr.io/mskcc-omics-workflows/lohhla:0.0.1':
        'ghcr.io/mskcc-omics-workflows/lohhla:0.0.1' }"

    input:
    tuple val(meta), path(tumor_bam), path(tumor_bai), path(normal_bam), path(normal_bai), path(hla_calls), val(purity), val(ploidy)
    tuple path(hla_fasta), path(hla_dat)

    output:
    tuple val(meta), path("*.DNA.HLAlossPrediction_CI.txt"), emit: hla_loss
    tuple val(meta), path("*.DNA.IntegerCPN_CI.txt")       , emit: integer_cpn, optional: true
    tuple val(meta), path("Figures/*.pdf")                 , emit: pdf        , optional: true
    tuple val(meta), path("Figures/*.RData")               , emit: rdata      , optional: true
    path "versions.yml"                                    , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args    = task.ext.args ?: ''
    def prefix  = task.ext.prefix ?: "${meta.id}"
    // Reject missing values and sentinels (NA, NaN, '', []) as well as out-of-range numbers
    def purity_s  = purity?.toString()
    def ploidy_s  = ploidy?.toString()
    def purity_n  = purity_s?.isBigDecimal() ? purity_s.toBigDecimal() : null
    def ploidy_n  = ploidy_s?.isBigDecimal() ? ploidy_s.toBigDecimal() : null
    if (purity_n == null || ploidy_n == null || purity_n <= 0 || purity_n > 1 || ploidy_n <= 0) {
        error("LOHHLA requires tumor purity and ploidy for '${meta.id}' (0 < purity <= 1, ploidy > 0); got purity='${purity}', ploidy='${ploidy}'.")
    }
    // LOHHLA names each region after its BAM (basename minus '.bam') and matches the
    // copy-number row name against the tumor region, so stage both BAMs under fixed names.
    def tumor_id  = "${prefix}_tumor"
    def normal_id = "${prefix}_normal"
    def VERSION   = '1.1.7' // LOHHLA has no --version flag; keep in sync with the container
    """
    ln -sf \$(readlink -f ${tumor_bam})  ${tumor_id}.bam
    ln -sf \$(readlink -f ${tumor_bai})  ${tumor_id}.bam.bai
    ln -sf \$(readlink -f ${normal_bam}) ${normal_id}.bam
    ln -sf \$(readlink -f ${normal_bai}) ${normal_id}.bam.bai

    # HLA-HD style calls (A/B/C rows, alleles in columns 2-3; '-' for no second allele,
    # 'Not typed' for an untyped gene) -> one LOHHLA allele per line,
    # e.g. HLA-A*02:01:01 -> hla_a_02_01_01. Only real HLA-A/B/C allele names are kept.
    awk -F '\\t' '\$1 == "A" || \$1 == "B" || \$1 == "C" { print \$2; print \$3 }' ${hla_calls} \\
        | { grep -E '^HLA-[ABC][*]' || true; } \\
        | sed -e 's/HLA-/hla_/' -e 's/[*:]/_/g' \\
        | tr '[:upper:]' '[:lower:]' \\
        > ${prefix}.hla_alleles.txt
    if [ ! -s ${prefix}.hla_alleles.txt ]; then
        echo "ERROR: no typed HLA-A/B/C alleles in ${hla_calls}" >&2
        exit 1
    fi
    echo "LOHHLA input: \$(wc -l < ${prefix}.hla_alleles.txt) HLA class I alleles from ${hla_calls}" >&2

    printf "tumorPurity\\ttumorPloidy\\n${tumor_id}\\t${purity}\\t${ploidy}\\n" > ${prefix}.copynumber.txt

    Rscript /lohhla/LOHHLAscript.R \\
        --patientId ${prefix} \\
        --tumorBAMfile ${tumor_id}.bam \\
        --normalBAMfile ${normal_id}.bam \\
        --hlaPath ${prefix}.hla_alleles.txt \\
        --HLAfastaLoc ${hla_fasta} \\
        --HLAexonLoc ${hla_dat} \\
        --CopyNumLoc ${prefix}.copynumber.txt \\
        --gatkDir /picard-tools \\
        --novoDir /opt/conda/bin \\
        ${args} \\
        --cleanUp FALSE

    # LOHHLA 1.1.7 writes the first gene's row twice; keep one row per gene
    for f in *.DNA.HLAlossPrediction_CI.txt; do
        [ -s "\$f" ] && awk '!seen[\$0]++' "\$f" > "\$f.tmp" && mv "\$f.tmp" "\$f"
    done

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        lohhla: ${VERSION}
        samtools: \$(samtools --version 2>&1 | sed -n 's/^samtools //p' | head -1)
        novoalign: \$(novoalign --version 2>&1 | grep -oE 'V[0-9.]+' | head -1 | sed 's/^V//')
    END_VERSIONS
    """

    stub:
    def args    = task.ext.args ?: ''
    def prefix  = task.ext.prefix ?: "${meta.id}"
    def VERSION = '1.1.7'
    // LOHHLA puts --minCoverageFilter (default 30) in its output names
    def mincov_match = args =~ /--minCoverageFilter\s+(\d+)/
    def mincov  = mincov_match ? mincov_match[0][1] : '30'
    """
    mkdir -p Figures
    touch ${prefix}.${mincov}.DNA.HLAlossPrediction_CI.txt
    touch ${prefix}.${mincov}.DNA.IntegerCPN_CI.txt
    touch Figures/${prefix}_tumor.minCoverage_${mincov}.HLA.pdf
    touch Figures/${prefix}_tumor.hla_a.tmp.data.plots.RData

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        lohhla: ${VERSION}
        samtools: \$(samtools --version 2>&1 | sed -n 's/^samtools //p' | head -1)
        novoalign: \$(novoalign --version 2>&1 | grep -oE 'V[0-9.]+' | head -1 | sed 's/^V//')
    END_VERSIONS
    """
}
