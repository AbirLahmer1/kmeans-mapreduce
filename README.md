# K-Means Clustering Using R, rmr2 and Hadoop MapReduce

## 1. Project Overview

This project implements the **K-Means clustering algorithm with Apache Hadoop MapReduce, R and the `rmr2` package**.

The objective is to apply the MapReduce programming model to an iterative clustering algorithm, process a real-world dataset, and compare the results with the classical K-Means implementation of R.

The experiments use the *Individual Household Electric Power Consumption* dataset in two configurations:

- a sample of 100,000 observations;
- the complete processed dataset of 2,049,280 observations.

**Execution environment:** Hadoop 3.5.0 in a single-node pseudo-distributed setup under Ubuntu on WSL. No multi-node cluster was used.

## 2. Dataset

**Source:** Hebrail, G. and Berard, A. (2006). *Individual Household Electric Power Consumption*. UCI Machine Learning Repository. https://doi.org/10.24432/C58K54 (licence CC BY 4.0).

Minute-by-minute electricity measurements of one household from December 2006 to November 2010: 2,075,259 rows in the original file.

Seven numerical features are used:

| Feature | Description |
|---|---|
| Global_active_power | Global active power |
| Global_reactive_power | Global reactive power |
| Voltage | Voltage |
| Global_intensity | Global intensity |
| Sub_metering_1 | Sub-metering 1 (kitchen, according to the UCI documentation) |
| Sub_metering_2 | Sub-metering 2 (laundry room, according to the UCI documentation) |
| Sub_metering_3 | Sub-metering 3 (water heater and air conditioner, according to the UCI documentation) |

### Preprocessing (`src/prep_dataset.R`)

1. Load the raw file (separator `;`, missing values encoded as `?`).
2. Remove the 25,979 rows without any measurement (1.25 %), leaving 2,049,280 rows.
3. Standardize every feature (mean 0, standard deviation 1) so that all variables weigh equally in the distance computation.
4. Write the complete dataset and a reproducible sample of 100,000 rows (`set.seed(42)`), without header, which is the format expected by rmr2.

| Dataset | Observations | Features |
|---|---:|---:|
| Complete dataset | 2,049,280 | 7 |
| Sample dataset | 100,000 | 7 |

Processed files are stored in `data/processed/`.

## 3. Technologies and Prerequisites

| Technology | Version | Purpose |
|---|---|---|
| R | 4.3.3 | Algorithm implementation |
| rmr2 | 3.3.1 | R interface for MapReduce |
| functional (R package) | **0.6** | rmr2 dependency (see below) |
| Apache Hadoop | 3.5.0 | MapReduce execution (HDFS and YARN) |
| Java | OpenJDK 17 | Hadoop runtime |
| Ubuntu (WSL) | 24.04 | Operating system |

**Role of rmr2:** it lets Mapper and Reducer functions be written in R and submitted to Hadoop. It provides `mapreduce()`, `keyval()` and `from.dfs()` to manage jobs and their results.

### Configuration required to reproduce the setup

rmr2 3.3.1 dates from 2015 and is not officially validated with Hadoop 3.5.0 or R 4.3. Two settings were required:

1. **`functional` package version 0.6.** Version 0.7 is incompatible with rmr2 3.3.1: the reducer fails with `object 'reduce' not found` while the Hadoop job still reports success and returns an empty result.
2. **`R_LIBS_USER` declared for the YARN containers**, in `mapred-site.xml` (`mapreduce.map.env.R_LIBS_USER` and `mapreduce.reduce.env.R_LIBS_USER`) and in the `yarn.nodemanager.env-whitelist` list of `yarn-site.xml`. Without it the containers cannot find rmr2 (`there is no package called 'rmr2'`).

Other practical points: the Mapper and Reducer return `data.frame` objects (not matrices) because of an incompatibility between rmr2 and R 4.x, and the input is read as `text` and parsed inside the Mapper.
After a WSL restart, start the daemons again: `start-dfs.sh`, `start-yarn.sh`, then `hdfs dfsadmin -safemode wait`.

## 4. Project Architecture

```text
kmeans/
├── README.md
├── check_env.sh                 # environment check
├── data/
│   ├── raw/household_power_consumption.txt
│   └── processed/
│       ├── dataset_kmeans.csv   # complete cleaned and standardized dataset
│       └── dataset_sample.csv   # 100,000-row sample
├── src/
│   ├── prep_dataset.R           # cleaning and standardization
│   ├── coude.R                  # choice of K (elbow and silhouette)
│   ├── kmeans_household.R       # K-Means MapReduce (main script)
│   ├── plots.R                  # figures
│   └── verif_equivalence.R      # comparison with classical K-Means
├── results/
│   ├── coude.csv
│   ├── 100k/                    # results and figures, sample
│   └── 2M/                      # results and figures, complete dataset
├── logs/                        # execution logs
└── archive/                     # previous versions and debugging traces
```

