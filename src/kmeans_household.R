
# ============================================================
# K-MEANS MAPREDUCE (rmr2)
# Dataset : Individual Household Electric Power Consumption
# ============================================================


# 1. CONFIGURATION

Sys.setenv(
  HADOOP_CMD = "/home/abir/apps/hadoop-3.5.0/bin/hadoop",
  HADOOP_STREAMING = "/home/abir/apps/hadoop-3.5.0/share/hadoop/tools/lib/hadoop-streaming-3.5.0.jar"
)

suppressMessages({
  library(rmr2)
  library(data.table)
})

BACKEND <- Sys.getenv("RMR_BACKEND", "hadoop")
K <- as.integer(Sys.getenv("KMEANS_K", "4"))

DATA <- Sys.getenv(
  "DATA_FILE",
  "data/processed/dataset_kmeans.csv"
)

INIT_FILE <- Sys.getenv(
  "INIT_FILE",
  "data/processed/dataset_sample.csv"
)

MAX_ITER <- as.integer(Sys.getenv("MAX_ITER", "30"))
TOLERANCE <- 1e-4

RESULTS_DIR <- Sys.getenv(
  "RESULTS_DIR",
  "results/default"
)

rmr.options(backend = BACKEND)

# Vérification des fichiers et paramètres
stopifnot(file.exists(DATA))
stopifnot(file.exists(INIT_FILE))
stopifnot(K >= 1)
stopifnot(MAX_ITER >= 1)

INPUT_PATH <- if (BACKEND == "hadoop") {
  file.path("/user/abir/kmeans/input", basename(DATA))
} else {
  DATA
}


# 2. INITIALISATION DES CENTROIDES

set.seed(42)

initial_data <- fread(INIT_FILE, header = FALSE)

stopifnot(nrow(initial_data) >= K)

centers <- as.matrix(
  initial_data[
    sample(seq_len(nrow(initial_data)), K),
    ,
    drop = FALSE
  ]
)

# Conserver les mêmes centres initiaux
# pour la comparaison avec k-means classique
centers_init <- centers

rm(initial_data)


# 3. MAPPER : AFFECTATION + AGREGATION

kmeans_map <- function(key, values) {

  points <- as.matrix(
    read.csv(
      text = paste(as.character(values), collapse = "\n"),
      header = FALSE
    )
  )

  distances <- matrix(
    0,
    nrow = nrow(points),
    ncol = nrow(centers)
  )

  for (j in seq_len(nrow(centers))) {

    differences <- sweep(
      points,
      2,
      centers[j, ],
      "-"
    )

    distances[, j] <- rowSums(differences^2)
  }

  nearest <- max.col(
    -distances,
    ties.method = "first"
  )

  dmin <- distances[
    cbind(seq_len(nrow(points)), nearest)
  ]

  # Effectif + sommes des 7 variables + SSE
  stats <- rowsum(
    cbind(1, points, dmin),
    group = nearest,
    reorder = TRUE
  )

  colnames(stats) <- paste0(
    "s",
    seq_len(ncol(stats))
  )

  keyval(
    as.integer(rownames(stats)),
    as.data.frame(stats)
  )
}


# 4. REDUCER : ADDITION DES STATISTIQUES

kmeans_reduce <- function(key, values) {

  totals <- colSums(as.matrix(values))

  keyval(
    key,
    as.data.frame(t(totals))
  )
}


# 5. LECTURE DU DATASET

cat(
  "Backend :", BACKEND,
  "| K =", K,
  "| fichier =", DATA,
  "\n"
)

cat("Fichier d'initialisation :", INIT_FILE, "\n")
cat("Dossier des résultats :", RESULTS_DIR, "\n")


# 6. BOUCLE PRINCIPALE K-MEANS

converged <- FALSE
iteration <- 0
history <- data.frame()

