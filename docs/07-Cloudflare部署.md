# 用 Cloudflare 部署 / 加固

> 结论：**Cloudflare 最适合当「门」，不适合当「房子」。**
> 隧道（Tunnel）+ 访问控制（Access）能让你零成本把店里电脑的服务安全地暴露出去；
> 但要把后端整体搬到 Cloudflare（Workers + D1），等于把 Dart 那套业务规则重写一遍，不建议。

---

## 1. 四种产品，先分清

| 产品 | 作用 | 适合我们 | 免费额度 |
|---|---|---|---|
| **Tunnel** | 内网服务 → 公网 https，不用公网 IP、不开端口 | ✅ 主力 | 免费 |
| **Access（Zero Trust）** | 应用前面再加一层身份验证（邮箱验证码 / SSO） | ✅ 建议加 | 免费 50 用户 |
| **Workers + D1** | 无服务器计算 + SQLite 兼容库 | ⚠️ 要重写后端 | D1 存储 5GB 等，以官网为准 |
| **Pages** | 静态站点 | ❌ 我们是服务端渲染 | — |

**为什么不要 Workers + D1**：我们全部业务规则在 `packages/domain`（Dart）。搬到 Workers 意味着用 TS 重写一遍充值换算、核销扣次、定金 7 天判定——两套实现必然会有分歧，而分歧的代价是账目错误。**保留一套规则比省下一台机器重要得多。**

---

## 2. 方案 A：Tunnel + 店里那台电脑（零服务器成本）

### 适用场景

- 店里本来就有一台开着的电脑（收银机）
- 老板/员工在外想看账
- 不想买服务器

### 5 分钟快速验证（不需要账号、不需要域名）

```bash
./deploy/tunnel-quick.sh
```

它会启动本地服务并建立临时隧道，打印出类似：

```
https://random-words-1234.trycloudflare.com
```

手机直接打开这个地址就能用。**缺点**：每次重启地址都变，无 SLA，仅供演示和应急。

### 正式使用（命名隧道 + 自己的域名）

**前置**：域名 NS 接入 Cloudflare（免费）。没有域名就先买一个，20~30 元/年。

```bash
# 1) 安装 cloudflared
#    macOS: brew install cloudflared
#    Linux: 见 deploy/tunnel-quick.sh 里的下载地址

# 2) 授权
cloudflared tunnel login

# 3) 建隧道（会生成 <UUID>.json 凭据）
cloudflared tunnel create studio

# 4) 配置：把 deploy/cloudflared.yml 拷到 /etc/cloudflared/config.yml，
#    把 <TUNNEL-UUID> 换成上一步的 UUID

# 5) 绑域名
cloudflared tunnel route dns studio studio.yourdomain.com

# 6) 装成系统服务（开机自启、断线重连）
sudo cloudflared service install
systemctl status cloudflared
```

**同时要把本地服务改成只监听 127.0.0.1**，别让局域网里其他人绕过隧道直连：

```bash
# tool/serve.sh 里加
export BIND=127.0.0.1
```

### 上线后必须改的配置

```sql
-- 有了 HTTPS，Cookie 才能加 Secure 标记
UPDATE app_config SET value='1' WHERE key='cookie_secure';
```

---

## 3. 方案 B：Tunnel + OCI（推荐给大陆门店）

店里电脑关机后老板还想看账？那就把服务放 OCI，隧道只当备用通道。

```
手机/店内浏览器 ──▶ Cloudflare（CDN + Access）
                        │ 隧道
                        ▼
                  OCI 上的 Dart 服务
                        │
                     SQLite
```

**为什么这样比纯 OCI 好**：

- 隐藏源站 IP，防扫描
- 免费 DDoS 防护
- 多一层 Access 身份验证
- 证书由 Cloudflare 管，源站不用配 HTTPS

**为什么大陆访问可能不如直连**：Cloudflare 免费版的大陆流量常被调度到美国/新加坡节点，实测 150~300ms，偶有丢包。OCI 东京直连 60~120ms 更稳。

**建议**：两条都留着。平时用 `oci.yourdomain.com` 直连，Cloudflare 那条当备用；或者反过来，用 Cloudflare 做主力、直连做应急。客户端反正只是浏览器，改个网址而已。

---

## 4. 加一层 Access（强烈建议）

即使我们已经有登录，**Access 仍然值得加**，因为：

- 挡掉所有扫描器和撞库，登录接口根本不暴露给公众
- 限制"只有这几个手机号/邮箱能进"，多一层保险
- 免费额度 50 个用户，够用

配置（Cloudflare 控制台）：

1. Zero Trust → Access → Applications → Add an application → Self-hosted
2. 域名填 `studio.yourdomain.com`
3. Policy 选 **Allow**，条件用 **Emails** 列出允许的人
4. 登录方式选 One-time PIN（邮箱验证码，不用装任何 App）

之后访问会先要求输入邮箱 → 收到验证码 → 才看到我们的登录页。**两层密码**。

---

## 5. 注意：客户端 IP 变了

走 Cloudflare / 反代之后，`$_SERVER['REMOTE_ADDR']` 这类信息变成 Cloudflare 的 IP。

我们已经在 `app_session.ip` 里优先记录 `X-Forwarded-For`，所以审计日志仍然能看到真实来源。**但不要用 IP 做白名单**，否则 Cloudflare 换节点就会把自己锁在门外。

---

## 6. 三种部署形态对比

| | 纯本地 | Tunnel + 店内电脑 | OCI（+ 可选 Cloudflare） |
|---|---|---|---|
| 成本 | 0 | 0 + 域名 30/年 | 0 + 域名 30/年 |
| 手机在外看账 | ❌ | ✅（电脑要开着） | ✅ 7×24 |
| 大陆访问延迟 | <1ms（局域网） | 150~300ms | 60~120ms（东京） |
| 电脑/主机坏了 | ⚠️ 停业 | ⚠️ 停业 | ✅ 不受影响 |
| 断网 | ✅ 局域网可用 | ❌ | ❌ |
| 暴露端口 | 无 | **无**（隧道主动出连） | 需开 80/443 |
| 维护成本 | 0 | 低 | 中（SSH、备份） |

**我的建议**：

- 现在想先跑起来、给老板看看 → **Tunnel 快速隧道**（今天就能用）
- 正式开门营业、要 7×24 稳定 → **OCI 东京**，Cloudflare 加一层 Access 和备用隧道
- 店里断网也要能开单 → 本地和内网各跑一份，见 [04-架构与部署.md](04-架构与部署.md)

---

## 7. 常见坑

**Q: 隧道起来了但页面 502**
本地服务没启动，或端口不对。先 `curl http://127.0.0.1:8080/login` 确认本地通。

**Q: 登录后立刻掉线**
`cookie_secure=1` 但实际是 http 访问。走 Tunnel/HTTPS 时才设 1。

**Q: 表单提交后什么都没发生**
确认隧道没做缓存。Caddyfile/Cloudflare 都别对 POST 开缓存。

**Q: trycloudflare 地址打不开**
快速隧道对某些网络不稳定，属于正常。正式用命名隧道。
