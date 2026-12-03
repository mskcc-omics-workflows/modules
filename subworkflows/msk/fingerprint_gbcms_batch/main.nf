include { FINGERPRINT_COMBINE           as FINGERPRINT_COMBINE_ALL            } from '../../../modules/msk/fingerprint/combine/main'
include { FINGERPRINT_COMBINE           as FINGERPRINT_COMBINE_POOLS          } from '../../../modules/msk/fingerprint/combine/main'
include { FINGERPRINT_COMBINE           as FINGERPRINT_COMBINE_PATIENTS       } from '../../../modules/msk/fingerprint/combine/main'
include { FINGERPRINT_CORRELATION       as FINGERPRINT_CORRELATION_ALL           } from '../../../modules/msk/fingerprint/correlation/main'
include { FINGERPRINT_CORRELATION       as FINGERPRINT_CORRELATION_POOLS         } from '../../../modules/msk/fingerprint/correlation/main'
include { FINGERPRINT_CORRELATION       as FINGERPRINT_CORRELATION_PATIENTS      } from '../../../modules/msk/fingerprint/correlation/main'
include { FINGERPRINT_MISLABELS         } from '../../../modules/msk/fingerprint/mislabels/main'

workflow FINGERPRINT_GBCMS_BATCH {

    take:
    ch_fp                    // channel: [ val(meta), tsv ]
    ch_liftover_loci_mapping // channel: [ liftover_loci_mapping ]
    default_genome
    ch_pool                  // channel: [ poolid ]
    ch_patients              // channel: [ patientid ]

    main:

    ch_sample_sheet = ch_fp
        .filter { meta, tsv -> meta.patient != null }
        .map { meta, tsv ->
            def is_donor = meta.is_donor != null ? meta.is_donor : false
            "${meta.sample},${meta.patient},${is_donor}\n"
        }
        .collectFile(
            name: 'sample_sheet.csv',
            seed: 'sample,patient,is_donor\n',
            newLine: false,
            sort: true
        )

    // All samples combined into a single group
    FINGERPRINT_COMBINE_ALL(
        ch_fp
            .map { meta, tsv ->
                [[id:"all"], tsv, meta.id, meta.genome ?: default_genome, meta.patient ?: meta.sample]
            }.groupTuple(by:[0]),
        ch_liftover_loci_mapping.first()
    )

    // Samples grouped by pool. The requested pools are collected into one set,
    // so each sample is checked once instead of being paired with every pool.
    ch_pool_ids = ch_pool.unique().collect().map { ids -> [ids as Set] }
    FINGERPRINT_COMBINE_POOLS(
        ch_fp
            .combine(ch_pool_ids)
            .filter { meta, tsv, pool_ids ->
                pool_ids.contains(meta.pool)
            }
            .map { meta, tsv, pool_ids ->
                [[id:meta.pool], tsv, meta.id, meta.genome ?: default_genome, meta.patient ?: meta.sample]
            }.groupTuple(by:[0]),
        ch_liftover_loci_mapping.first()
    )

    // Samples grouped by patient, the same way
    ch_patient_ids = ch_patients.unique().map { patient -> patient.toString() }.collect().map { ids -> [ids as Set] }
    FINGERPRINT_COMBINE_PATIENTS(
        ch_fp
            .combine(ch_patient_ids)
            .filter { meta, tsv, patient_ids ->
                meta.patient != null && patient_ids.contains(meta.patient.toString())
            }.map { meta, tsv, patient_ids ->
                [[id:meta.patient.toString()], tsv, meta.id, meta.genome ?: default_genome, meta.patient ?: meta.sample]
            }.groupTuple(by:[0]),
        ch_liftover_loci_mapping.first()
    )

    FINGERPRINT_CORRELATION_ALL(
        FINGERPRINT_COMBINE_ALL.out.combined_fp_tsv
            .join(FINGERPRINT_COMBINE_ALL.out.vaf_bin)
            .join(FINGERPRINT_COMBINE_ALL.out.samples_tsv),
        []
    )

    FINGERPRINT_CORRELATION_POOLS(
        FINGERPRINT_COMBINE_POOLS.out.combined_fp_tsv
            .join(FINGERPRINT_COMBINE_POOLS.out.vaf_bin)
            .join(FINGERPRINT_COMBINE_POOLS.out.samples_tsv),
        []
    )

    FINGERPRINT_CORRELATION_PATIENTS(
        FINGERPRINT_COMBINE_PATIENTS.out.combined_fp_tsv
            .join(FINGERPRINT_COMBINE_PATIENTS.out.vaf_bin)
            .join(FINGERPRINT_COMBINE_PATIENTS.out.samples_tsv),
        []
    )

    // Matrices for groups up to max_matrix_samples, the pair list above it
    FINGERPRINT_MISLABELS(
        FINGERPRINT_CORRELATION_ALL.out.summary_tsv
            .join(FINGERPRINT_CORRELATION_ALL.out.correlations_tab, remainder: true)
            .join(FINGERPRINT_CORRELATION_ALL.out.observations_tab, remainder: true)
            .join(FINGERPRINT_CORRELATION_ALL.out.pairs_tsv, remainder: true)
            .map { meta, summary, correlations, observations, pairs ->
                [meta, summary, correlations ?: [], observations ?: [], pairs ?: []]
            },
        ch_sample_sheet
            .filter { csv -> csv.readLines().size() >= 3 }
            .first()
    )

    emit:
    combined_fp_tsv_all      = FINGERPRINT_COMBINE_ALL.out.combined_fp_tsv          // channel: [ val(meta), tsv ]
    combined_fp_tsv_pools    = FINGERPRINT_COMBINE_POOLS.out.combined_fp_tsv        // channel: [ val(meta), tsv ]
    combined_fp_tsv_patients = FINGERPRINT_COMBINE_PATIENTS.out.combined_fp_tsv     // channel: [ val(meta), tsv ]
    summary_tsv              = FINGERPRINT_CORRELATION_ALL.out.summary_tsv          // channel: [ val(meta), tsv ]
    pairs_tsv                = FINGERPRINT_CORRELATION_ALL.out.pairs_tsv            // channel: [ val(meta), tsv.gz ]
    overview_png             = FINGERPRINT_CORRELATION_ALL.out.overview_png         // channel: [ val(meta), png ]
    binary_matrix            = FINGERPRINT_CORRELATION_ALL.out.binary_matrix        // channel: [ val(meta), f32, u16 ]
    unexpected_match_pdf     = FINGERPRINT_MISLABELS.out.unexpected_match_pdf       // channel: [ val(meta), pdf ]
    unexpected_match_txt     = FINGERPRINT_MISLABELS.out.unexpected_match_txt       // channel: [ val(meta), txt ]
    unexpected_mismatch_pdf  = FINGERPRINT_MISLABELS.out.unexpected_mismatch_pdf   // channel: [ val(meta), pdf ]
    unexpected_mismatch_txt  = FINGERPRINT_MISLABELS.out.unexpected_mismatch_txt   // channel: [ val(meta), txt ]
}
