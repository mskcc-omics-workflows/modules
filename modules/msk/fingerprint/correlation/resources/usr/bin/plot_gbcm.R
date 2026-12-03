#!/usr/bin/env Rscript

#-------------------------------------------------------------------------------
# Script: plot_gbcm.R
# Author: Hanan Salim
# Date:   2026-02-09
# Version: 0.3.0
#
# Description: This script takes the binary VAF matrix and sample table written
# by complete_FP_table.R (0.2.0 or later), computes pairwise-complete Pearson
# correlations block by block, and writes:
#   - <pool>_summary.tsv: counts of correlations rounded to 2 decimals, split
#     into same-patient, different-patient and self pairs (always)
#   - <pool>_correlations.tab and <pool>_observations.tab: the full matrices,
#     when the group has at most --max_matrix_samples samples
#   - <pool>_pairs.tsv.gz: every same-patient pair and every pair with a
#     correlation of at least --pair_floor, above --max_matrix_samples
#   - <pool>_correlations.f32 and <pool>_observations.u16: the full matrices,
#     column-major, with --binary_matrix
#   - pdf and html heatmaps, when at most --max_heatmap_samples samples are
#     plotted and the full matrices are held; otherwise <pool>_overview.png
#
#-------------------------------------------------------------------------------

rm(list=ls())

library(argparse, quietly = T)
library(plyr, quietly = T)
library(dplyr, quietly = T)
library(data.table, quietly = T)
library(tidyverse, quietly = T)
library(scales, quietly = T)
library(ggforce, quietly = T)
library(gtools, quietly = T)
library(htmlwidgets)
library(ggiraph)


`%notin%` <- Negate(`%in%`)
`%notlike%` <- Negate(`%like%`)


#function to size the dots
calculate_point_size <- function(x,y) {
    n_x <- length(unique(x))
    n_y <- length(unique(y))

    #define your plot size (in inches)
    plot_width_in <- 20
    plot_height_in <- 20

    #convert to mm (1 inch = 25.4 mm)
    plot_width_mm <- plot_width_in * 25.4
    plot_height_mm <- plot_height_in * 25.4

    #calculate tile size in mm
    tile_width_mm <- plot_width_mm / n_x
    tile_height_mm <- plot_height_mm / n_y

    #max circle diameter (fits inside smallest tile dimension)
    max_diameter_mm <- min(tile_width_mm, tile_height_mm)

    #approximate max point size for geom_point (radius in mm)
    max_point_size <- max_diameter_mm

    if (n_x < 3) {
        max_point_size = .7 * max_point_size
    }

    return(max_point_size)
}


#function to create static plots
static_plot <- function(data, max_point_size) {
    n = length(unique(data$Var1))
    legend_size = max_point_size * n * .4

    axis_text_size = if (n < 25) 14 else 10

    p <- ggplot(data, aes(x = Var1, y = Var2)) +
        geom_tile(color = "gray50", linewidth = 0.25, fill = NA) +
        geom_point_interactive(
            aes(size = log2_size,
                fill = value,
                tooltip = paste0(
                    "x: ", Var1, "\n",
                    "y: ", Var2, "\n",
                    "Loci Overlap: ", size, "\n",
                    "Correlation: ", round(value, 2)
                )),
            shape = 21,
            color="NA"
        ) +
        scale_x_discrete(limits = levels(data$Var1)) +
        scale_y_discrete(limits = rev(levels(data$Var2))) +
        scale_fill_viridis_c(
            name = "Correlation",
            option = "viridis",
            direction = -1,
            alpha = 0.75,
            begin = 0,
            end = 1,
            limits = c(-1, 1),
            breaks = seq(-1, 1, by = .25),
            guide = guide_colorbar(direction = "vertical",
                                   title.position = "top",
                                   barheight = unit(legend_size, "mm"),
                                   barwidth = unit(legend_size*.05, "mm")
            )) +
        scale_size_continuous(
            limits = c(0, 14.2),    #known max of log2(size)
            range = c(0, max_point_size),
            breaks = seq(2, 14, by = 4),
            name = "Loci Overlap (log2)",
            guide = guide_legend(direction = "vertical",
                                 title.position = "top",
                                 keyheight = unit(legend_size/4, "mm"),
                                                  override.aes = list(
                                                       color = "black",
                                                       stroke = 0.5
                                                   ))
        ) +
        labs(title = title) +
        theme_minimal() +
        theme(
            text = element_text(family = "Courier"),
            panel.grid = element_blank(),
            axis.text.x = element_text(angle = 90, hjust = 1, size = 10, color = "black"),
            axis.text.y = element_text(size = 10, color = "black"),
            axis.title = element_blank(),
            plot.title = element_text(hjust = 0.5, size = 24, margin = margin(b = 15)),
            legend.position = "right",
            legend.box = "horizontal",
            legend.box.just = "left",
            legend.title.align = 0.5,
            legend.spacing.x = unit(1, "cm"),
            aspect.ratio = 1
        )

    return(p)
}


