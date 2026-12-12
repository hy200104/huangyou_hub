# 尘光映画 · 摄影预约与会员管理系统

单店摄影工作室的在线预约、会员次卡与双轨记账系统：Dart 后端 + React 前端，一个进程、一个 SQLite 文件，浏览器即可使用。

**版本**：v1.2.1 ｜ **线上地址**：<https://huangyou.win> ｜ **许可证**：[MIT](LICENSE)

## 项目简介

摄影工作室的日常经营横跨三件互相关联的事：**卖时间**（影棚时段、正片档期、展会拍摄）、**卖次数**（会员充值次卡）、**记账**（定金、收款、退款、日结）。用纸质本或表格管理时，这三件事的口径经常对不上：充值的钱被当成收入、定金退了但日结没减、次卡扣了但批次没动。

本项目把它们放进同一个服务进程和同一个数据库里，用代码固化业务规则：

- **充值与定金不是收入**，只有核销那一刻才确认营业收入，因此系统同时输出「现金流」和「营业收入」两个口径。
- **定金规则写死在代码里**：拍摄日前第 7 天（含当天）取消全额退，不做人工判断。
- **次卡按批次管理**：核销先扣最早到期批次，有效期 12 个月，过期作废。
- **三条业务线独立核算**：影棚次卡 / 正片 / 展会各自记账，互不干扰。

面向两类使用者：顾客用浏览器自助预约、查订单；店家在后台开单、收款、核销、看日结。

## 界面预览

| 顾客端 · 场照多天预约 | 后台 · 数据看板 |
|---|---|
| ![场照多天预约](docs/screenshots/03-event-multiday.png) | ![数据看板](docs/screenshots/06-admin-dashboard.png) |

| 顾客端 · 首页 | 后台 · 操作日志 |
|---|---|
| ![首页](docs/screenshots/01-home.png) | ![操作日志](docs/screenshots/08-admin-audit.png) |

其余截图见 [docs/screenshots/](docs/screenshots/)：影棚列表、会员充值、我的订单、展会与时段管理、用户管理、日结。

## 功能特性

### 顾客端

| 功能 | 说明 |
|---|---|
| 影棚预约 | 按日期条选天、按时段选档，每档 2 小时；下单需填联系人与手机号 |
| 正片预约 | 按服务类型、日期、起止时间下单，可选服装、参考样片 |
| 展会拍摄预约 | 支持多天展会：日期条切换每天时段，可按天多选一次下单，**每一天分别填写角色** |
| 会员充值 | 选择充值套餐自助下单，扫码付款后自动到账 |
| 我的预约/订单 | 手机号 + 4 位取件码查询全部单据（预约、正片、场照、充值记录） |
| 人机验证 | 全站强制 Turnstile 验证，通过后 12 小时内不再打扰 |
| 隐私与条款 | `/privacy` 提供隐私政策与免责条款 |

### 管理后台

| 功能 | 说明 |
|---|---|
| 仪表盘 | 今日收入、待办红点、日结入口 |
| 待办中心 | 待确认、待收款、待退款的单据汇总 |
| 影棚管理 | 影棚增删改、封面图上传、单价与容量配置 |
| 正片/场照管理 | 展会按天排时段、一键套用到其他天；订单按状态收敛操作按钮（待确认 / 已确认 / 已完成） |
| 会员管理 | 会员列表、明细、冻结、次数调整 |
| 充值套餐与活动 | 套餐档位、促销活动配置 |
| 用户管理 | 用户列表含**注册通道/会员身份**（场照/正片、预约影棚、未知） |
| 日结 | 按本地时区切分，现金流与营业收入分开出数 |
| 操作日志 | 对象与详情统一中文描述（如「将预约订单状态从「待确认」改为「已确认」」），登录日志记录设备名、操作系统、机型 |
| 系统配置 | 店铺信息、支付、人机验证、会话策略等 |

### 系统能力

- **服务端强校验**：所有规则以后端为准，前端提示只是体验层。
- **全站闸门**：未通过人机验证时，页面只返回验证页，业务 API 统一返回 `401` JSON，直填 URL 或直接调接口都绕不过。
- **AOT 单文件部署**：`dart compile exe` 产物约 10 MB，无需在服务器安装运行时。
- **数据库自动迁移**：启动时按 `docs/migrations/*.sql` 顺序执行，已执行记录在 `schema_migration` 表。

## 技术栈与架构

