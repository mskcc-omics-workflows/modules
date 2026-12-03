#!/bin/bash
#SBATCH --job-name=fp_blas_check
#SBATCH --partition=cpushort
#SBATCH --cpus-per-task=8
#SBATCH --mem=16G
#SBATCH --time=00:45:00
#SBATCH --output=fp_blas_check_%j.log
# Reports which BLAS library the fingerprint correlation container uses, and how
# fast it multiplies matrices shaped like one block of the real panel.
set -euo pipefail
export SINGULARITY_CACHEDIR=${SINGULARITY_CACHEDIR:-$PWD/singularity_cache}
mkdir -p "$SINGULARITY_CACHEDIR"
IMG=docker://community.wave.seqera.io/library/r-argparse_r-data.table_r-dplyr_r-ggforce_pruned:5c045bc9fea1dbd5
singularity exec "$IMG" bash -c 'ls -l /opt/conda/lib/libblas* /opt/conda/lib/liblapack* 2>/dev/null; ls /opt/conda/conda-meta | grep -iE "blas|openblas|mkl|netlib" || true'
for t in 1 8; do
    OPENBLAS_NUM_THREADS=$t OMP_NUM_THREADS=$t MKL_NUM_THREADS=$t singularity exec "$IMG" Rscript -e '
        si <- sessionInfo(); cat("BLAS:", si$BLAS, "\nLAPACK:", si$LAPACK, "\n")
        set.seed(1); X <- matrix(runif(18517 * 2000), 18517)
        cat("threads", Sys.getenv("OPENBLAS_NUM_THREADS"), "crossprod 18517x2000 seconds:", system.time(crossprod(X))[["elapsed"]], "\n")'
done
