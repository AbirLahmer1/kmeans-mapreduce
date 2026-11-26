# Graphiques des resultats du k-means MapReduce (R de base, sans paquet)
K   <- as.integer(Sys.getenv("KMEANS_K", "4"))
BK  <- Sys.getenv("RMR_BACKEND", "hadoop")
SMP <- Sys.getenv("DATA_FILE", "data/processed/dataset_sample.csv")
RESULTS_DIR <- Sys.getenv("RESULTS_DIR", "results/2M")
OUT <- file.path(RESULTS_DIR, "figures")
dir.create(OUT, showWarnings = FALSE, recursive = TRUE)

vars <- c("Puissance active", "Puissance reactive", "Tension", "Intensite",
          "Sous-cpt 1 (cuisine)", "Sous-cpt 2 (buanderie)", "Sous-cpt 3 (chauffe-eau/clim)")
cols_cl  <- c("#1b9e77", "#d95f02", "#7570b3", "#e7298a", "#66a61e", "#e6ab02", "#a6761d", "#666666")[seq_len(K)]
cols_var <- c("#4e79a7", "#f28e2b", "#e15759", "#76b7b2", "#59a14f", "#edc948", "#b07aa1")

centres <- as.matrix(read.csv(file.path(RESULTS_DIR, sprintf("centres_K%d_%s.csv", K, BK))))
dimnames(centres) <- NULL
hist  <- read.csv(file.path(RESULTS_DIR, sprintf("history_K%d_%s.csv", K, BK)))
sizes <- read.csv(file.path(RESULTS_DIR, sprintf("sizes_K%d_%s.csv", K, BK)))
X <- as.matrix(read.csv(SMP, header = FALSE)); dimnames(X) <- NULL

## 1. Convergence : SSE et deplacement des centres par iteration
png(file.path(OUT, "01_convergence.png"), 1100, 450, res = 110)
par(mfrow = c(1, 2), mar = c(4.5, 4.5, 3, 1))
plot(hist$iteration, hist$sse, type = "b", pch = 19, col = "#4e79a7",
     xlab = "Iteration", ylab = "SSE", main = "Diminution de l'inertie (SSE)")
mv <- hist$movement; mv[mv <= 0] <- NA
plot(hist$iteration, mv, type = "b", pch = 19, col = "#e15759", log = "y",
     xlab = "Iteration", ylab = "Deplacement max des centres (echelle log)",
     main = "Stabilisation des centres")
abline(h = 1e-4, lty = 2, col = "grey40")
dev.off()

## 2. Temps par iteration
png(file.path(OUT, "02_temps_par_iteration.png"), 800, 450, res = 110)
par(mar = c(4.5, 4.5, 3, 1))
barplot(hist$seconds, names.arg = hist$iteration, col = "#76b7b2",
        xlab = "Iteration", ylab = "Secondes",
        main = sprintf("Temps par iteration (moyenne %.0f s)", mean(hist$seconds)))
abline(h = mean(hist$seconds), lty = 2)
dev.off()

## 3. Taille des clusters
png(file.path(OUT, "03_tailles_clusters.png"), 800, 450, res = 110)
par(mar = c(4.5, 4.5, 3, 1))
sz <- sizes$observations[order(sizes$cluster)]
b <- barplot(sz, names.arg = paste("Cluster", seq_len(K)), col = cols_cl,
             ylab = "Nombre d'observations", main = "Taille des clusters", ylim = c(0, max(sz) * 1.15))
text(b, sz, labels = sprintf("%.1f %%", 100 * sz / sum(sz)), pos = 3, cex = 0.9)
dev.off()

## 4. Profil des clusters : valeur standardisee de chaque variable pour chaque centre
png(file.path(OUT, "04_profil_des_clusters.png"), 1200, 550, res = 110)
par(mar = c(4.5, 4.5, 3, 1))
barplot(t(centres), beside = TRUE, names.arg = paste("Cluster", seq_len(K)), col = cols_var,
        ylab = "Valeur standardisee (ecarts-types)", main = "Profil des centres de clusters",
        legend.text = vars, args.legend = list(x = "topleft", cex = 0.7, bty = "n"))
abline(h = 0)
dev.off()

## 5. Projection sur les 2 premieres composantes principales (echantillon)
d2 <- sapply(seq_len(K), function(j)
  rowSums((X - matrix(centres[j, ], nrow(X), ncol(X), byrow = TRUE))^2))
cl <- max.col(-d2, ties.method = "first")
pc <- prcomp(X)
ve <- 100 * pc$sdev^2 / sum(pc$sdev^2)
S  <- pc$x[, 1:2]
Cp <- sweep(centres, 2, pc$center, "-") %*% pc$rotation[, 1:2]
set.seed(42); idx <- sample(nrow(S), min(20000, nrow(S)))
png(file.path(OUT, "05_projection_ACP.png"), 900, 700, res = 110)
par(mar = c(4.5, 4.5, 3, 1))
plot(S[idx, ], col = adjustcolor(cols_cl[cl[idx]], 0.5), pch = 20, cex = 0.5,
     xlab = sprintf("Composante 1 (%.0f %% de la variance)", ve[1]),
     ylab = sprintf("Composante 2 (%.0f %% de la variance)", ve[2]),
     main = "Clusters projetes sur les 2 premieres composantes principales")
points(Cp, pch = 21, bg = "white", col = "black", cex = 2.2, lwd = 2)
text(Cp, labels = seq_len(K), cex = 0.9, font = 2)
legend("topright", legend = paste("Cluster", seq_len(K)), col = cols_cl, pch = 19, bty = "n")
dev.off()

## 6. Methode du coude (si results/coude.csv existe)
if (file.exists("results/coude.csv")) {
  co <- read.csv("results/coude.csv")
  png(file.path(OUT, "06_coude.png"), 800, 450, res = 110)
  par(mar = c(4.5, 4.5, 3, 1))
  plot(co$K, co$WCSS, type = "b", pch = 19, col = "#4e79a7", xlab = "K", ylab = "WCSS",
       main = "Methode du coude (echantillon)")
  abline(v = K, lty = 2, col = "grey40")
  dev.off()
}

cat("Figures ecrites dans", OUT, "\n"); print(list.files(OUT))
