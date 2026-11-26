
# ============================================================
# 01 - DATA PREPROCESSING
# Dataset: Individual Household Electric Power Consumption
# Objective: Cleaning and standardization for K-means
# ============================================================

library(data.table)

# 1. Paths
INPUT_FILE <- "data/raw/household_power_consumption.txt"
OUTPUT_DIR <- "data/processed"

dir.create(OUTPUT_DIR, recursive = TRUE, showWarnings = FALSE)

# 2. Read raw dataset
raw <- fread(
  INPUT_FILE,
  sep = ";",
  na.strings = c("?", "")
)

# 3. Select the seven numerical features
features <- c(
  "Global_active_power",
  "Global_reactive_power",
  "Voltage",
  "Global_intensity",
  "Sub_metering_1",
  "Sub_metering_2",
  "Sub_metering_3"
)

stopifnot(all(features %in% names(raw)))

data <- as.data.frame(raw)[, features]

# Ensure numerical data
data[] <- lapply(data, as.numeric)

# 4. Remove missing values
n_before <- nrow(data)

data <- na.omit(data)

n_after <- nrow(data)
n_removed <- n_before - n_after

cat("Rows before cleaning:", n_before, "\n")
cat("Rows after cleaning:", n_after, "\n")
cat("Rows removed:", n_removed, "\n")
cat("Percentage removed:",
    round(100 * n_removed / n_before, 2), "%\n")

stopifnot(sum(is.na(data)) == 0)

# 5. Standardization
X_raw <- as.matrix(data)

means <- colMeans(X_raw)
sds <- apply(X_raw, 2, sd)

stopifnot(all(is.finite(sds)), all(sds > 0))

X <- scale(X_raw, center = means, scale = sds)

# Save standardization parameters
parameters <- data.frame(
  feature = features,
  mean = means,
  standard_deviation = sds
)

write.csv(
  parameters,
  file.path(OUTPUT_DIR, "scaling_parameters.csv"),
  row.names = FALSE
)

# 6. Round standardized values
X <- round(X, 4)

# 7. Save complete dataset
write.table(
  X,
  file.path(OUTPUT_DIR, "dataset_kmeans.csv"),
  sep = ",",
  row.names = FALSE,
  col.names = FALSE
)

# 8. Create reproducible sample
set.seed(42)

sample_indices <- sample(nrow(X), 100000)

write.table(
  X[sample_indices, , drop = FALSE],
  file.path(OUTPUT_DIR, "dataset_sample.csv"),
  sep = ",",
  row.names = FALSE,
  col.names = FALSE
)

# 9. Final checks
cat("\nPreprocessing completed successfully.\n")
cat("Observations:", nrow(X), "\n")
cat("Features:", ncol(X), "\n")
cat("Full dataset:", file.path(OUTPUT_DIR, "dataset_kmeans.csv"), "\n")
cat("Sample dataset:", file.path(OUTPUT_DIR, "dataset_sample.csv"), "\n")