parser = ArgumentParser(description = 'create correlation plots for a given sample')

parser$add_argument('-v', '--vaf_bin', required = TRUE,
                    help = 'binary VAF matrix from complete_FP_table.R')

parser$add_argument('--samples', required = TRUE,
                    help = 'sample table from complete_FP_table.R')

parser$add_argument('-o', '--analysis_folder', required = TRUE,
                    help = 'output folder')

parser$add_argument('-p', '--pool', required = FALSE,
                    default = "fp_plots",
                    help = 'pool ID')

parser$add_argument('-f', '--filter',
                    action = "store_true",
                    default = FALSE,
                    help = "create pool levelel plots instead of extended plots"
)

parser$add_argument('-s', '--self_contained',
		    action = "store_true",
		    default = FALSE,
		    help = "enable self-contained mode for interactive html plot")

parser$add_argument('--max_heatmap_samples', type = "integer", default = NULL,
                    help = "draw the pdf/html heatmap only when at most this many samples are plotted (default: no limit)")

parser$add_argument('--max_matrix_samples', type = "integer", default = NULL,
                    help = "write full correlation tables only up to this many samples; above it, write a pair list (default: no limit)")

parser$add_argument('--pair_floor', type = "double", default = 0.195,
                    help = "in the pair list, keep pairs from different patients at or above this correlation (default: 0.195)")

parser$add_argument('--binary_matrix', action = "store_true", default = FALSE,
                    help = "also write the full matrices as float32 and uint16 binary files")

parser$add_argument('--threads', type = "integer", default = 1,
                    help = "threads for data.table (BLAS threads come from OPENBLAS_NUM_THREADS)")

parser$add_argument('--block_size', type = "integer", default = 2000,
                    help = "samples per block in the correlation computation (default: 2000)")

parser$add_argument('--overview_max_px', type = "integer", default = 10000,
                    help = "largest overview image side in pixels (default: 10000)")

args = parser$parse_args()

outdir = args$analysis_folder
sample = args$pool
setDTthreads(max(1L, args$threads))

if (args$filter && identical(args$pool, "fp_plots")) {
    message("A pool ID is required to create pool level plots")
    quit(status = 1)
}


#read the binary VAF matrix
samples <- fread(args$samples, sep = "\t", colClasses = c(sample = "character", patient = "character"),
                 na.strings = c("", "NA"))
n <- nrow(samples)
if (n == 0) stop("No samples in ", args$samples)
if (n > 10000 && is.null(args$max_matrix_samples)) {
    warning("More than 10000 samples and --max_matrix_samples is unset: full ", n, " x ", n, " matrices will be written")
}
n_loci <- file.size(args$vaf_bin) / (8 * n)
if (n_loci < 1 || n_loci != floor(n_loci)) {
    stop("Size of ", args$vaf_bin, " is not a whole number of loci for ", n, " samples")
}
if (args$binary_matrix && n_loci > 65535) {
    stop("--binary_matrix stores observations as uint16, which holds at most 65535 loci; got ", n_loci)
}
X <- matrix(NA_real_, n_loci, n, dimnames = list(NULL, samples$sample))
con <- file(args$vaf_bin, "rb")
for (cols in split(seq_len(n), ceiling(seq_len(n) / 1000))) {
    v <- readBin(con, "double", n = n_loci * length(cols), size = 8, endian = "little")
    if (length(v) != n_loci * length(cols)) stop("Short read from ", args$vaf_bin)
    X[, cols] <- v
}
close(con)
patient <- samples$patient
#a missing patient is its own patient, never the same as another missing one
patient[!is.na(patient) & !nzchar(patient)] <- NA

