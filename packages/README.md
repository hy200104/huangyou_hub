# 代码包结构

```
packages/
  domain/         业务规则，纯 Dart，零依赖
  data_local/     SQLite 实现，直接吃 docs/schema.sql
  server/         本地 Web 服务（shelf），服务端渲染 HTML
```

## 为什么这样分

```
domain       ← 规则：金额怎么换算次数、核销怎么扣、定金几天内可退
data_local   ← 存储：把规则跑出的结果落到 SQLite
server       ← 界面：HTTP + 服务端渲染 HTML，浏览器打开即用
（将来）
data_remote  ← 存储：同样的接口，落到腾讯文档 / 云端
```

**UI 永远只调 `StudioRepository` 的接口**，所以「本地 → 云端」只换一个实现，界面零改动。

## 跑起来

```bash
./tool/serve.sh     # 浏览器打开 http://localhost:8080
./tool/test.sh      # 全部测试
```

输出：

```
Dart: Dart SDK version: 3.14.0 (stable)
───── packages/domain ─────
No issues found!
00:00 +53: All tests passed!
───── packages/data_local ─────
No issues found!
00:00 +13: All tests passed!
```

首次运行需要 `dart pub get`，脚本自动处理。Dart SDK 装在 `studio-app/.toolchain/`，
`HOME` 和 `PUB_CACHE` 都指向工作区内（沙箱里系统目录不可写）。

## domain 里有什么

| 文件 | 内容 | 关键规则 |
|---|---|---|
| `recharge.dart` | `RechargePlan` / `RechargeMath` | 金额÷次数 = 单价（四舍五入），有效期 +12 个月（自动处理月末） |
| `times_batch.dart` | `TimesBatch` | 批次模型、先到期先用、储值负债计算 |
| `settle.dart` | `SettlementEngine` | 核销扣次、次数+现金补差、金额勾稽校验 |
| `deposit.dart` | `DepositPolicy` | 定金退款：拍摄日前 7 天（含当天），无手续费 |
| `pay_channel.dart` | `PayChannel` | 5 种外部收款通道 |
| `repository.dart` | `StudioRepository` | 存储抽象接口（桌面/云端共用） |
| `errors.dart` | `DomainException` | 业务错误码 + 中文提示 |

## 三条不能破的规则（代码里已固化）

**1. 金额一律整数「分」**
所有 `*Cents` 字段都是 int。`RechargeMath.unitValueCents(100000, 3)` → `33333`。

**2. 单价在充值那一刻算好，永不重算**
```
批次 A：2025-03 充 2000 得 10 次 → 单价 200 元
批次 B：2025-09 充 1800 得 10 次 → 单价 180 元
```
档次调价后，A 的收入口径不能跟着变。

**3. 核销先扣最早到期的批次**
`TimesBatch.sortForConsumption()` 按 `expiryDate` 升序，客人不吃亏。

## 关键设计点

### 时间注入

`LocalRepository` 接受 `clock` 参数：

```dart
LocalRepository(db, clock: () => DateTime(2025, 3, 1, 10))
```

不注入时用系统时钟。测试借此验证「定金第 7 天能退、第 8 天不能」这类时间敏感规则，
不依赖跑测试当天的真实日期。

### 日期只比日期

到期日、退款截止日都用「只到天」的 `DateTime`（时分秒为 0）。
数据库存 `YYYY-MM-DD`，内存对象也是零点，两边比较不会差一天。

### 事务边界

核销的全部写入在一个 `BEGIN IMMEDIATE ... COMMIT` 里：
扣批次 → 写 `card_txn` → 写 `settlement` → 写 `payment_record` → 改预约状态。
任何一步抛异常就 `ROLLBACK`。

测试 `次数不够 → 抛异常且不写任何数据` 验证了这条：
数据库里 settlement 行数不变，卡内次数也没被扣。

### 批次以数据库为准

`LocalRepository.settle()` 会**忽略**调用方传进来的 `batches`，改为从数据库读。
避免界面缓存了过期数据导致扣错。

## 待补

- `expire` 定时任务（每日把过期批次置为 expired）
- 交接班 / 日结锁定
- xlsx 导出
- 腾讯文档同步（等 spike 结论）
