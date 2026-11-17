# 重新部署（换服务器 / 服务器被回收）

服务器没了不用慌：**代码全在 GitHub，数据本来也已清空，只差重新装一遍 + 重填几个配置**。

## 准备

| 需要什么 | 说明 |
|---|---|
| 一台 Linux 服务器 | Ubuntu 22.04 / 24.04，root 或 sudo 权限 |
| SSH 能连上 | `ssh root@新IP` 能进去 |
| Cloudflare 隧道 token | Zero Trust → Networks → Tunnels → 现有 `studio` 隧道 → 复制安装命令里的 token |
| 收款码图片 | 微信/支付宝收款码（旧图在旧机器上，已丢失，需重新上传） |

服务器要求：1 核 1G 起，**磁盘至少 8G**（编译要装 Dart SDK，约 1G），能访问外网。

## 一、部署代码（在本机执行）

```bash
cd studio-app
./tool/deploy.sh root@新服务器IP
```

脚本会自动：上传代码 → 装 Dart SDK → 编译单文件二进制 → 建 systemd 服务
`studio` → 建数据库 → 灌种子数据 → 装 cron（每日备份 + 健康自检）。

验证：

```bash
ssh root@新IP 'systemctl is-active studio && curl -s http://127.0.0.1:8080/api/v1/health'
```

## 二、接回 Cloudflare 隧道（在服务器上执行）

```bash
# 1. 装 cloudflared
curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg | \
  tee /usr/share/keyrings/cloudflare-main.gpg >/dev/null
echo "deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main" \
  > /etc/apt/sources.list.d/cloudflared.list
apt-get update -qq && apt-get install -y cloudflared

# 2. 用隧道 token 装成服务（token 从 CF 后台复制，不是 API token）
cloudflared service install <隧道TOKEN>

# 3. 确认
systemctl is-active cloudflared
```

隧道配置里要包含 `huangyou.win` 和 `www.huangyou.win` 两个 hostname → `http://127.0.0.1:8080`。

## 三、恢复业务配置

新库只有种子数据（A/B 棚 ¥150、体验卡等）。真实配置执行：

```bash
./deploy/recover-config.sh https://huangyou.win
```

会依次设置：影棚名称与价格、充值套餐、正片价、门店地址、Turnstile 密钥。

**还需要人工做的两件事**（脚本做不了）：

1. **设置管理员密码**：浏览器打开 `https://huangyou.win/admin`
   → 账号 `1262617579` → 首次登录会让你设密码
2. **上传收款码**：后台 → 系统设置 → 微信/支付宝收款码

## 四、验收清单

```bash
curl -s https://huangyou.win/api/v1/health          # 应返回 ok
```

浏览器逐项点一遍：

- [ ] 首页能打开，门店地址显示
- [ ] 摄影棚预约 → 选棚 → 选日期时段 → 下单
- [ ] 会员充值 → 套餐显示正确
- [ ] 后台能登录，日结对账能打开
- [ ] 正片预约 → 填 QQ 必填 → 价格 = ¥80 × 小时
- [ ] 客户登记 `/intake` 能提交，二维码 `/qr.svg` 能出
- [ ] 手机打开布局正常

## 五、数据说明

**旧机器上的数据情况**（回收前已确认）：

| 数据 | 状态 |
|---|---|
| 会员、预约、充值、收款流水、审计日志 | 上线前主动清空过，本来就 0 条 |
| 影棚、套餐、账号、配置 | 需要按第三节重建 |
| 上传的收款码图片 | **已丢失**，需重新上传 |
| 数据库备份 | 在旧机器 `/var/lib/studio/backups`，随机器一起没了 |

## 备份策略（手动）

**不做自动备份**，改为需要时手动拉：

```bash
# 1. 在服务器上生成一份备份
ssh root@171.80.8.181 /usr/local/bin/studio-backup

# 2. 拉到你电脑（backups-local/，已在 .gitignore 里，不会进仓库）
./deploy/pull-backup.sh root@171.80.8.181
```

`pull-backup.sh` 会自动找到服务器上最新那份并下载，本地只保留最近 30 份。

**建议节奏**：每次做完重要操作（批量开卡、活动前、改价前）拉一次。

## 磁盘

| 挂载点 | 设备 | 容量 | 放什么 |
|---|---|---|---|
| `/` | `ubuntu--vg-ubuntu--lv` | 18G | 系统、程序、Dart SDK、数据库 |
| `/data` | `/dev/sdb` | 49G | 数据盘 |
| `/opt/studio/uploads` | `/data/uploads`（bind） | 49G | 上传的图片（影棚封面、收款码） |
| `/var/lib/studio/backups` | `/data/backups`（bind） | 49G | 数据库备份 |

初始化数据盘（新机器首次执行）：

```bash
mkfs.ext4 -F -L data -m 1 /dev/sdb
mkdir -p /data/uploads /data/backups
echo "UUID=$(blkid -s UUID -o value /dev/sdb)  /data  ext4  defaults,nofail,noatime  0  2" >> /etc/fstab
echo "/data/uploads  /opt/studio/uploads  none  bind,nofail  0  0" >> /etc/fstab
echo "/data/backups  /var/lib/studio/backups  none  bind,nofail  0  0" >> /etc/fstab
mount -a && chown -R studio:studio /data/uploads /data/backups
```

用 bind mount 的好处：程序里的路径常量不用改，图片和备份自动落在数据盘上。
