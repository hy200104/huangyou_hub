# 当前部署记录

> 这份文件记录线上实例的关键信息。**不要写密码。**

## 服务器

| 项 | 值 |
|---|---|
| IP | 119.28.143.219 |
| 服务商 | 腾讯云 · 香港（hkg 节点） |
| 系统 | Ubuntu 24.04.4 LTS · x86_64 |
| 规格 | 2 核 / 1967 MB 内存 / 2 GB swap / 40 GB 盘（33 GB 可用） |
| 时区 | Asia/Shanghai (CST +0800) |
| 登录 | 用户 ubuntu（sudo 免密），root 禁用；部署公钥 studio-deploy |
| 部署时间 | 2026-12-03（2026-12-11 改为 Docker 运行） |

## 服务（Docker，2026-12-11 起）

| 项 | 值 |
|---|---|
| 运行方式 | Docker 容器 `studio-app`（镜像 `studio-app:1.1.0` / `latest`） |
| 编排 | `docker run --restart always`，日志 `json-file` 10 MB × 3 |
| 监听 | `127.0.0.1:8080`（docker-proxy 转发，外网仍走隧道） |
| 容器内用户 | `studio`（uid 999 / gid 988，与宿主机一致） |
| 数据挂载 | `/var/lib/studio → /data`，`/opt/studio/uploads → /data/uploads` |
| 数据库 | `/var/lib/studio/studio.db`（WAL，另有 -wal/-shm） |
| 资源占用 | 内存约 10 MB / 2 GB |
| 健康检查 | 镜像内置 `curl /api/v1/health`，30 秒一次 |
| 隧道进程 | `cloudflared.service`（宿主机 systemd，未改动） |
| 回滚 | `docker rm -f studio-app && sudo systemctl enable --now studio`（旧单元与二进制仍保留） |

## 服务（旧：systemd，已停用）

| 项 | 值 |
|---|---|
| 应用进程 | `studio.service`（已 `disable`，单元文件保留） |
| 程序 | `/opt/studio/studio-server`（AOT 单文件 10.5 MB，保留作回滚） |

| 项 | 值 |
|---|---|
| 应用进程 | studio.service（systemd，开机自启） |
| 监听 | 127.0.0.1:8080（只对本机，外网走隧道） |
| 隧道进程 | cloudflared.service（远程管理型隧道） |
| 数据库 | /var/lib/studio/studio.db |
| 程序 | /opt/studio/studio-server（AOT 单文件，10.5 MB） |
| Dart SDK | /opt/dart-sdk（3.14.0） |
| 定时任务 | 仅 */5 * * * * studio-healthcheck（不做备份） |

## 访问地址（永久固定）

```
https://huangyou.win              ← 主地址
https://www.huangyou.win          ← 同上（www 别名）
```

- 域名：huangyou.win（Cloudflare 托管，Zone 212e1dda0b93a8a224175529c4ec27a2）
- 隧道：0f3dbe34-954b-4fe3-b4d4-597510acc648（名称「黄油」，远程配置，4 条连接健康）
- 隧道入口：huangyou.win / www.huangyou.win → http://127.0.0.1:8080
- DNS：两条 CNAME 指向隧道 UUID，**切服务器不需要改解析**
- 证书：Cloudflare 边缘自动签发

## 换服务器时的动作

不需要迁移数据、不需要改 DNS：

1. ./tool/deploy.sh ubuntu@新IP --key ~/.ssh/id_ed25519
2. 新机器上 sudo cloudflared service install <隧道token>
3. 旧机器 sudo systemctl stop cloudflared（否则两边分流）

## 换下来的旧机器

171.80.8.181（黄油云主机，原上海机）已于 2026-12-02 起失联：
SSH 握手被掐断、8080 应用无响应、隧道 0 连接。业务已整体迁到腾讯云香港。
上面的配置（影棚/套餐/展会/收款码/Turnstile 密钥）随之丢失，新库为全新空白状态。