title = paste("Pool:", sample,"; ", as.integer(n_loci)," Loci used",sep = "")

max_matrix <- if (is.null(args$max_matrix_samples)) Inf else args$max_matrix_samples
max_heatmap <- if (is.null(args$max_heatmap_samples)) Inf else args$max_heatmap_samples
write_matrix <- n <= max_matrix
plot_idx <- if (args$filter) which(grepl(args$pool, samples$sample)) else seq_len(n)
draw_heatmap <- write_matrix && length(plot_idx) > 0 && length(plot_idx) <= max_heatmap
draw_overview <- !draw_heatmap && length(plot_idx) > 0
if (length(plot_idx) == 0) message("No sample matches the pool filter '", args$pool, "': no plot is drawn")
type <- if (args$filter) "pool" else "extended"


#observed (0/1), zero-filled values and their squares for a block of samples
prep_block <- function(cols) {
    x <- X[, cols, drop = FALSE]
    m <- !is.na(x)
    z <- x
    z[!m] <- 0
    storage.mode(m) <- "double"
    #centre each column on its own mean: Pearson is shift-invariant, and it
    #removes the cancellation in N*Sxx - Sx^2 for near-constant columns
    mu <- colSums(z) / pmax(colSums(m), 1)
    z <- (z - rep(mu, each = nrow(z))) * m
    list(m = m, z = z, z2 = z * z)
}

#pairwise-complete Pearson correlation between two blocks, as matrix products
#so that large cohorts use BLAS instead of cor()'s single-threaded loop
correlate_block <- function(a, b) {
    N <- crossprod(a$m, b$m)
    Sx <- crossprod(a$z, b$m)
    Sy <- crossprod(a$m, b$z)
    Sxx <- crossprod(a$z2, b$m)
    Syy <- crossprod(a$m, b$z2)
    Sxy <- crossprod(a$z, b$z)
    vx <- N * Sxx - Sx * Sx
    vy <- N * Syy - Sy * Sy
    r <- (N * Sxy - Sx * Sy) / sqrt(vx * vy)
    #fewer than 2 shared loci, or no variance on either side: NA, as cor() gives
    r[N < 2 | vx <= 1e-12 * N * Sxx | vy <= 1e-12 * N * Syy] <- NA
    r[!is.na(r) & r > 1] <- 1
    r[!is.na(r) & r < -1] <- -1
    list(r = r, n = N)
}

#counts of correlations rounded to 2 decimals: bins 1..201 are -1.00..1.00, 202 is NA
corr_bin <- function(r) {
    b <- as.integer(round(round(r, 2) * 100)) + 101L
    b[is.na(b)] <- 202L
    b
}
tally <- list(same_patient = numeric(202), different_patient = numeric(202), self = numeric(202))
add_tally <- function(category, r) {
    tally[[category]] <<- tally[[category]] + tabulate(corr_bin(r), nbins = 202L)
}

#write a tile into a column-major n x n binary file
write_columns <- function(con, values, rows, cols, size) {
    for (k in seq_along(cols)) {
        seek(con, ((cols[k] - 1) * n + (rows[1] - 1)) * size, rw = "write")
        v <- if (size == 2) as.integer(values[, k]) else as.double(values[, k])
        writeBin(v, con, size = size, endian = "little")
    }
}
if (args$binary_matrix) {
    f32 <- file(paste(outdir, "/", sample, "_correlations.f32", sep = ""), "w+b")
    u16 <- file(paste(outdir, "/", sample, "_observations.u16", sep = ""), "w+b")
}

