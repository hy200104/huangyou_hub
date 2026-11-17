# 代码审计报告

`代码审计报告-20261117.pdf` —— 10 页，覆盖逻辑错误、业务口径、并发与安全。

## 重新生成

```bash
# 一次性装依赖（纯 Python，无系统库要求）
cd /Users/lvyanlin/Documents/deepseek-harness/default-workspace
python3 -m pip install --target ./.pylib-pdf fpdf2

# 生成
cd studio-app
PYTHONPATH=../.pylib-pdf python3 docs/audit/gen_report.py docs/audit/代码审计报告-20261117.pdf
```

字体用 macOS 自带的 `Arial Unicode.ttf`（换了机器改脚本顶部的 `FONT` 常量）。

## 结论速览

| 级别 | 数量 | 代表问题 |
|---|---|---|
| P0 | 1 | 会员卡核销默认只扣 1 次，与下单冻结的档数不一致（漏钱） |
| P1 | 5 | 已关闭展会可下单、正片不校验日期、下单无限流、支付回调不校验订单状态、登录失败无审计 |
| P2 | 3 | 名额扣减/时段冲突/次数冻结的并发保护不足 |
| P3 | 6 | 死代码、两套结算逻辑、密钥明文、公开路径过宽等 |

探针测试是一次性的，验证完已删除，结论与证据都固化在 PDF 里。