| 层 | 选型 |
|---|---|
| 语言 | Dart 3（SDK 约束 `^3.0.0`） |
| HTTP | `shelf` + `shelf_router` + `shelf_static` |
| 数据库 | SQLite（`sqlite3` 包，同步 API） |
| 加密 | `crypto`（PBKDF2-SHA256）、`pointycastle`、`qr` |
| 前端 | React 18 + TypeScript 5 + `react-router-dom` 6 + `lucide-react` |
| 前端构建 | esbuild（`webapp/scripts/build.cjs`，无 Vite/Webpack） |
| 部署 | systemd + Cloudflare Tunnel + Cloudflare 边缘证书 |

```
┌───────────────────────────────────────────────┐
│ 浏览器（React SPA）                            │
│   顾客端 /admin 之外的全部页面                  │
│   后台 /admin/*                                │
└──────────────┬────────────────────────────────┘
               │ HTTPS（Cloudflare 隧道 → 127.0.0.1:8080）
               ▼
┌───────────────────────────────────────────────┐
│ studio-server（Dart AOT 单文件进程）           │
│  ├─ src/app.dart        外壳：闸门 → 鉴权 → 路由│
│  ├─ modules/api/*       JSON API（/api/v1/*）  │
│  ├─ src/db.dart         建表 + 迁移 + 配置      │
│  └─ package:studio_domain / data_local         │
└──────────────┬────────────────────────────────┘
               ▼
        SQLite（studio.db）
```

- 后端同时承担 API 与静态资源托管：`STUDIO_WEBAPP_DIR` 指向构建产物目录，非 API 路径回落到 SPA 的 `index.html`。
- 业务规则放在 `packages/domain`（纯函数），SQLite 读写在 `packages/data_local`，两者均可独立测试。

## 目录结构

```
studio-app/
├── packages/
│   ├── domain/          业务规则（定金、充值换算、核销扣次）
│   ├── data_local/      SQLite 读写与仓储实现
│   └── server/          HTTP 服务（bin/server.dart 为入口）
│       ├── bin/
│       ├── lib/src/         外壳、鉴权、数据库、日志、闸门
│       ├── lib/modules/     模块：api / intake / pay / webapp
│       └── test/            32 个测试文件
├── webapp/              React + TypeScript 前端
│   ├── src/pages/       顾客端页面
│   ├── src/pages/admin/ 后台页面
│   ├── src/services/    API 适配层（backend.ts）
│   ├── scripts/         构建、预览、冒烟与检查脚本
│   └── dist/            构建产物（部署时上传）
├── docs/
│   ├── 01~14 设计文档、PAYMENT.md、REDEPLOY.md、TURNSTILE.md
│   ├── schema.sql       基线表结构
│   └── migrations/      增量迁移（001 起，按序自动执行）
├── deploy/              install.sh、studio.service、cloudflared、运维脚本
├── tool/                serve.sh、test.sh、deploy.sh
├── tests/               smoke_test.py（Python 冒烟）
└── scripts/             字体与图标生成辅助脚本
```

## 安装

### 本地运行所需

| 依赖 | 说明 |
|---|---|
| Dart SDK | 工作区内置 `.toolchain/dart-sdk`，`tool/serve.sh` 与 `tool/test.sh` 会自动使用它 |
| Node.js | 仅在构建前端时需要 |
| SQLite | 无需单独安装，由 `sqlite3` 包直连数据库文件 |

若 `.toolchain` 不存在，可重新下载（macOS 示例）：

```bash
mkdir -p .toolchain && cd .toolchain
curl -L -o dart.zip https://storage.googleapis.com/dart-archive/channels/stable/release/latest/sdk/dartsdk-macos-$(uname -m | sed 's/x86_64/x64/')-release.zip
unzip -q dart.zip && rm dart.zip
```

### 拉取依赖

```bash
# 后端
cd packages/server && dart pub get

# 前端
cd webapp && npm install   # 或 pnpm install
```

## 快速开始

```bash
./tool/serve.sh
```

启动后终端会打印监听地址、局域网地址、数据库路径与生效时区：

```
影棚营业系统已启动
  监听：  0.0.0.0:8080
  本机：  http://localhost:8080
  数据库：/path/to/studio-app/data/studio.db
  时区：  CST (UTC+08:00) —— 日结按这个时区切分
```

首次访问会自动建库、灌入示例数据，并要求**先设置管理员密码**；不设密码系统不放行任何后台页面。之后会话有效期默认 12 小时。

### 构建并接入前端

```bash
cd webapp
npm run build      # 输出到 webapp/dist
```

后端通过 `STUDIO_WEBAPP_DIR` 找到构建产物目录，未设置时默认 `/opt/studio/webapp`。