### Logical architecture

```text
 input dataset (HDFS)
          |
          v
 R application: initialization, iteration loop, convergence test
          |
          v
 rmr2: definition and submission of the MapReduce job
          |
          v
 Hadoop:  MAP  ->  COMBINE  ->  SHUFFLE  ->  REDUCE
          |
          v
 updated centroids  ->  convergence test  ->  (next iteration)
```

R manages the initialization, the centroid updates and the convergence loop. rmr2 submits the MapReduce jobs, and Hadoop executes the Map, Combine, Shuffle/Sort and Reduce stages.

## 5. K-Means MapReduce Implementation (`src/kmeans_household.R`)

| Parameter | Value |
|---|---:|
| Number of clusters (K) | 4 |
| Initialization seed | 42 |
| Maximum iterations | 30 |
| Convergence threshold | 0.0001 |
| Distance | Squared Euclidean |

One K-Means iteration is one MapReduce job:

1. **Initialization (R):** 4 centroids drawn at random from the sample dataset (`set.seed(42)`).
2. **Map:** for each block of rows, computes the distance from every point to the centroids, assigns each point to the nearest centroid, then **pre-aggregates per cluster**: count, sum of coordinates and sum of squared distances.
3. **Combine:** adds these partial aggregates on the mapper side (`combine = TRUE`).
4. **Shuffle:** Hadoop groups the intermediate results by cluster identifier.
5. **Reduce:** sums the statistics (`colSums`) and computes the new centroids (sum divided by count).
6. **Convergence test (R):** stops when the maximum centroid movement falls below 1e-4, or when the maximum number of iterations is reached.

Only sums travel between the stages, never the points themselves. On the sample, 100,000 input rows produce only 97 Map output records, reduced to 20 by the combiner. This is what makes the algorithm suitable for large volumes.

## 6. Choice of K

K = 4 was chosen with the elbow method and the silhouette coefficient, computed on the 100,000-row sample (`src/coude.R`, 25 random starts per value of K; silhouette computed on a 3,000-point subsample).

| K | WCSS | Gain vs K-1 | Silhouette |
|---:|---:|---:|---:|
| 2 | 479,733 | — | 0.398 |
| 3 | 357,864 | 25.4 % | 0.411 |
| **4** | **275,244** | **23.1 %** | **0.428** |
| 5 | 237,279 | 13.8 % | 0.342 |
| 6 | 211,077 | 11.0 % | 0.336 |
| 7 | 187,008 | 11.4 % | 0.306 |
| 8 | 173,230 | 7.4 % | 0.306 |

The silhouette is maximal for K = 4 and drops for K = 5, while the inertia gain falls from 23.1 % to 13.8 %. The elbow is not sharp, and a silhouette of 0.43 indicates a moderate cluster structure, which is common on real data. The four clusters are also interpretable as consumption regimes (Section 8).

![Elbow method](results/2M/figures/06_coude.png)

## 7. Experimental Results

| Metric | 100,000 observations | 2,049,280 observations |
|---|---:|---:|
| Clusters | 4 | 4 |
| Iterations | 16 | 14 |
| Final SSE | 275,245.22 | 5,667,424.83 |
| Convergence | Reached | Reached |
| Total time (sum of iteration durations) | 512.4 s | 546.3 s |
| Mean time per iteration | 32.0 s | 39.0 s |

**Scaling on one node:** the data volume is multiplied by 20.5 while the time per iteration increases by a factor of only 1.22. The run time is therefore dominated by the fixed cost of launching YARN jobs (container start-up and R start-up), not by the computation itself.

### Cluster distribution – complete dataset

| Cluster | Observations | Share |
|---:|---:|---:|
| 1 | 1,250,214 | 61.0 % |
| 2 | 695,415 | 33.9 % |
| 3 | 47,769 | 2.3 % |
| 4 | 55,882 | 2.7 % |
| **Total** | **2,049,280** | |

The proportions are almost identical to those of the 100,000-row sample, which shows that the sample was representative. The final centroid movement on the complete dataset was about 0.0000815, below the 0.0001 threshold.

![Convergence](results/2M/figures/01_convergence.png)
![Cluster sizes](results/2M/figures/03_tailles_clusters.png)

## 8. Cluster Interpretation

Centroid values on standardized variables (complete dataset):

| Cluster | Active power | Voltage | Sub-meter 1 | Sub-meter 2 | Sub-meter 3 | Interpretation |
|---:|---:|---:|---:|---:|---:|---|
| 1 | -0.61 | +0.29 | -0.18 | -0.15 | -0.71 | standby / low consumption |
| 2 | +0.71 | -0.36 | -0.15 | -0.14 | +1.20 | water heater or air conditioner running |
| 3 | +2.48 | -0.97 | -0.01 | **+5.85** | +0.50 | laundry room (washing machine, dryer) |
| 4 | +2.74 | -1.13 | **+5.78** | +0.16 | +0.57 | kitchen (oven, dishwasher) |

