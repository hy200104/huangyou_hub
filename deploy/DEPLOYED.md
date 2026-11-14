# 当前部署记录

> 这份文件记录线上实例的关键信息。**不要写密码。**

## 服务器

| 项 | 值 |
|---|---|
| IP | 171.80.8.181 |
| 服务商 | 黄油云主机（湖北电信） |
| 系统 | Ubuntu 24.04.2 LTS · x86_64 |
| 规格 | 1 核 / 1944 MB 内存 / 2GB swap |
| 时区 | **Asia/Shanghai (CST +0800)** |
| 部署时间 | 2026-11-14 |

## 服务

| 项 | 值 |
|---|---|
| 应用进程 | `studio.service`（systemd，开机自启） |
| 监听 | `127.0.0.1:8080`（只对本机，外网走隧道） |
| 隧道 | `studio-tunnel.service`（cloudflared 快速隧道） |
| 公网地址 | 见下方「访问地址」（重启会变） |
| 数据库 | `/var/lib/studio/studio.db` |
| 备份 | 每日 03:30 → `/var/lib/studio/backups/`，保留 30 天 |
| 心跳 | 每 10 分钟（防实例被判空闲） |

## 访问地址（正式，永久固定）

```
https://huangyou.win              ← 主地址
https://www.huangyou.win          ← 同上（www 别名）
```

```
https://huangyou.win              ← 主地址
https://www.huangyou.win
```

- 域名：`huangyou.win`（Cloudflare 托管，active）
- 隧道 ID：`47d07716-3fc1-48de-8a1e-e41c1b05543a`（命名隧道 `studio`）
- 证书：Cloudflare 自动签发并续期
- HTTP → HTTPS：应用层 301 强制跳转
- Cookie：`Secure` 已开启
- 二维码：`https://huangyou.win/qr.svg`，随访问域名自动更新

旧临时隧道（`studio-tunnel.service`）已停用，保留以便应急：

```bash
systemctl enable --now studio-tunnel    # 应急切回
systemctl disable --now studio-tunnel   # 切回正式
```

## 常用命令

```bash
# 看日志
ssh root@171.80.8.181 'journalctl -u studio -f'

# 重启应用
ssh root@171.80.8.181 'systemctl restart studio'

# 手动备份
ssh root@171.80.8.181 '/opt/studio/backup.sh'

# 升级（本机执行）
./tool/deploy.sh root@171.80.8.181
```

## 尚未完成

| 项 | 原因 | 后续 |
|---|---|---|
| 正式域名 + HTTPS | 大陆机房需 ICP 备案 | 备案后用 `--domain` 重跑部署，Caddy 自动签证书 |
| 快速隧道换命名隧道 | 需自有域名接入 Cloudflare | 同上 |
| 异地备份 | 现在只备到同盘 | 加 rclone 同步到对象存储 |