## 使用示例

### 健康检查与公开配置

```bash
curl http://localhost:8080/api/v1/health
curl http://localhost:8080/api/v1/public/config
curl http://localhost:8080/api/v1/public/studios
```

### 登录后台

```bash
# 首次初始化（无账号时设置老板密码）
curl -X POST http://localhost:8080/api/v1/login \
  -d "password=你的密码&password2=你的密码"

# 白名单账号登录
curl -X POST http://localhost:8080/api/v1/login \
  -d "loginName=账号&password=密码"
```

登录成功后返回 `Set-Cookie: studio_sid=...`，后续管理接口带上该 Cookie。

### 顾客自助查询

```bash
curl -X POST http://localhost:8080/api/v1/orders/lookup \
  -d "phone=13800000000&pin=1234"
```

返回该手机号下的影棚预约、正片、场照与充值记录。

### 场照多天预约

```bash
curl -X POST http://localhost:8080/api/v1/track2/event-orders \
  -d 'customerName=张三' -d 'phone=13800000000' -d 'cosName=CN' \
  -d 'items=[{"slotId":"s1","series":"雷神","shots":2},{"slotId":"s2","series":"钟离","shots":1}]'
```

`items` 中每一项对应一天的一个时段；`series`（角色）逐天必填，`shots` 取值 1–99 的整数，缺省 4。

## 配置说明

### 环境变量

| 变量 | 默认值 | 说明 |
|---|---|---|
| `PORT` | `8080` | 监听端口 |
| `BIND` | 全部 IPv4 | 设为 `127.0.0.1` 时只监听本机，由反向代理/隧道对外 |
| `STUDIO_DB` | 内存库 | SQLite 文件路径；不设置则重启即清空 |
| `STUDIO_DOCS_DIR` | `docs` | 迁移脚本目录，启动时按序执行 `migrations/*.sql` |
| `STUDIO_WEBAPP_DIR` | `/opt/studio/webapp` | 前端构建产物目录 |
| `STUDIO_UPLOAD_DIR` | 待补充 | 上传文件（影棚封面、收款码）存放目录 |
| `STUDIO_LEGACY_UI` | `0` | 设为 `1` 时禁用 SPA，回落到服务端渲染页面 |
| `STUDIO_SECRET_KEY` / `STUDIO_SECRET_KEY_FILE` | 待补充 | 敏感配置（如支付密钥）加密存储所用密钥 |

### 数据库配置项（`config` 表）

| 键 | 说明 |
|---|---|
| `shop_name`、`shop_phone`、`shop_address`、`shop_lat`、`shop_lng` | 店铺信息，用于页面页脚与联系入口 |
| `photo_service_name`、`photo_price_cents` | 正片服务名称与参考单价 |
| `pay_notice` | 收款页提示文案 |
| `session_hours` | 后台会话有效期（小时），默认 12 |
| `cookie_secure` | `1` 时 Cookie 带 `Secure`（要求 HTTPS） |
| `cors_origin` | 允许跨域调用 API 的来源 |
| `turnstile_enabled` | `1` 开启全站人机验证 |
| `turnstile_site_key`、`turnstile_secret` | Cloudflare Turnstile 密钥；任一为空时不启用闸门 |
| `gate_pass_hours` | 验证通过票据有效期（小时），默认 12 |
| `upload_dir` | 上传目录（与 `STUDIO_UPLOAD_DIR` 对应） |

支付相关的配置与回调说明见 [docs/PAYMENT.md](docs/PAYMENT.md)，人机验证见 [docs/TURNSTILE.md](docs/TURNSTILE.md)。

## API 说明

所有接口以 `/api/v1` 为前缀，返回统一 JSON 结构：成功 `{"ok":true,"data":...}`，失败 `{"ok":false,"error":{"code":"...","message":"..."}}`。

| 分类 | 代表接口 | 鉴权 |
|---|---|---|
| 健康与闸门 | `GET /health`、`GET /gate/status`、`POST /gate/verify` | 公开 |
| 公开数据 | `GET /public/config`、`GET /public/studios`、`GET /public/recharge` | 公开（受闸门约束） |
| 顾客下单 | `POST /track2/photo-orders`、`POST /track2/event-orders`、`POST /bookings` | 公开 |
| 顾客查询 | `POST /orders/lookup`（手机号 + 取件码） | 公开 |
| 会员 | `POST /member/login`、`GET /member/me`、`GET /member/bookings` | 会员会话 |
| 员工登录 | `POST /login`、`POST /logout`、`GET /me` | — |
| 后台业务 | `/bookings`、`/studios`、`/members`、`/admin/events`、`/admin/recharges`、`/admin/config`、`/admin/audit`、`/admin/dayclose`、`/admin/todos` | 员工会话 |
| 收款 | `POST /track2/photo-orders/<id>/collect`、`POST /track2/event-orders/<id>/collect` | 员工会话 |

