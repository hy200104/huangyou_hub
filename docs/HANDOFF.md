# 项目交接（Handoff）

> 更新时间：2026-12-12 ｜ 对应提交：`54a1a61` ｜ 线上：<https://huangyou.win>

这份文档面向"接手这个项目的人或下一个会话"：现在是什么状态、东西在哪、出事怎么办。

## 1. 一句话说明

单店摄影工作室的预约与记账系统：Dart 后端（shelf + SQLite）+ React 前端，跑在一台云服务器的 Docker 容器里，通过 Cloudflare 隧道对外，域名 huangyou.win。

## 2. 当前运行形态

| 项 | 值 |
|---|---|
| 服务器 | 腾讯云香港 119.28.143.219（Ubuntu 24.04，2 核 / 2 GB / 40 GB） |
| 应用 | Docker 容器 `studio-app`，镜像 `studio-app:1.1.1`（176 MB） |
| 端口 | `127.0.0.1:8080`（只对本机，docker-proxy 转发） |
| 外网 | `cloudflared.service`（宿主机 systemd）→ Cloudflare 边缘 HTTPS |
| 数据库 | `/var/lib/studio/studio.db`（约 528 KB，WAL 模式） |
| 上传文件 | `/opt/studio/uploads`（14 个：studio/ 11 张、pay/ 3 张） |
| 旧运行方式 | `studio.service` systemd，已 `disable`，二进制与产物保留用于回滚 |
| 时区 | 容器内 `TZ=Asia/Shanghai`，日结按此切分 |

挂载关系：

```
/var/lib/studio      → /data       （studio.db / -wal / -shm）
/opt/studio/uploads  → /uploads    （STUDIO_UPLOAD_DIR=/uploads）
```

## 3. 代码位置

| 位置 | 说明 |
|---|---|
| 本地工作区 | `studio-app/`，git 仓库，分支 `main` |
| GitHub | `github.com/hy200104/huangyou_hub`，与本地同步 |
| 服务器 | 容器内只有编译产物；源码不落盘（构建期临时目录已清理） |

技术栈：Dart 3.14（`shelf` / `sqlite3` / `crypto`）+ React 18 + TypeScript + esbuild。

## 4. 日常运维

```bash
# 状态与健康
sudo docker ps --filter name=studio-app
curl -s localhost:8080/api/v1/health

# 日志
sudo docker logs -f studio-app --tail 100

# 重启
sudo docker restart studio-app

# 进容器
sudo docker exec -it studio-app sh

# 查库（宿主机上操作，与容器同一文件）
sudo sqlite3 /var/lib/studio/studio.db "select count(*) from studio;"
```

## 5. 发布新版本

```bash
# 1) 本地构建镜像（需 Docker）
docker build -t studio-app:1.1.1 .

# 2) 传到服务器
docker save studio-app:1.1.1 | ssh ubuntu@119.28.143.219 'sudo docker load'

# 3) 替换容器（数据卷不变，约 10 秒中断）
ssh ubuntu@119.28.143.219 'sudo docker rm -f studio-app && sudo docker run -d \
  --name studio-app --restart always \
  --log-driver json-file --log-opt max-size=10m --log-opt max-file=3 \
  -p 127.0.0.1:8080:8080 \
  -v /var/lib/studio:/data -v /opt/studio/uploads:/uploads \
  -e STUDIO_UPLOAD_DIR=/uploads -e TZ=Asia/Shanghai \
  studio-app:1.1.1'
```

> ⚠️ **不要再用 `tool/deploy.sh`**：它是为 systemd 写的，会把文件写到 `/opt/studio` 并尝试重启 `studio.service`，容器不读那些文件。

## 6. 回滚到 systemd

```bash
sudo docker rm -f studio-app
sudo systemctl enable --now studio
curl -s localhost:8080/api/v1/health
```

`/opt/studio/studio-server`、`/opt/studio/webapp`、`/opt/studio/docs` 都还在，回滚可用。

## 7. 必须知道的六条约束

1. **数据只有一份**：`/var/lib/studio/studio.db`，**没有任何自动备份**（按店主决定关闭）。要备份就整体拷目录，必须含 `-wal`/`-shm`，或先 `PRAGMA wal_checkpoint(TRUNCATE)`。
2. **单实例**：SQLite 单写，容器只能 1 个，也不能和 systemd 同时跑。
3. **时区是业务参数**：`TZ=Asia/Shanghai`，改成 UTC 会把晚场账记到前一天。
4. **人机验证是全站闸门**：`config.turnstile_enabled=1` 时，未验证用户只会看到验证页，业务 API 统一 `401 gate_required`。Turnstile 不可用时改这条配置为 `0` 可临时放行。
5. **加密密钥**：目前 `/var/lib/studio/.secret.key` 尚不存在（说明还没存过需要加密的支付密钥）。一旦你在后台填写支付密钥，首次会生成该文件，**它必须留在 `/data` 卷里**，否则已存密钥无法解密。
6. **金额口径**：充值与定金都不是收入，只有核销确认营业收入；日结同时出现金流与营业收入两个数字，对不上是正常的，看口径。

## 8. 已知待办与风险