Voltage drops when the drawn power increases (clusters 3 and 4), which is consistent with the voltage drop of a network under load. The roles of the sub-meters are those given in the UCI documentation.

![Cluster profiles](results/2M/figures/04_profil_des_clusters.png)
![PCA projection](results/2M/figures/05_projection_ACP.png)

## 9. Comparison with Classical K-Means

The MapReduce implementation was compared with R's `stats::kmeans()` using the Lloyd algorithm, on the same complete dataset, with K = 4 and the **same initial centroids**.

| Metric | MapReduce | Classical K-Means |
|---|---:|---:|
| Iterations | 14 | 15 |
| Execution time (s) | 546.281 | 1.688 |
| SSE | 5,667,424.828385 | 5,667,424.828337 |

- Cluster sizes are identical.
- Maximum centroid difference same initial centroids, so cluster labels already match: about 7.55 × 10⁻¹².
- Absolute SSE difference: about 4.74 × 10⁻⁵.

Both implementations produce practically identical clustering results. The MapReduce version is slower in the local environment because Hadoop adds a launch and coordination cost to every iteration.

**Timing note:** the MapReduce time is the sum of the iteration durations, while the classical K-Means time is the measured duration of `stats::kmeans()`. These measurements do not cover exactly the same operations and should not be read as a strictly equivalent benchmark.

**Initialization note:** a comparison where `kmeans()` starts from a different random initialization can end in another local optimum (up to 18 % higher SSE in our trials). This is why the reference comparison uses the same initial centroids.

## 10. Execution Instructions

Run the following commands from the project root directory.

```bash
# 1. Check the environment (start HDFS and YARN first if needed)
bash check_env.sh

# 2. Prepare the datasets
Rscript src/prep_dataset.R

# 3. Upload the datasets to HDFS
hdfs dfs -mkdir -p /user/abir/kmeans/input
hdfs dfs -put -f data/processed/dataset_kmeans.csv /user/abir/kmeans/input/
hdfs dfs -put -f data/processed/dataset_sample.csv /user/abir/kmeans/input/

# 4. Choose K
Rscript src/coude.R

# 5a. K-Means with Hadoop MapReduce, complete dataset
RMR_BACKEND=hadoop DATA_FILE=data/processed/dataset_kmeans.csv \
INIT_FILE=data/processed/dataset_sample.csv KMEANS_K=4 MAX_ITER=30 \
RESULTS_DIR=results/2M Rscript src/kmeans_household.R

# 5b. K-Means with Hadoop MapReduce, sample dataset
RMR_BACKEND=hadoop DATA_FILE=data/processed/dataset_sample.csv \
INIT_FILE=data/processed/dataset_sample.csv KMEANS_K=4 MAX_ITER=30 \
RESULTS_DIR=results/100k Rscript src/kmeans_household.R

# 6. Figures (one run per experiment)
RESULTS_DIR=results/2M Rscript src/plots.R
RESULTS_DIR=results/100k Rscript src/plots.R

# 7. Comparison with classical K-Means
Rscript src/verif_equivalence.R
```

Hadoop services must be running, and the datasets must exist both locally and in HDFS under the expected file names. The Hadoop paths (`HADOOP_CMD`, `HADOOP_STREAMING`) are hard-coded in the scripts and must be adapted for another installation.

## 11. Limitations and Conclusion

### Limitations

- Experiments were run on a single-node Hadoop environment under WSL, not on a multi-node cluster; scalability across several machines was not evaluated.
- Hadoop adds a fixed cost of about 30 to 40 seconds per iteration, far larger than the computation time for these volumes; classical K-Means remains much faster here.
- Numerical equivalence was validated for this dataset, this initialization, this K and this convergence threshold.
- The choice of K relies on a gentle elbow and a moderate silhouette (0.43).
- rmr2 3.3.1 is no longer maintained; using it with Hadoop 3.5.0 and R 4.3 requires the workarounds described in Section 3.

### Conclusion

This project shows that an iterative algorithm, K-Means, can be expressed with Map, Combine and Reduce functions in R with rmr2 and executed on Hadoop. It processed 2,049,280 observations in 14 iterations and produced results practically identical to those of classical K-Means (same cluster sizes, SSE equal to within 5 × 10⁻⁵). It also reveals four interpretable electricity consumption regimes.
The benefit of MapReduce does not show up in run time on a single machine; its value is to make the algorithm executable on volumes that no longer fit in memory or across several nodes.

## Reference

Hebrail, G. and Berard, A. (2006). *Individual Household Electric Power Consumption*. UCI Machine Learning Repository. https://doi.org/10.24432/C58K54
