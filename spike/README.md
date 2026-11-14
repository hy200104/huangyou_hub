# 腾讯文档后端 · 实测脚本

花 20 分钟跑一遍，就知道这条路通不通。**不用先写业务代码。**

---

## 第 1 步：注册开发者，拿 client_id / client_secret

1. 打开腾讯文档开放合作平台（`docs.qq.com/open`）→ 注册开发者
2. 创建第三方应用
3. 记下 **Client ID** 和 **Client Secret**
4. 申请权限：需要 **`scope.smartsheet`**（在线智能表）和 **`scope.auth.account`**（应用级账号 token）

> 应用审核可能需要时间。如果卡住了告诉我，我们可以先用「在线表格 API」做对比测试。

---

## 第 2 步：建一个测试用智能表格

1. 在腾讯文档里新建一个**智能表格**（不是普通表格）
2. 子表重命名为 `spike`
3. 建两个字段（字段名要一模一样）：
   - `name` —— 文本类型
   - `n` —— 数字类型
4. 从浏览器地址栏复制 **fileID**

地址形如：

```
https://docs.qq.com/smartsheet/AbCdEfGhIjKl?tab=xy12Ab
                                  └── fileID ──┘
```

`sheetID` 不用手工找，脚本里 `list_sheets()` 能列出来（见下一步的辅助命令）。

---

## 第 3 步：跑脚本

```bash
cd studio-app

export TDOC_CLIENT_ID=你的client_id
export TDOC_CLIENT_SECRET=你的client_secret
export TDOC_FILE_ID=你的fileID
export TDOC_SHEET_ID=你的子表ID

python3 spike/verify.py
```

如果不知道 `sheetID`，先跑这个列出所有子表：

```bash
python3 - <<'EOF'
import os, sys, json
sys.path.insert(0, 'spike')
from tdoc_client import TdocClient
c = TdocClient(os.environ['TDOC_CLIENT_ID'], os.environ['TDOC_CLIENT_SECRET'])
c.fetch_app_account_token()
print(json.dumps(c.list_sheets(os.environ['TDOC_FILE_ID']), ensure_ascii=False, indent=2))
EOF
```

---

## 第 4 步：看输出

脚本会做 6 项实测并给结论。正常输出长这样：

```
▶ ① 授权是否走得通（不需要公网 https 回调）
  ✅ 拿到 access_token（420ms）
     expires_in = 259200s（≈72.0 小时）
     scope = scope.file.editable,scope.smartsheet

▶ ③ 单条写入延迟（决定前台点一下要等多久）
  单条写入 8 次：中位数 280ms，P95 410ms，最慢 620ms
  ✅ 判定（P95 < 1.5s）：可用

▶ ④ 批量写入上限（决定一次业务能否原子写完）
  批量  10 条：✅ 成功 10 条，耗时 350ms
  批量  50 条：✅ 成功 50 条，耗时 720ms
  批量 100 条：✅ 成功 100 条，耗时 1300ms
  ✅ 一次最多可写 500 条

▶ ⑥ 并发写入是否丢数据
  10 个并发写入，耗时 980ms
  成功 10 条，失败 0 条
  ✅ 全部成功

══════════════════════════════════════════════════════════════
结论
══════════════════════════════════════════════════════════════
  授权免回调          ✅        不需要公网 https，本地 App 可用
  单条延迟 P95<1.5s   ✅        前台点一下的等待感
  批量≥50 条          ✅        实测上限 500
  并发不丢            ✅        失败需重试队列兜底
  单页上限            200 条    影响历史回放翻页数

  ★ 结论：腾讯文档可以承担「事件日志型后端」，可以立项。
```

---

## 判定规则

| 结果 | 含义 | 下一步 |
|---|---|---|
| ① ✅ + ③ P95<1.5s + ④ ≥50 | 核心路径通 | **立项 T-lite**（3 周） |
| ① ✅ 但 ⑥ 有失败 | 存储可用，并发不稳 | 可做，必须加幂等 + 重试队列 |
| ① ❌ | token 都拿不到 | 放弃，退回单机版 + 每日镜像 |
| ③ 太慢（P95>2s） | 前台会卡 | 放弃，或改成纯异步 |

---

## 常见问题

**Q: 报 `ret=xxx` 权限错误**
应用还没通过审核，或没申请 `scope.smartsheet`。

**Q: 报 404 找不到文档**
`fileID` 不对。确认是智能表格（smartsheet）而不是普通表格，且这个文档属于应用级账号能访问的范围。

**Q: 字段名对不上**
字段名必须和表格里完全一致（含大小写）。脚本写的是 `name` 和 `n`。

**Q: 测试数据残留**
脚本会尝试删除，删不掉的在子表里搜 `spike_` 手动清。

---

## 安全提醒

`client_secret` 等同于你账号的密码。**不要提交到 git、不要发群里。** 用环境变量传，别写进代码。
