process LOHHLA {
    tag "$meta.id"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'docker://mskcc.jfrog.io/omicswf-docker-prod-local/mskcc-omics-workflows/lohhla:0.0.1':
        'mskcc.jfrog.io/omicswf-docker-prod-local/mskcc-omics-workflows/lohhla:0.0.1' }"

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
    prefix      = task.ext.prefix ?: "${meta.id}"
    if (purity == null || purity == [] || ploidy == null || ploidy == []) {
        error("LOHHLA requires tumor purity and ploidy for '${meta.id}'.")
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

    # HLA-HD style calls (A/B/C rows, alleles in columns 2-3, '-' for no second allele)
    # -> one LOHHLA allele per line, e.g. HLA-A*02:01:01 -> hla_a_02_01_01
    grep '^[ABC]' ${hla_calls} \\
        | cut -f 2-3 \\
        | tr '\\t' '\\n' \\
        | grep -v '^-\$' \\
        | sed -e 's/HLA-/hla_/' -e 's/[*:]/_/g' \\
        | tr '[:upper:]' '[:lower:]' \\
        > ${prefix}.hla_alleles.txt

    printf "tumorPurity\\ttumorPloidy\\n${tumor_id}\\t${purity}\\t${ploidy}\\n" > ${prefix}.copynumber.txt

    Rscript /lohhla/LOHHLAscript.R \\
        --patientId ${prefix} \\
        --tumorBAMfile ${tumor_id}.bam \\
        --normalBAMfile ${normal_id}.bam \\
        --hlaPath ${prefix}.hla_alleles.txt \\
        --HLAfastaLoc ${hla_fasta} \\
        --HLAexonLoc ${hla_dat} \\
        --CopyNumLoc ${prefix}.copynumber.txt \\
        --minCoverageFilter 10 \\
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
    prefix      = task.ext.prefix ?: "${meta.id}"
    def VERSION = '1.1.7'
    """
    mkdir -p Figures
    touch ${prefix}.10.DNA.HLAlossPrediction_CI.txt
    touch ${prefix}.10.DNA.IntegerCPN_CI.txt
    touch Figures/${prefix}_tumor.minCoverage_10.HLA.pdf
    touch Figures/${prefix}_tumor.hla_a.tmp.data.plots.RData

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        lohhla: ${VERSION}
        samtools: \$(samtools --version 2>&1 | sed -n 's/^samtools //p' | head -1)
        novoalign: \$(novoalign --version 2>&1 | grep -oE 'V[0-9.]+' | head -1 | sed 's/^V//')
    END_VERSIONS
    """
}
