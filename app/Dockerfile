# syntax=docker/dockerfile:1.7
#
# Dockerfile endurecido da pix-api (problemas 3 e 4 do case)
#  - multi-stage: JDK + Maven só no estágio de build; runtime leva apenas JRE + app
#  - base mínima: distroless (sem shell, sem gerenciador de pacotes, sem coreutils)
#  - execução sem root: UID numérico 65532 (permite runAsNonRoot ser verificado pelo kubelet)
#  - JVM ajustada ao limite do container: MaxRAMPercentage em vez de -Xmx fixo
#  - imagens base fixadas por digest (build reprodutível; Dependabot atualiza)

# ---------- Estágio 1: build ----------
FROM maven:3.10.0-eclipse-temurin-27@sha256:a83dca2f65c72ace081f55a63231adbd6d88741caa4fdc68f7d5c9e450d1070c AS build
WORKDIR /workspace

# Camada de dependências separada: só é refeita quando o pom.xml muda.
COPY pom.xml .
RUN --mount=type=cache,target=/root/.m2 mvn -B -q dependency:go-offline

COPY src ./src
# Os testes rodam no job de CI (mvn verify) antes do build da imagem.
RUN --mount=type=cache,target=/root/.m2 mvn -B -q package -DskipTests \
 && java -Djarmode=tools -jar target/pix-api.jar extract --layers --destination /workspace/extracted

# ---------- Estágio 2: runtime ----------
FROM gcr.io/distroless/java21-debian13:nonroot@sha256:128bd878463537eef7771b50fecf68faace9089f654a2d233f1c4f344e6817d9

ARG VERSION=dev
ARG REVISION=unknown
LABEL org.opencontainers.image.title="pix-api" \
      org.opencontainers.image.description="PayNorte Pix API (demo DevSecOps)" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.licenses="Apache-2.0"

WORKDIR /app

# Camadas do Spring Boot (dependências mudam pouco -> cache e pull mais rápidos).
# Arquivos ficam com dono root e somente leitura para o usuário da app:
# o processo não consegue alterar o próprio código.
COPY --from=build /workspace/extracted/dependencies/ ./
COPY --from=build /workspace/extracted/spring-boot-loader/ ./
COPY --from=build /workspace/extracted/snapshot-dependencies/ ./
COPY --from=build /workspace/extracted/application/ ./

# JVM consciente do container:
#  MaxRAMPercentage=70  -> heap = 70% do limit; sobra ~30% para metaspace, threads, code cache, buffers
#  ExitOnOutOfMemoryError -> em OOM de heap o processo morre e o Kubernetes reinicia limpo
#  (o OOMKilled do case vem de -Xmx/heap padrão maior que o limit do pod)
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=70.0 -XX:InitialRAMPercentage=50.0 -XX:+ExitOnOutOfMemoryError -XX:+UseG1GC -Djava.io.tmpdir=/tmp -Dfile.encoding=UTF-8"

USER 65532:65532
EXPOSE 8080 8081

ENTRYPOINT ["/usr/bin/java", "-jar", "/app/pix-api.jar"]