execution_time <- system.time({

  for (i in seq_len(MAX_ITER)) {

    cat("\nIteration :", i, "\n")

    t_iter <- proc.time()[["elapsed"]]

    job <- mapreduce(
      input = INPUT_PATH,
      input.format = "text",
      map = kmeans_map,
      reduce = kmeans_reduce,
      combine = TRUE
    )

    aggregated <- from.dfs(job)

    keys_result <- as.integer(aggregated$key)
    vals <- as.matrix(aggregated$val)

    new_centers <- centers
    sizes <- integer(K)

    for (j in seq_along(keys_result)) {

      cluster_id <- keys_result[j]
      totals <- as.numeric(vals[j, ])

      count <- totals[1]

      sizes[cluster_id] <- count

      if (count > 0) {

        new_centers[cluster_id, ] <-
          totals[2:(ncol(centers) + 1)] / count
      }
    }

    # SSE calculée avec les anciens centres
    # avant la mise à jour des centroïdes
    sse <- sum(vals[, ncol(vals)])

    # Déplacement maximal des centroïdes
    movement <- max(
      sqrt(rowSums((new_centers - centers)^2))
    )

    secs <- proc.time()[["elapsed"]] - t_iter

    cat(
      "SSE :", sse,
      "| Deplacement :", movement,
      "| Tailles :", sizes,
      "|", round(secs, 1), "s\n"
    )

    history <- rbind(
      history,
      data.frame(
        iteration = i,
        sse = sse,
        movement = movement,
        seconds = secs
      )
    )

    centers <- new_centers
    iteration <- i

    if (movement < TOLERANCE) {

      converged <- TRUE

      cat("Convergence atteinte.\n")

      break
    }
  }
})


# 7. EVALUATION FINALE AVEC LES CENTRES FINAUX

cat("\nEvaluation finale...\n")

X <- as.matrix(
  fread(DATA, header = FALSE)
)

dist2 <- matrix(
  0,
  nrow = nrow(X),
  ncol = K
)

for (j in seq_len(K)) {

  differences <- sweep(
    X,
    2,
    centers[j, ],
    "-"
  )

  dist2[, j] <- rowSums(differences^2)
}

cluster <- max.col(
  -dist2,
  ties.method = "first"
)

final_sse <- sum(
  dist2[
    cbind(seq_len(nrow(X)), cluster)
  ]
)

cluster_sizes <- table(
  factor(cluster, levels = seq_len(K))
)


# 8. COMPARAISON AVEC K-MEANS CLASSIQUE

cat("\nComparaison avec k-means classique...\n")

km <- stats::kmeans(
  X,
  centers = centers_init,
  algorithm = "Lloyd",
  iter.max = 100
)


# 9. ENREGISTREMENT DES RESULTATS

dir.create(
  RESULTS_DIR,
  showWarnings = FALSE,
  recursive = TRUE
)

write.csv(
  centers,
  file.path(
    RESULTS_DIR,
    sprintf("centres_K%d_%s.csv", K, BACKEND)
  ),
  row.names = FALSE
)

write.csv(
  history,
  file.path(
    RESULTS_DIR,
    sprintf("history_K%d_%s.csv", K, BACKEND)
  ),
  row.names = FALSE
)

write.csv(
  data.frame(
    cluster = seq_len(K),
    observations = as.numeric(cluster_sizes)
  ),
  file.path(
    RESULTS_DIR,
    sprintf("sizes_K%d_%s.csv", K, BACKEND)
  ),
  row.names = FALSE
)


# 10. AFFICHAGE DES RESULTATS

cat("\n========== RESULTATS ==========\n")

cat("\nCentres finaux MapReduce :\n")
print(round(centers, 4))

cat("\nTailles des clusters MapReduce :\n")
print(cluster_sizes)

cat("\nSSE finale MapReduce :", final_sse, "\n")

cat(
  "SSE stats::kmeans :",
  km$tot.withinss,
  "\n"
)

cat("\nIterations :", iteration, "\n")

cat("Convergence :", converged, "\n")

cat(
  "Temps total :",
  execution_time["elapsed"],
  "secondes\n"
)

cat(
  "\nFichiers sauvegardes dans :",
  RESULTS_DIR,
  "\n"
)

cat("\n========== FIN DU PROGRAMME ==========\n")
