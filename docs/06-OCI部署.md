# 部署到 Oracle Cloud（OCI）

> 结论：**可以，而且免费额度绰绰有余。** 但有一步必须先做——登录鉴权（已完成）。

---

## 1. 为什么 OCI 很适合

我们这个系统是「一个 Dart 进程 + 一个 SQLite 文件」：常驻内存 ~80MB，CPU 基本空闲，磁盘 200MB 起。

对照 OCI **Always Free**（永久免费，非试用）的额度：

| 资源 | 额度 | 我们需要 |
|---|---|---|
| VM.Standard.E2.1.Micro（AMD） | 2 台，各 1/8 OCPU + 1GB 内存 | **1 台就够** |
| VM.Standard.A1.Flex（ARM） | 1500 OCPU 小时 + 9000 GB 小时/月 ≈ 2 OCPU + 12GB | 可选，用不满 |
| 块存储 | 共 200 GB | 1 GB 都用不到 |
| 出网流量 | 10 TB/月 | 每月几 MB |
| 公网 IPv4 | 每个实例 1 个 | 1 个 |

**成本：0 元/月。** 唯一要花钱的是域名（约 30~60 元/年）。

---

## 2. 两个必须知道的坑

### 2.1 空闲实例会被回收

OCI 文档明确写了：Always Free 实例如果在 **7 天内**同时满足低内存、低 CPU、低网络，会被判定为空闲并回收。小店一天只用几小时，很容易中招。

**应对**（三选一，建议 1 + 2）：

1. **升级成 Pay As You Go**（推荐）。Always Free 那部分依然**不收费**，只是不再回收你，也基本不用抢容量。
2. 部署 `deploy/heartbeat.sh`，每 10 分钟一次本地请求 + 0.2 秒 CPU 占用（安装脚本已自动配好 cron）。
3. 用 AMD Micro 而不是 A1。

### 2.2 中国大陆访问延迟

OCI 在**中国大陆没有公共云区域**。最近的区域是日本（东京/大阪）、韩国（首尔）、新加坡。

- 东京 → 国内实测通常在 **60~120ms**
- 对收银操作完全够用（一次点击一个往返）

**别选法兰克福/伦敦**，200ms+ 会让前台觉得卡。

### 2.3 抢不到容量

"Out of host capacity" 是常见报错，尤其 A1。遇到就换可用域、换区域，或升级 PAYG（PAYG 容量优先级更高）。

---

## 3. 部署步骤

### 3.1 先决条件

- OCI 账号，创建一个 **Ubuntu 22.04/24.04** 实例（AMD Micro 或 A1 都行）
- 记下公网 IP，配好 SSH 密钥
- 如果要用域名 + HTTPS：把域名 A 记录指向这个 IP

### 3.2 开放端口

OCI 有**两层**防火墙，两处都要放行，否则你会以为服务没起来：

1. **安全列表（Security List / NSG）**：控制台 → 实例 → 子网 → 安全列表 → 入站规则
   - 放行 `TCP 22`（SSH，限你的 IP）
   - 放行 `TCP 80`、`TCP 443`（HTTPS 用）
   - **不要**放行 8080
2. **系统内防火墙**：

```bash
sudo iptables -I INPUT 6 -m state --state NEW -p tcp --dport 80 -j ACCEPT
sudo iptables -I INPUT 6 -m state --state NEW -p tcp --dport 443 -j ACCEPT
sudo netfilter-persistent save
```

### 3.3 上传并安装

```bash
# 本机：打包（排除工具链和依赖缓存）
cd studio-app
tar czf studio-app.tgz --exclude=.toolchain --exclude=.home --exclude=.dart_tool \
    --exclude=data --exclude=packages/*/.dart_tool .

# 传上去
scp studio-app.tgz ubuntu@<公网IP>:/tmp/

# 服务器上
ssh ubuntu@<公网IP>
sudo apt-get update && sudo apt-get install -y unzip sqlite3
mkdir -p /tmp/app && tar xzf /tmp/studio-app.tgz -C /tmp/app
sudo DOMAIN=studio.yourdomain.com bash /tmp/app/deploy/install.sh /tmp/app
```

