# 容器化说明（Docker）

> 现状：**线上仍由 systemd + `tool/deploy.sh` 运行**，容器化只做到"镜像能构建、能跑通、可随时切换"，未接管生产。

## 文件

| 文件 | 作用 |
|---|---|
| `Dockerfile` | 三阶段构建：Node 出前端 → Dart AOT 出服务端 → debian-slim 运行时 |
| `.dockerignore` | 构建上下文只带源码，排除 node_modules / dist / 数据文件 |
| `docker-compose.yml` | 本机验证用（端口 8090，数据放 `./var/docker-test`） |
| `.github/workflows/docker.yml` | 手动触发或打 tag 时构建并推送到 GHCR |

## 构建

```bash
# 本机（需要 Docker）
docker build -t studio-app:1.1.0 .

# 服务器（已有 Docker 29.x，编译期会用到 2GB swap）
docker build -t studio-app:1.1.0 .

# 或走 CI：Actions → docker-image → Run workflow
#   产物：ghcr.io/<owner>/<repo>:<tag>
```

镜像大小约 176 MB（Dart AOT 11 MB + debian-slim 基础层 + libsqlite3）。

## 运行

```bash
docker run -d --name studio-app \
  -p 127.0.0.1:8080:8080 \
  -v /var/lib/studio:/data \
  -v /opt/studio/uploads:/data/uploads \
  studio-app:1.1.0
```

端口仍发布在 `127.0.0.1:8080`，现有 Cloudflare 隧道（`cloudflared.service`）指向 `http://127.0.0.1:8080`，**不需要改 DNS 或隧道配置**。

## 挂载点与环境变量

| 容器内路径 | 内容 | 必须持久化 |
|---|---|---|
| `/data/studio.db` | SQLite 数据库（另含 `-wal`/`-shm`） | ✅ |
| `/data/uploads` | 影棚封面、收款码等上传文件 | ✅ |
| `/data/.secret.key` | 加密支付密钥用的 32 字节密钥（首次使用时自动生成，0600） | ✅ 丢失后已加密的配置无法解密 |
| `/app/webapp` | 前端产物 | 打进镜像 |
| `/app/docs/migrations` | 数据库迁移脚本，启动时自动执行 | 打进镜像 |

| 变量 | 镜像默认值 |
|---|---|
| `TZ` | `Asia/Shanghai`（日结按此时区切分，不要改成 UTC） |
| `PORT` / `BIND` | `8080` / `0.0.0.0` |
| `STUDIO_DB` | `/data/studio.db` |
| `STUDIO_UPLOAD_DIR` | `/data/uploads` |
| `STUDIO_SECRET_KEY_FILE` | `/data/.secret.key` |
| `STUDIO_DOCS_DIR` | `/app/docs` |
| `STUDIO_WEBAPP_DIR` | `/app/webapp` |

## 两个必须知道的坑

### 1. SQLite 的 WAL 文件

数据库使用 WAL 模式，`studio.db` 旁边还有 `studio.db-wal`（可能几 MB）和 `studio.db-shm`。
**只拷贝 `studio.db` 会丢数据**：未 checkpoint 的事务都在 `-wal` 里。

迁移容器前应先停服务（或执行 checkpoint），再整体拷贝：

```bash
sudo systemctl stop studio
sudo sqlite3 /var/lib/studio/studio.db "PRAGMA wal_checkpoint(TRUNCATE);"
sudo cp /var/lib/studio/studio.db /path/to/target/
```

### 2. 宿主 uid 与容器用户

镜像内建 `studio` 用户，默认 **uid 999 / gid 988**，与线上宿主机的 `studio` 账号一致，因此可以直接挂载现有目录而不必 chown。
如果换了机器（uid 不同），构建时覆盖：

```bash
docker build --build-arg APP_UID=$(id -u studio) --build-arg APP_GID=$(id -g studio) -t studio-app:1.1.0 .
```

## 从 systemd 切到容器的步骤（未执行）

```bash
sudo systemctl stop studio && sudo systemctl disable studio   # 单元保留，便于回滚
sudo sqlite3 /var/lib/studio/studio.db "PRAGMA wal_checkpoint(TRUNCATE);"
sudo docker run -d --name studio-app --restart always \
  -p 127.0.0.1:8080:8080 \
  -v /var/lib/studio:/data -v /opt/studio/uploads:/data/uploads \
  studio-app:1.1.0
curl -s localhost:8080/api/v1/health
```

回滚：`docker rm -f studio-app && sudo systemctl enable --now studio`

## 限制

- **单实例**：SQLite 单写，不能 `--scale`；要横向扩展必须先换 PostgreSQL。
- **构建吃内存**：`dart compile exe` 约需 1.5 GB，2 GB 内存机器依赖 swap，或改用 CI 构建后 `docker pull`。
