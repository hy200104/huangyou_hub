# syntax=docker/dockerfile:1
#
# 尘埃映画 · 摄影预约系统 镜像
#
# 三阶段：
#   1) web   —— Node 里跑 esbuild，产出 webapp/dist
#   2) build —— Dart SDK 里 AOT 编译出单文件服务端
#   3) runtime —— debian slim + libsqlite3，只留二进制与静态产物
#
# 数据（SQLite / 上传文件 / 密钥）一律不进镜像，挂在 /data。

ARG DART_IMAGE=dart:3.14.0
ARG NODE_IMAGE=node:22-bookworm-slim

# ---------------- 1. 前端构建 ----------------
FROM ${NODE_IMAGE} AS web
WORKDIR /w
RUN corepack enable
# webapp/package.json 把 esbuild 的 macOS 平台包写死在 devDependencies 里，
# 在 Linux 构建会装不上，这里先剔除（esbuild 会按平台自动装可选依赖）
COPY webapp/package.json webapp/pnpm-lock.yaml webapp/pnpm-workspace.yaml ./
RUN sed -i '/@esbuild\/darwin-arm64/d' package.json && pnpm install --no-frozen-lockfile
COPY webapp/ ./
RUN node scripts/build.cjs

# ---------------- 2. 服务端 AOT ----------------
FROM ${DART_IMAGE} AS build
WORKDIR /s
COPY packages/domain ./packages/domain
COPY packages/data_local ./packages/data_local
COPY packages/server ./packages/server
RUN cd packages/server && dart pub get --offline || dart pub get
RUN mkdir -p /out \
 && cd packages/server && dart compile exe bin/server.dart -o /out/studio-server

# ---------------- 3. 运行时 ----------------
FROM debian:bookworm-slim
ARG APP_UID=999
ARG APP_GID=988

# libsqlite3：package:sqlite3 用 dlopen 加载，ldd 看不到但运行时必需
# tzdata：日结按 Asia/Shanghai 切分；curl：给 HEALTHCHECK 用
RUN apt-get update \
 && apt-get install -y --no-install-recommends libsqlite3-0 ca-certificates tzdata curl \
 && rm -rf /var/lib/apt/lists/* \
 && groupadd -g ${APP_GID} studio \
 && useradd -u ${APP_UID} -g ${APP_GID} -m -s /usr/sbin/nologin studio

ENV TZ=Asia/Shanghai \
    PORT=8080 \
    BIND=0.0.0.0 \
    STUDIO_DB=/data/studio.db \
    STUDIO_UPLOAD_DIR=/data/uploads \
    STUDIO_SECRET_KEY_FILE=/data/.secret.key \
    STUDIO_DOCS_DIR=/app/docs \
    STUDIO_WEBAPP_DIR=/app/webapp

WORKDIR /app
COPY --from=build /out/studio-server /app/studio-server
COPY --from=web   /w/dist            /app/webapp
COPY docs/migrations                 /app/docs/migrations

RUN mkdir -p /data/uploads && chown -R ${APP_UID}:${APP_GID} /data /app
USER studio

EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=15s --retries=3 \
  CMD curl -fsS "http://127.0.0.1:${PORT}/api/v1/health" || exit 1

ENTRYPOINT ["/app/studio-server"]
