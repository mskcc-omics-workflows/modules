process FINGERPRINT_COMBINE {
    tag "$meta.id"
    label 'process_single'

    conda "${moduleDir}/environment.yml"
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'docker://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-plyr_r-tidyverse:8c0daffb3624cb66':
        'community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-plyr_r-tidyverse:8c0daffb3624cb66' }"
        //'	oras://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-plyr_r-tidyverse:d96a65055f79744c':


    input:
    tuple val(meta), path(fp_tsv), val(sample), val(genome_build), val(patient)
    path(liftover_loci_mapping)

    output:
    tuple val(meta), path("*DPfilter_ALL_FP.txt")                      , emit: combined_fp_tsv
    tuple val(meta), path("*_vaf.bin")                                 , emit: vaf_bin
    tuple val(meta), path("*_samples.tsv")                             , emit: samples_tsv
    tuple val("${task.process}"), val('complete_FP_table.R'), val('0.2.0'), emit: versions_combine, topic: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id ?: 'batch'}"
    """
    declare -a fp_tsv_list
    declare -a sample_list
    declare -a genome_build_list
    declare -a patient_list
    fp_tsv_list=(${fp_tsv.join(' ')})
    sample_list=(${sample.join(' ')})
    genome_build_list=(${genome_build.join(' ')})
    patient_list=(${patient.join(' ')})
    echo -e "sample_id\tgenome_build\tfp_tsv\tpatient" > input.tsv
    for i in \$(seq 0 1 \$((\${#fp_tsv_list[@]}-1)) ) ; do
        fp_tsv=\${fp_tsv_list[i]}
        sample=\${sample_list[i]}
        genome=\${genome_build_list[i]}
        patient=\${patient_list[i]}
        echo -e "\$sample\t\$genome\t\$fp_tsv\t\$patient"
    done >> input.tsv

    complete_FP_table.R \\
        -i input.tsv \\
        -l $liftover_loci_mapping \\
        -p ${prefix} \\
        -t ${task.cpus} \\
        $args
    """

    stub:
    def args = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id ?: 'batch'}"

    """
    echo $args

    touch XDPfilter_ALL_FP.txt
    touch ${prefix}_vaf.bin
    touch ${prefix}_samples.tsv
    """
}
