# Choix de K : methode du coude + silhouette (echantillon de 100 000 lignes)
X <- as.matrix(read.csv("data/processed/dataset_sample.csv", header = FALSE))
set.seed(42)
ks <- 2:8
fits <- lapply(ks, function(k) {
  cat("K =", k, "...\n")
  kmeans(X, k, nstart = 25, iter.max = 100)
})
wcss <- sapply(fits, function(f) f$tot.withinss)
res <- data.frame(K = ks, WCSS = round(wcss, 1),
                  gain_pct = c(NA, round(100 * (head(wcss, -1) - wcss[-1]) / head(wcss, -1), 1)))
if (requireNamespace("cluster", quietly = TRUE)) {
  idx <- sample(nrow(X), 3000)
  d <- dist(X[idx, ])
  res$silhouette <- sapply(seq_along(ks), function(i)
    round(mean(cluster::silhouette(fits[[i]]$cluster[idx], d)[, "sil_width"]), 3))
}
print(res)
dir.create("results", showWarnings = FALSE)
write.csv(res, "results/coude.csv", row.names = FALSE)