脚本会做 7 件事：建 `studio` 用户 → 装 Dart SDK → **AOT 编译成单文件可执行** → 放资源 → 装 systemd → 配备份和心跳 cron → 装 Caddy 自动 HTTPS。

### 3.4 验证

```bash
systemctl status studio
journalctl -u studio -f
curl -sI https://studio.yourdomain.com/login | head -3
```

浏览器打开你的域名，**第一次会要求设置管理员密码**——这一步不做完，系统不会放任何人进去。

---

## 4. 安全清单（公开到互联网必须做）

| 项 | 状态 |
|---|---|
| 登录鉴权（PBKDF2-SHA256，12 万轮，加盐） | ✅ 已实现 |
| 会话 Cookie `HttpOnly` + `SameSite=Lax` | ✅ 已实现 |
| HTTPS（Caddy 自动证书 + HSTS） | ✅ 部署脚本已配 |
| 只监听 127.0.0.1，外网走反代 | ✅ systemd 已配 `BIND=127.0.0.1` |
| 登录失败限速 | ⚠️ Caddyfile 里已写，需 `caddy-ratelimit` 插件 |
| 每日自动备份 | ✅ cron 已配 |
| 只有 owner 一个账号 | ⚠️ 先这样；多店员账号是 P2 |
| 操作审计日志 | ✅ `audit_log` 表已在写 |

**上线后立刻做的三件事**：

1. 设置一个**强密码**（12 位以上，别用生日）
2. SSH 只允许密钥登录：`PasswordAuthentication no`
3. 把 `app_config.cookie_secure` 改成 `1`（有了 HTTPS 之后）

---

## 5. 域名与 HTTPS

没有域名就只能用 `http://IP:8080`，那等于明文传密码，**不能上**。

两条路：

**A. 买个域名（推荐）**
最便宜的 `.top`/`.xyz` 一年 20~30 元。Caddy 会自动申请 Let's Encrypt 证书并续期，零维护。

**B. 不给域名就用 SSH 隧道**
```bash
ssh -N -L 8080:127.0.0.1:8080 ubuntu@<公网IP>
# 然后浏览器开 http://localhost:8080
```
只适合你自己用，店员没法用。

---

## 6. 备份

`deploy/backup.sh` 每天 03:30 跑，用 `VACUUM INTO` 热备份（不停机），gzip 存到 `/var/lib/studio/backups/`，保留 30 天。

**但备份和数据库在同一块盘上，盘挂了就一起没。** 再加一步异地：

```bash
# 装 rclone，同步到任意对象存储（OCI 自己的 Object Storage 有 10GB 免费）
rclone config
# 然后追加到 cron
rclone sync /var/lib/studio/backups remote:studio-backup
```

---

## 7. 从本地迁到 OCI（或反过来）

数据就是一个 SQLite 文件：

```bash
# 本地 → 服务器
scp data/studio.db ubuntu@<IP>:/tmp/
sudo systemctl stop studio
sudo cp /tmp/studio.db /var/lib/studio/studio.db
sudo chown studio:studio /var/lib/studio/studio.db
sudo systemctl start studio
```

**代码、schema、业务规则都不用改。** 这就是当初把存储抽象成 `StudioRepository` 的好处。

---

## 8. 部署形态对比

| | 店内那台电脑 | OCI 免费实例 |
|---|---|---|
| 成本 | 0 | 0（域名 30/年） |
| 手机在外看账 | ❌ 要内网穿透 | ✅ 直接访问 |
| 电脑坏了 | ⚠️ 店停业 | ✅ 不受影响 |
| 数据安全 | 靠手动备份 | 自动备份 + 异地 |
| 断网 | ✅ 局域网仍可用 | ❌ 需要联网 |
| 延迟 | 局域网 <1ms | 东京 60~120ms |
| 维护 | 无 | 要会一点 SSH |

**最稳的组合**：OCI 跑主库，店里那台电脑上也跑一份（同一套代码），平时用 OCI，断网时切本地。

不过那是 P2 的事，先把 OCI 单点跑顺。
