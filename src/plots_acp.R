###############################################################################
# plots_acp.R : projection ACP amelioree des clusters
# - echantillon stratifie (au plus 2000 points par cluster) pour voir les petits clusters
# - gros clusters dessines en premier, petits en dernier
# - deux projections : composantes 1-2 et 1-3 ; coefficients de l'ACP affiches
# Usage : RESULTS_DIR=results/2M Rscript src/plots_acp.R
###############################################################################
RESULTS_DIR <- Sys.getenv("RESULTS_DIR", "results/2M")
SMP <- Sys.getenv("DATA_FILE", "data/processed/dataset_sample.csv")
K <- 4
lab  <- c("1 : veille", "2 : chauffe-eau / clim", "3 : buanderie", "4 : cuisine")  # selon la numerotation du run
cols <- c("#1b9e77", "#d95f02", "#7570b3", "#e7298a")
vars <- c("Puiss. active", "Puiss. reactive", "Tension", "Intensite", "Sous-cpt 1", "Sous-cpt 2", "Sous-cpt 3")

centres <- as.matrix(read.csv(file.path(RESULTS_DIR, "centres_K4_hadoop.csv"))); dimnames(centres) <- NULL
X <- as.matrix(read.csv(SMP, header = FALSE)); dimnames(X) <- NULL

# Affectation de chaque point au centre le plus proche
d2 <- sapply(1:K, function(j) rowSums((X - matrix(centres[j, ], nrow(X), ncol(X), byrow = TRUE))^2))
cl <- max.col(-d2, ties.method = "first")
sizes <- tabulate(cl, K)

# ACP : projection des points et des centres
pc <- prcomp(X)
ve <- 100 * pc$sdev^2 / sum(pc$sdev^2)
S  <- pc$x[, 1:3]
Cp <- sweep(centres, 2, pc$center, "-") %*% pc$rotation[, 1:3]

# Echantillon stratifie, gros clusters dessines en premier
set.seed(42)
idx <- unlist(lapply(1:K, function(j) { i <- which(cl == j); if (length(i) > 2000) sample(i, 2000) else i }))
ord <- idx[order(-sizes[cl[idx]])]

dir.create(file.path(RESULTS_DIR, "figures"), showWarnings = FALSE, recursive = TRUE)
png(file.path(RESULTS_DIR, "figures", "05b_projection_ACP_amelioree.png"), 1500, 650, res = 110)
par(mfrow = c(1, 2), mar = c(4.5, 4.5, 3.5, 1))
for (k in 2:3) {
  plot(S[ord, 1], S[ord, k], col = adjustcolor(cols[cl[ord]], 0.5), pch = 20, cex = 0.6,
       xlab = sprintf("Composante 1 (%.0f %% de la variance)", ve[1]),
       ylab = sprintf("Composante %d (%.0f %% de la variance)", k, ve[k]),
       main = sprintf("Composantes 1 et %d", k))
  points(Cp[, 1], Cp[, k], pch = 21, bg = "white", col = "black", cex = 2.2, lwd = 2)
  text(Cp[, 1], Cp[, k], labels = 1:K, cex = 0.9, font = 2)
  if (k == 2) legend("topright", bty = "n", pch = 19, col = cols, cex = 0.85,
                     legend = sprintf("%s (%.1f %%)", lab, 100 * sizes / sum(sizes)))
}
dev.off()

cat(sprintf("Variance expliquee : C1 %.1f %%, C2 %.1f %%, C3 %.1f %% (cumul %.1f %%)\n", ve[1], ve[2], ve[3], sum(ve[1:3])))
load <- round(pc$rotation[, 1:3], 2); rownames(load) <- vars
cat("\nCoefficients de l'ACP (poids de chaque variable sur chaque composante) :\n"); print(load)
write.csv(load, file.path(RESULTS_DIR, "acp_coefficients.csv"))