#overview image: each pixel holds the highest correlation among the samples it covers
if (draw_overview) {
    n_plot <- length(plot_idx)
    n_px <- min(n_plot, args$overview_max_px)
    pixel <- rep(NA_integer_, n)
    pixel[plot_idx] <- as.integer(floor((seq_len(n_plot) - 1) * n_px / n_plot)) + 1L
    img <- matrix(NA_real_, n_px, n_px)
}
pool_max <- function(r, pr, pc) {
    keep_r <- which(!is.na(pr))
    keep_c <- which(!is.na(pc))
    if (!length(keep_r) || !length(keep_c)) return(NULL)
    r <- r[keep_r, keep_c, drop = FALSE]
    d <- data.table(pr = rep(pr[keep_r], times = length(keep_c)),
                    pc = rep(pc[keep_c], each = length(keep_r)),
                    v = as.vector(r))
    d[!is.na(v), .(v = max(v)), by = .(pr, pc)]
}
add_overview <- function(r, rows, cols) {
    for (d in list(pool_max(r, pixel[rows], pixel[cols]), pool_max(t(r), pixel[cols], pixel[rows]))) {
        if (is.null(d) || !nrow(d)) next
        ij <- cbind(d$pr, d$pc)
        img[ij] <<- pmax(img[ij], d$v, na.rm = TRUE)
    }
}


#compute block by block
if (write_matrix) {
    fp_matrix <- matrix(NA_real_, n, n, dimnames = list(samples$sample, samples$sample))
    observations <- matrix(0, n, n, dimnames = list(samples$sample, samples$sample))
}
pairs_file <- paste(outdir, "/", sample, "_pairs.tsv.gz", sep = "")
if (!write_matrix) {
    #one gzip stream kept open, so each tile is written as it is found
    #(fwrite(append = TRUE, compress = "gzip") writes a corrupt file)
    pairs_con <- gzfile(pairs_file, "wb")
    writeLines("Sample1\tSample2\tCorrelation\tObservation", pairs_con)
}
blocks <- split(seq_len(n), ceiling(seq_len(n) / max(1L, args$block_size)))
for (bi in seq_along(blocks)) {
    rows <- blocks[[bi]]
    a <- prep_block(rows)
    for (bj in bi:length(blocks)) {
        cols <- blocks[[bj]]
        b <- if (bj == bi) a else prep_block(cols)
        tile <- correlate_block(a, b)
        r <- tile$r
        obs <- tile$n
        same <- outer(patient[rows], patient[cols], "==")
        same[is.na(same)] <- FALSE
        if (bj == bi) {
            r[lower.tri(r)] <- t(r)[lower.tri(r)]
            obs[lower.tri(obs)] <- t(obs)[lower.tri(obs)]
            on_diag <- !is.na(diag(r))
            diag(r)[on_diag] <- 1
            upper <- upper.tri(r)
            add_tally("self", diag(r))
        } else {
            upper <- matrix(TRUE, length(rows), length(cols))
        }
        add_tally("same_patient", r[upper & same])
        add_tally("different_patient", r[upper & !same])
        if (write_matrix) {
            fp_matrix[rows, cols] <- r
            fp_matrix[cols, rows] <- t(r)
            observations[rows, cols] <- obs
            observations[cols, rows] <- t(obs)
        } else {
            keep <- which(upper & !is.na(r) & (same | r >= args$pair_floor), arr.ind = TRUE)
            if (nrow(keep)) {
                write.table(data.frame(
                    Sample1 = samples$sample[rows[keep[, 1]]],
                    Sample2 = samples$sample[cols[keep[, 2]]],
                    Correlation = r[keep],
                    Observation = obs[keep]
                ), pairs_con, sep = "\t", quote = FALSE, row.names = FALSE, col.names = FALSE)
            }
        }
        if (args$binary_matrix) {
            write_columns(f32, r, rows, cols, 4)
            write_columns(u16, obs, rows, cols, 2)
            if (bj != bi) {
                write_columns(f32, t(r), cols, rows, 4)
                write_columns(u16, t(obs), cols, rows, 2)
            }
        }
        if (draw_overview) add_overview(r, rows, cols)
    }
}
if (args$binary_matrix) {
    close(f32)
    close(u16)
}
if (!write_matrix) close(pairs_con)
X <- NULL; a <- NULL; b <- NULL; tile <- NULL; r <- NULL; obs <- NULL
invisible(gc())