未登录访问受保护接口返回 `401`；未通过人机验证访问任何业务接口返回 `401` 且 `error.code = gate_required`。

## 开发与测试

### 后端

```bash
./tool/test.sh          # 依次跑 packages/domain、data_local、server 的 analyze + test
cd packages/server && dart test           # 单跑服务端
cd packages/server && dart test test/xxx_test.dart   # 跑单个文件
dart analyze            # 静态检查
```

服务端目前有 32 个测试文件，覆盖业务规则、鉴权、闸门、双轨记账、多天场照、日志中文描述等场景。

### 前端

```bash
cd webapp
npm run typecheck       # tsc --noEmit
npm run build           # esbuild 打包到 dist
npm run dev             # 监听模式
```

`webapp/scripts/` 下另有若干基于 jsdom 的检查脚本（`mobile-check.cjs`、`event-form-check.cjs`、`admin-route-check.mjs` 等），用于在无浏览器环境下验证页面渲染与交互。

### 数据库迁移

新增迁移文件放在 `docs/migrations/`，命名保持 `NNN_描述.sql` 递增；服务启动时自动执行未应用的文件，记录写入 `schema_migration` 表。已上线的迁移不要改动内容。

## 部署

```bash
./tool/deploy.sh ubuntu@<服务器IP> --key ~/.ssh/id_ed25519
```

脚本会在服务器上执行 `deploy/install.sh`：安装系统依赖（含 `libsqlite3`）、`dart compile exe` 编译 AOT 单文件、写入 `/etc/systemd/system/studio.service`、建库并启动。

线上形态（详见 [deploy/DEPLOYED.md](deploy/DEPLOYED.md)）：

| 项 | 值 |
|---|---|
| 进程 | `studio.service`（systemd，开机自启，`Restart=always`） |
| 监听 | `127.0.0.1:8080`（仅本机，外网走隧道） |
| 数据库 | `/var/lib/studio/studio.db` |
| 程序 | `/opt/studio/studio-server`（AOT 单文件） |
| 外网入口 | Cloudflare Tunnel + 边缘证书，域名见部署记录 |
| 时区 | 服务内固定 `TZ=Asia/Shanghai`，日结按此时区切分 |

迁移到新服务器的方法见 [docs/REDEPLOY.md](docs/REDEPLOY.md)。

## 项目结构补充：截图与文档

| 位置 | 内容 |
|---|---|
| [docs/screenshots/](docs/screenshots/) | 顾客端与后台界面截图（1440×1000，2 倍图） |
| [docs/PAYMENT.md](docs/PAYMENT.md) | 支付接入与退款口径 |
| [docs/TURNSTILE.md](docs/TURNSTILE.md) | 人机验证配置与排障 |
| [docs/REDEPLOY.md](docs/REDEPLOY.md) | 迁移到新服务器的完整步骤 |
| [deploy/DEPLOYED.md](deploy/DEPLOYED.md) | 当前线上实例形态记录 |

## 常见问题

**Q：为什么日结金额和微信收款对不上？**
现金流与营业收入是两个口径：充值进的是预收次数，定金进的是预收负债，只有核销才确认收入。两表都能看，但要按同一口径比较。

**Q：手机能直接用吗？**
能。手机浏览器访问同一地址即可，系统没有独立 App。

**Q：打开页面只有「人机验证」？**
站点开启了全站闸门（`turnstile_enabled=1`），通过验证后 12 小时内不再打扰。若 Turnstile 不可达导致进不去，可把该配置置 `0` 临时关闭闸门。

**Q：换服务器要不要改域名解析？**
不需要。DNS 指向 Cloudflare 隧道 UUID，切换服务器只需在新机器上安装隧道服务。

**Q：老订单没有角色/设备信息怎么显示？**
迁移会按已有单据回填；无法判断的一律显示「未知」，不会报错。

## 贡献指南

待补充（当前仓库无 `CONTRIBUTING.md`，尚未约定分支策略、提交信息规范与评审流程）。

## 许可证

[MIT](LICENSE) © 2026 尘光映画摄影工作室

可自由使用、修改、分发与商用，保留版权声明与许可声明即可。