| 项 | 状态 |
|---|---|
| 数据库备份 | 无（店主明确不要自动备份） |
| `STUDIO_UPLOAD_DIR` 默认值 | 代码里回退到 `/opt/studio/uploads`，容器里显式传 `/uploads` |
| `STUDIO_SECRET_KEY` 用途 | 只确认被 `secret_box.dart` 读取，具体加密对象未在文档中说明 |
| 贡献指南 | 仓库无 `CONTRIBUTING.md` |
| 许可证 | MIT（`LICENSE`） |
| CI 镜像构建 | `.github/workflows/docker.yml` 已就绪，未在 Actions 上实跑过 |

## 9. 排障速查

| 现象 | 排查 |
|---|---|
| 站点 502/530 | 先看隧道：`systemctl status cloudflared`，再看容器 `sudo docker ps` |
| 页面只有"人机验证" | 闸门开启中，属正常；Turnstile 故障时把 `config.turnstile_enabled` 置 0 |
| 图片 404 | 检查 `/opt/studio/uploads` 是否挂到 `/uploads`，以及 `STUDIO_UPLOAD_DIR` |
| 日结金额异常 | 确认容器 TZ 与时区，再核对现金流/营业收入两个口径 |
| 容器起不来 | `sudo docker logs studio-app`；常见是 `libsqlite3` 缺失或 `/data` 权限 |
| 数据库被锁 | 是否同时跑了 systemd 与容器两个进程 |

## 10. 关键文件索引

| 文件 | 内容 |
|---|---|
| `README.md` | 项目介绍、安装、用法、API 概览 |
| `docs/DOCKER.md` | 容器化细节、切换与回滚步骤 |
| `deploy/DEPLOYED.md` | 线上实例记录（服务器、域名、隧道、当前形态） |
| `docs/PAYMENT.md` | 支付接入与退款口径 |
| `docs/TURNSTILE.md` | 人机验证配置与排障 |
| `docs/REDEPLOY.md` | 迁到新服务器的步骤 |
| `docs/migrations/` | 数据库迁移（001–009，启动时自动执行） |

## 11. 服务器上与本项目无关的组件（已确认，勿误判）

服务器不是本项目独占，以下内容**由店主本人部署并确认保留**，交接时不要当作异常处理：

| 组件 | 说明 |
|---|---|
| 容器 `xui-app` | 3x-ui 代理面板，镜像 `xui-app:3.12.0`（327 MB），`--network host`，2026-12-11 05:37 由店主安装 |
| 容器 `elastic_proskuriakova` | `hello-world`，安装 3x-ui 时的连通性测试残留，已退出 |
| 主机侧 `/usr/local/x-ui`、`/etc/x-ui` | 3x-ui 的主机安装目录，面板监听 127.0.0.1:21543 / 2096，xray 监听 127.0.0.1 |
| `/root/.ssh/authorized_keys` | 一条 ed25519（`SHA256:9I9Wq/+VU36t1Z870uITaBEV5NdTB+4Abj42Tro5eZ8`，2026-12-09 由店主通过腾讯云 OrcaTerm 加入） |

确认依据：2026-12-11 05:31 店主用密码从自有 IP 登录后执行了 `/usr/local/x-ui` 相关检查命令，
05:33 导入 x-ui 镜像，05:37 起容器，05:39 跑 hello-world 测试。**不是入侵。**

### 已知并接受的风险

| 风险 | 现状 | 决定 |
|---|---|---|
| SSH 允许密码登录 | `PasswordAuthentication yes`，单日失败爆破约 1200 次（均未成功） | 店主需要密码登录，**暂不关闭**；如需加固：改 `/etc/ssh/sshd_config.d/` 置 `PasswordAuthentication no` 后 `systemctl reload ssh` |
| 端口暴露 | 本机仅 22 对公网；预约系统 8080 与 x-ui 相关端口均只监听 127.0.0.1 | 保持 |

## 12. 最近两次修复（2026-12-12，已上线）

| 问题 | 根因 | 修法 |
|---|---|---|
| 后台「确认充值」连点两次记两笔、生成两个订单号 | 前端按钮无提交态、接口无幂等、仓储直接插单 | 弹窗打开生成一次 `requestId`；接口透传到仓储；仓储先按 `(store_id, idempotency_key)` 回读，并发时靠唯一索引 `uq_recharge_idem` 兜底，命中即返回同一单 |
| 场照注册的会员昵称显示成 QQ 号 | 场照下单把 `customerName`（QQ）当会员昵称写入；正片用的是 `customerName`（CN，本来就对） | 场照改用 `cosName`（CN），空则回退；迁移 011 按「当前昵称 == 该手机号场照单里的 QQ」回填历史数据 |

验证证据：

- 后端 324 个测试全过，新增 `test/recharge_idempotency_test.dart`（同 requestId 双击 → 1 单 1 批次 1 次加次数；不同 requestId → 2 单；场照会员昵称 = CN）
- 线上迁移台账 10 条（010/011 都在），`recharge_order.idempotency_key` 列与 `uq_recharge_idem` 索引已建
- 历史数据回填结果：`予枫 / 猫条 / 团团猫 / 小芸`（原来是 9397936 / 2637371793 / 1599834226 / 3965079156）