#save tables before any plot, so a plot failure can't lose them
bins <- c(sprintf("%.2f", seq(-100, 100) / 100), "NA")
count_text <- function(x) format(x, scientific = FALSE, trim = TRUE)
summary_table <- rbind(
    data.table(category = c("n_samples", "n_loci"), bin = NA_character_, count = count_text(c(n, n_loci))),
    rbindlist(lapply(names(tally), function(k) data.table(category = k, bin = bins, count = count_text(tally[[k]]))))
)
fwrite(summary_table, paste(outdir, "/", sample, "_summary.tsv", sep = ""), sep = "\t", na = "NA")

if (write_matrix) {
    write.table(observations, paste(outdir,"/",sample, '_observations.tab', sep = ''), sep = '\t')
    write.table(fp_matrix, paste(outdir,"/",sample, '_correlations.tab', sep = ''), sep = '\t')
}


if (draw_heatmap) {
    fp_long <- reshape2::melt(fp_matrix)
    obs_long <- reshape2::melt(observations)
    final <- data.frame(fp_long, size = obs_long$value)

    #calculate log2 size column
    final$log2_size <- log2(final$size)

    if (args$filter) {
        message("Creating pool level plots")
        final = final %>% filter(grepl(args$pool, Var1) & grepl(args$pool, Var2))
        final = droplevels(final)
    } else {
        message("Creating extended plots")
    }

    #get max point size
    max_point_size = calculate_point_size(final$Var1, final$Var2)

    #create static plot
    s <- static_plot(final, max_point_size)
    ggsave(paste(outdir,"/",sample,"_", type, '.pdf', sep = ""), plot = s, width = 25, height = 25, units = "in", device = cairo_pdf)

    #create interactive plot
    i = girafe(ggobj = s, width_svg = 25, height_svg = 25,
               options = list(opts_tooltip(css = "padding:5pt; font-size:16pt; color:white; background-color:black;")))
    saveWidget(i, paste(outdir,"/",sample,"_", type,'.html', sep = ""), selfcontained = args$self_contained)
}

if (draw_overview) {
    message("Drawing the cohort overview instead of the heatmap: ", length(plot_idx), " samples")
    colours <- viridisLite::viridis(256, direction = -1)
    #colour index per pixel (257 = grey for no data), then one raster
    index <- as.integer(round((pmin(pmax(img, -1), 1) + 1) / 2 * 255)) + 1L
    index[is.na(index)] <- 257L
    n_px <- nrow(img)
    img <- NULL
    ras <- as.raster(matrix(c(colours, "#BEBEBE")[index], n_px))
    index <- NULL
    png(paste(outdir, "/", sample, "_overview.png", sep = ""), width = n_px + 300, height = n_px + 120,
        type = if (capabilities("cairo")) "cairo" else getOption("bitmapType"))
    par(mar = c(0, 0, 0, 0))
    plot.new()
    plot.window(xlim = c(0, n_px + 300), ylim = c(0, n_px + 120), xaxs = "i", yaxs = "i")
    rasterImage(ras, 0, 0, n_px, n_px, interpolate = FALSE)
    label_size <- max(1, n_px / 1500)
    text(n_px / 2, n_px + 60, paste(title, "; ", length(plot_idx), " samples", sep = ""), cex = label_size)
    rasterImage(as.raster(matrix(rev(colours), ncol = 1)), n_px + 60, n_px * 0.1, n_px + 110, n_px * 0.9, interpolate = FALSE)
    text(n_px + 200, n_px * c(0.1, 0.5, 0.9), c("-1", "0", "1"), cex = label_size)
    invisible(dev.off())
}
