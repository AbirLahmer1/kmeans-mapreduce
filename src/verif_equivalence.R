
# ============================================================
# VERIFICATION EQUIVALENCE MAPREDUCE / K-MEANS CLASSIQUE
# Dataset : Individual Household Electric Power Consumption
# Algorithme classique : Lloyd
# ============================================================

suppressMessages(library(data.table))

# 1. CONFIGURATION

K <- 4

DATA_FILE <- "data/processed/dataset_kmeans.csv"
INIT_FILE <- "data/processed/dataset_sample.csv"

RESULTS_DIR <- "results/2M"

# 2. CHARGEMENT DES DONNEES

X <- as.matrix(fread(DATA_FILE, header = FALSE))

init_data <- as.matrix(fread(INIT_FILE, header = FALSE))

cat("Nombre de lignes :", nrow(X), "\n")

# 3. INITIALISATION COMMUNE

set.seed(42)

init <- init_data[
  sample(seq_len(nrow(init_data)), K),
  ,
  drop = FALSE
]

# 4. K-MEANS CLASSIQUE

cat("\nExecution de k-means classique...\n")

temps <- system.time({

  km <- kmeans(
    X,
    centers = init,
    algorithm = "Lloyd",
    iter.max = 100
  )

})

cat("Temps classique :", round(temps[["elapsed"]], 2), "secondes\n")

# 5. LECTURE DES RESULTATS MAPREDUCE

mr <- as.matrix(read.csv(
  file.path(RESULTS_DIR, "centres_K4_hadoop.csv"),
  check.names = FALSE
))

mr_sizes <- read.csv(
  file.path(RESULTS_DIR, "sizes_K4_hadoop.csv")
)

mr_history <- read.csv(
  file.path(RESULTS_DIR, "history_K4_hadoop.csv")
)

# 6. CALCUL DU SSE MAPREDUCE ET DES TAILLES
# Calcul par blocs pour limiter la consommation memoire

sse_mr <- 0
sizes_mr <- integer(K)

block_size <- 50000

for (start in seq(1, nrow(X), by = block_size)) {

  end <- min(start + block_size - 1, nrow(X))

  block <- X[start:end, , drop = FALSE]

  distances <- matrix(
    0,
    nrow = nrow(block),
    ncol = K
  )

  for (j in seq_len(K)) {

    differences <- sweep(
      block,
      2,
      mr[j, ],
      "-"
    )

    distances[, j] <- rowSums(differences^2)
  }

  assignments <- max.col(
    -distances,
    ties.method = "first"
  )

  min_distances <- distances[
    cbind(seq_len(nrow(block)), assignments)
  ]

  sse_mr <- sse_mr + sum(min_distances)

  sizes_mr <- sizes_mr +
    as.integer(table(factor(assignments, levels = seq_len(K))))
}

# 7. APPARIEMENT DES CENTRES
# Les numeros des clusters peuvent etre differents

permutations <- as.matrix(
  expand.grid(rep(list(seq_len(K)), K))
)

permutations <- permutations[
  apply(permutations, 1, function(p) {
    length(unique(p)) == K
  }),
  ,
  drop = FALSE
]

errors <- apply(permutations, 1, function(p) {

  sum(sapply(seq_len(K), function(i) {

    sum((km$centers[i, ] - mr[p[i], ])^2)

  }))

})

best <- permutations[which.min(errors), ]

max_center_error <- max(sapply(seq_len(K), function(i) {

  max(abs(km$centers[i, ] - mr[best[i], ]))

}))

# 8. COMPARAISON DES RESULTATS

sse_classique <- km$tot.withinss

cat("\n")
cat("============================================\n")
cat("       COMPARAISON DES DEUX ALGORITHMES\n")
cat("============================================\n")

cat("\nDONNEES\n")
cat("Nombre de lignes :", nrow(X), "\n")
cat("Nombre de variables :", ncol(X), "\n")
cat("Nombre de clusters :", K, "\n")

cat("\nITERATIONS\n")
cat("K-means classique :", km$iter, "\n")
cat("MapReduce :", nrow(mr_history), "\n")

cat("\nTEMPS D'EXECUTION\n")
cat("K-means classique :",
    round(temps[["elapsed"]], 2), "secondes\n")

cat("MapReduce :",
    round(sum(mr_history$seconds), 2), "secondes\n")

cat("\nSSE FINAL\n")
cat("K-means classique :", sse_classique, "\n")
cat("MapReduce :", sse_mr, "\n")

cat("Ecart absolu :",
    abs(sse_classique - sse_mr), "\n")

cat("\nTAILLES DES CLUSTERS\n")
cat("K-means classique :", km$size, "\n")
cat("MapReduce :", sizes_mr, "\n")

cat("\nCENTRES DES CLUSTERS\n")
cat("Ecart maximal apres appariement :",
    max_center_error, "\n")

cat("\n============================================\n")

if (abs(sse_classique - sse_mr) < 1e-2) {

  cat("Les SSE sont tres proches.\n")

} else {

  cat("Les SSE presentent un ecart a examiner.\n")

}

cat("============================================\n")

# 9. ENREGISTREMENT DE LA COMPARAISON

comparison <- data.frame(
  algorithm = c("MapReduce", "K-means classique"),
  iterations = c(
    nrow(mr_history),
    km$iter
  ),
  time_seconds = c(
    sum(mr_history$seconds),
    temps[["elapsed"]]
  ),
  SSE = c(
    sse_mr,
    sse_classique
  )
)

write.csv(
  comparison,
  file.path(RESULTS_DIR, "comparison.csv"),
  row.names = FALSE
)

cat("\nComparaison sauvegardee dans :",
    file.path(RESULTS_DIR, "comparison.csv"), "\n")
