# Spark 4.1 on Java 21, with the lakehouse jars baked in so nothing is
# downloaded at query time (no --packages, works offline after the build).
#
# Java 21, not 25: Spark 4.1.3 bundles Hadoop 3.4.2, whose security layer calls
# Subject.getSubject(), which Java 23+ no longer supports. Spark fails at
# startup on Java 25 with "UnsupportedOperationException: getSubject is not supported".
FROM docker.io/apache/spark:4.1.3-scala2.13-java21-ubuntu

ARG ICEBERG_VERSION=1.12.0
ARG POSTGRES_JDBC_VERSION=42.7.14
ARG MAVEN=https://repo1.maven.org/maven2

USER root
# SHA-256 sums pinned from Maven Central (verified against the published .sha1 files).
RUN set -eux; cd /opt/spark/jars; \
    fetch() { curl -fsSL -o "$2" "$MAVEN/$1/$2"; echo "$3  $2" | sha256sum -c -; }; \
    fetch org/apache/iceberg/iceberg-spark-runtime-4.1_2.13/${ICEBERG_VERSION} \
          iceberg-spark-runtime-4.1_2.13-${ICEBERG_VERSION}.jar \
          3123c3798af642dd537230923548e013ef41cc28b6626e5225808cf5670a0f82; \
    fetch org/apache/iceberg/iceberg-aws-bundle/${ICEBERG_VERSION} \
          iceberg-aws-bundle-${ICEBERG_VERSION}.jar \
          dd7e49ffa4ac9b215bed846581991259e3aec9bb2fa08d6cec029c46cd66d957; \
    fetch org/postgresql/postgresql/${POSTGRES_JDBC_VERSION} \
          postgresql-${POSTGRES_JDBC_VERSION}.jar \
          73914527305a40cce504b0d3d90b23caf565136912d607ae8ae7c5895512332c; \
    mkdir -p /work && chown spark:spark /work
USER spark
ENV PATH=/opt/spark/bin:$PATH
WORKDIR /work
