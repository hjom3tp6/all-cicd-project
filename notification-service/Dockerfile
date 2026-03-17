########################################
# Notification Service - Multi-stage Dockerfile
# 最佳化策略：
#   1. 分離 pom.xml 依賴下載與程式碼編譯（Maven 依賴 layer cache）
#   2. 使用 Spring Boot layered JAR 分離 dependencies / application
#   3. 使用 Eclipse Temurin JRE slim 減小最終 image 大小
########################################

# ─── Stage 1: Maven 依賴快取層 ─────────────────────────
FROM eclipse-temurin:17-jdk-jammy AS deps

WORKDIR /build

# 先只複製 pom.xml，下載依賴（此層只有 pom 變更時才重建）
COPY pom.xml .
RUN --mount=type=cache,target=/root/.m2/repository \
    mvn dependency:go-offline -B -q

# ─── Stage 2: 編譯打包 ────────────────────────────────
FROM deps AS builder

# 複製原始碼並打包（依賴已在前一層快取）
COPY src ./src
RUN --mount=type=cache,target=/root/.m2/repository \
    mvn package -DskipTests -B -q

# 使用 Spring Boot layertool 解壓分層 JAR
RUN java -Djarmode=layertools -jar target/*.jar extract --destination /extracted

# ─── Stage 3: 最終 Runtime Image ──────────────────────
FROM eclipse-temurin:17-jre-jammy AS runtime

ARG VERSION=1.0.0
ARG BUILD_NUMBER=0

LABEL maintainer="Platform Engineering Team" \
      version="${VERSION}" \
      build="${BUILD_NUMBER}"

# 安全：以非 root 用戶執行
RUN groupadd -r appuser && useradd -r -g appuser -d /app appuser
WORKDIR /app

# 按照變更頻率分層複製（底層最穩定 → 頂層最頻繁變更）
COPY --from=builder /extracted/dependencies/ ./
COPY --from=builder /extracted/spring-boot-loader/ ./
COPY --from=builder /extracted/snapshot-dependencies/ ./
COPY --from=builder /extracted/application/ ./

# 建立 tmp 目錄供 Spring Boot 使用
RUN mkdir -p /app/tmp && chown -R appuser:appuser /app

USER appuser

EXPOSE 8080

# JVM 調優參數：容器感知記憶體限制
ENV JAVA_OPTS="-XX:+UseContainerSupport \
               -XX:MaxRAMPercentage=75.0 \
               -XX:InitialRAMPercentage=50.0 \
               -Djava.security.egd=file:/dev/./urandom"

HEALTHCHECK --interval=30s --timeout=5s --retries=3 --start-period=40s \
    CMD curl -f http://localhost:8080/actuator/health/liveness || exit 1

ENTRYPOINT ["sh", "-c", "java ${JAVA_OPTS} org.springframework.boot.loader.launch.JarLauncher"]
