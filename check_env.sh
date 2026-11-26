#!/bin/bash
H=/home/abir/apps/hadoop-3.5.0
echo "== Java";   java -version 2>&1 | head -1
echo "== Hadoop"; $H/bin/hadoop version | head -1
echo "== Daemons (attendu : NameNode DataNode SecondaryNameNode ResourceManager NodeManager)"; jps
echo "== HDFS";   $H/bin/hdfs dfs -ls / 2>&1 | grep -v INFO | head -5
echo "== YARN";   $H/bin/yarn node -list 2>&1 | grep -E "Total Nodes|RUNNING"
echo "== Rscript"; which Rscript; Rscript --version 2>&1
echo "== Paquets R (attendu : rmr2 3.3.1, functional 0.6)"
Rscript -e 'for (p in c("rmr2","functional","Rcpp","RJSONIO","digest","stringr","plyr","reshape2","caTools","bitops")) cat(sprintf("%-12s %s\n", p, tryCatch(as.character(packageVersion(p)), error=function(e) "MANQUANT")))' 2>/dev/null
echo "== Config conteneurs"; grep -A1 "R_LIBS_USER" $H/etc/hadoop/mapred-site.xml | grep -E "name|value"
