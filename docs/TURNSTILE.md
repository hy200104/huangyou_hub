# 进站人机验证（Cloudflare Turnstile）

## 现在的位置

**顾客第一次进首页时**验证一次，通过后发一张 12 小时的票据（cookie `gate_pass`），
期间再进站不重复验证。原来放在「会员充值下单」的校验已经撤掉，避免同一件事拦两次。

## 怎么开启（两步，缺一不可）

1. Cloudflare 控制台 → **Turnstile** → Add widget
   * Widget name：随便填，比如 `huangyou`
   * Hostnames：`huangyou.win`（本地调试可加 `localhost`）
   * Widget mode：`Managed`（推荐，自动判断要不要弹）
   * 创建后会得到 **Site Key**（公开）和 **Secret Key**（私密）
2. 后台 → 系统设置 → **人机验证（Cloudflare Turnstile）**
   * Site Key：粘贴公开的 sitekey
   * Secret Key：粘贴私密的 secret
   * 勾选「启用进站验证」
   * 点「保存」

保存后状态标签会从「已关」变成「已开」，这时顾客进首页就会看到验证。

## 开关语义

| 开关 | 密钥 | 实际行为 |
|---|---|---|
| 关 | 有/无 | 不弹验证，任何人直接进站 |
| 开 | 缺任一个 | 不弹验证（否则谁都进不来） |
| 开 | 齐全 | 进首页弹一次，12 小时内免验 |

免验时长可以在设置里改（`gatePassHours`，1–720 小时）。

## 接口

```
GET  /api/v1/gate/status   → {required, passed, siteKey, passHours}
POST /api/v1/gate/verify   → 提交 Turnstile token，通过则下发 gate_pass cookie
```

票据是 `HMAC(secret, 时间桶)` 的片段，不落库。换 secret 会让所有旧票立即失效。

## 安全取舍

Turnstile 校验服务连不上时**按放行处理**：宁可少拦一次机器人，
也不能让所有真实顾客进不了站。这一条和原来的充值校验一致。
