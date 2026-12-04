#!/usr/bin/env bash
# Writes a self-contained SLURM job for the IRIS scale test, with the three
# module scripts and the generators embedded, so nothing needs copying to IRIS.
# Usage: bundle_scale_test.sh <out.sbatch> <n_samples>
set -euo pipefail
out=$1
n=$2
repo=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
embed() {
    printf "cat > bin/%s <<'FP_EMBED_EOF'\n" "$(basename "$1")"
    cat "$repo/$1"
    printf "FP_EMBED_EOF\n"
}
{
    cat <<EOF
#!/bin/bash
#SBATCH --job-name=fp_scale_${n}
#SBATCH --partition=cpu
#SBATCH --cpus-per-task=8
#SBATCH --mem=96G
#SBATCH --time=12:00:00
#SBATCH --output=fp_scale_${n}_%j.log
set -euo pipefail
N=${n}
mkdir -p bin
EOF
    embed modules/msk/fingerprint/combine/resources/usr/bin/complete_FP_table.R
    embed modules/msk/fingerprint/correlation/resources/usr/bin/plot_gbcm.R
    embed modules/msk/fingerprint/mislabels/resources/usr/bin/unexpected_match_mismatch.R
    embed tests/fingerprint_scaling/synthetic.R
    embed tests/fingerprint_scaling/iris/make_scale_set.R
    cat <<'EOF'
export SINGULARITY_CACHEDIR=${SINGULARITY_CACHEDIR:-$PWD/singularity_cache}
mkdir -p "$SINGULARITY_CACHEDIR" "out_${N}"
COMBINE_IMG=docker://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-plyr_r-tidyverse:8c0daffb3624cb66
CORR_IMG=docker://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-ggforce_pruned:5c045bc9fea1dbd5
export OPENBLAS_NUM_THREADS=8 OMP_NUM_THREADS=8 MKL_NUM_THREADS=8
step() {
    local name=$1; shift
    /usr/bin/time -v -o "time_${N}_${name}.txt" "$@"
    echo "== ${name}: $(grep -E 'Elapsed \(wall|Maximum resident' "time_${N}_${name}.txt" | tr -s ' ' | tr '\n' ' ')"
}
step generate singularity exec "$CORR_IMG" Rscript bin/make_scale_set.R "data_${N}" "${N}" 8
step combine singularity exec "$COMBINE_IMG" Rscript bin/complete_FP_table.R \
    -i "data_${N}/input.tsv" -l "data_${N}/mapper.tsv" -o "out_${N}" -p all -t 8
step correlation singularity exec "$CORR_IMG" Rscript bin/plot_gbcm.R \
    --vaf_bin "out_${N}/all_vaf.bin" --samples "out_${N}/all_samples.tsv" -o "out_${N}" -p all \
    --max_heatmap_samples 500 --max_matrix_samples 10000 --threads 8
if [ -f "out_${N}/all_correlations.tab" ]; then
    PAIR_INPUT="-c out_${N}/all_correlations.tab -n out_${N}/all_observations.tab"
else
    PAIR_INPUT="-p out_${N}/all_pairs.tsv.gz"
fi
step mislabels singularity exec "$COMBINE_IMG" Rscript bin/unexpected_match_mismatch.R \
    -r all -o "out_${N}" -i "data_${N}/sheet.csv" -s "out_${N}/all_summary.tsv" ${PAIR_INPUT} --max_scatter_samples 500
ls -l "out_${N}"
du -sh "data_${N}" "out_${N}"
EOF
} > "$out"
echo "wrote $out"
