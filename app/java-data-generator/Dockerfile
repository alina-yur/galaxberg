# Multi-stage build: compile with Maven on Java 21, run on a slim Java 21 JRE.
FROM docker.io/library/maven:3.9.11-eclipse-temurin-21 AS build
WORKDIR /src
COPY pom.xml .
RUN mvn -q -B dependency:go-offline
COPY src src
RUN mvn -q -B -DskipTests package

FROM docker.io/library/eclipse-temurin:21.0.8_9-jre
COPY --from=build /src/target/galaxberg-data-generator.jar /app/generator.jar
ENTRYPOINT ["java", "-jar", "/app/generator.jar"]
CMD ["--size", "medium", "--out", "/out"]
