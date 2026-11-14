"""
腾讯文档能否当后端的实测脚本（Spike）

用法：
  export TDOC_CLIENT_ID=xxx
  export TDOC_CLIENT_SECRET=yyy
  export TDOC_FILE_ID=300000000$AAAAAAAAA
  export TDOC_SHEET_ID=at5j8y          # 一个闲置的子表，脚本会写测试数据进去
  python3 spike/verify.py

  # 或者
  python3 spike/verify.py --client-id x --client-secret y --file-id f --sheet-id s

脚本做 6 项实测，最后给出「能不能用」的结论 + 每一项的判定依据。
测试数据会尽量删除，删不掉的无害（用固定前缀 spike_ 标记，可手动清理）。
"""

import argparse
import json
import os
import statistics
import sys
import threading
import time
import uuid

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tdoc_client import TdocClient, TdocError, number, text  # noqa: E402

PREFIX = "spike_"


def fmt_ms(x):
    return f"{x * 1000:.0f}ms"


def check(name, fn):
    """跑一项检查，异常不中断整体测试"""
    print(f"\n{'─' * 64}\n▶ {name}\n{'─' * 64}")
    try:
        return fn()
    except TdocError as e:
        print(f"  ❌ 失败：{e}")
        return None
    except Exception as e:  # noqa: BLE001
        print(f"  ❌ 异常：{type(e).__name__}: {e}")
        return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--client-id", default=os.getenv("TDOC_CLIENT_ID", ""))
    ap.add_argument("--client-secret", default=os.getenv("TDOC_CLIENT_SECRET", ""))
    ap.add_argument("--file-id", default=os.getenv("TDOC_FILE_ID", ""))
    ap.add_argument("--sheet-id", default=os.getenv("TDOC_SHEET_ID", ""))
    a = ap.parse_args()

    missing = [k for k, v in {
        "client_id": a.client_id, "client_secret": a.client_secret,
        "file_id": a.file_id, "sheet_id": a.sheet_id,
    }.items() if not v]
    if missing:
        print(f"缺少参数：{', '.join(missing)}")
        print(__doc__)
        return 2

    c = TdocClient(a.client_id, a.client_secret)
    F, S = a.file_id, a.sheet_id
    verdicts = {}
    created_ids = []

    # ---------- 1. 授权 ----------
    def t_auth():
        t0 = time.time()
        d = c.fetch_app_account_token()
        dt = time.time() - t0
        if not d.get("access_token"):
            print(f"  ❌ 没拿到 access_token，返回内容：{json.dumps(d, ensure_ascii=False)[:400]}")
            print("     常见原因：应用未通过审核 / client_id 或 secret 错误 / 未申请 scope")
            raise TdocError("token 缺失")
        exp = int(d.get("expires_in") or 0)
        print(f"  ✅ 拿到 access_token（{dt * 1000:.0f}ms）")
        print(f"     expires_in = {exp}s（≈{exp / 3600:.1f} 小时）")
        print(f"     scope = {d.get('scope')}")
        print(f"     refresh_token 有效期 1 年（文档口径）")
        verdicts["auth"] = True
        return d
    check("① 授权是否走得通（不需要公网 https 回调）", t_auth)

    # ---------- 2. 读现有记录 ----------
    def t_read():
        t0 = time.time()
        d = c.get_records(F, S, 0, 10).get("getRecords", {})
        dt = time.time() - t0
        print(f"  ✅ 读取成功（{dt * 1000:.0f}ms），total={d.get('total')}，"
              f"本次 {len(d.get('records') or [])} 条")
        if d.get("records"):
            k = list(d["records"][0].get("values", {}).keys())
            print(f"     字段名：{k}")
            print(f"     ⚠️ 上面的字段名要和下面的写入保持一致")
        verdicts["read"] = True
    check("② 读取是否正常", t_read)

    # ---------- 3. 单条写入延迟 ----------
    def t_single():
        lat = []
        for _ in range(8):
            t0 = time.time()
            r = c.add_records(F, S, [{"name": text(PREFIX + "single"), "n": number(1)}])
            lat.append(time.time() - t0)
            for rec in (r.get("addRecords", {}).get("records") or []):
                if rec.get("recordID"):
                    created_ids.append(rec["recordID"])
            time.sleep(0.15)
        p50, p95 = statistics.median(lat), sorted(lat)[int(len(lat) * 0.95) - 1]
        print(f"  单条写入 8 次：中位数 {fmt_ms(p50)}，P95 {fmt_ms(p95)}，"
              f"最慢 {fmt_ms(max(lat))}")
        ok = p95 < 1.5
        verdicts["latency"] = ok
        print(f"  {'✅' if ok else '⚠️'} 判定（P95 < 1.5s）：{'可用' if ok else '偏慢，前台会卡'}")
    check("③ 单条写入延迟（决定前台点一下要等多久）", t_single)

    # ---------- 4. 批量写入上限 ----------
    def t_batch():
        max_ok = 0
        for n in (10, 50, 100, 200, 500):
            rows = [{"name": text(f"{PREFIX}batch{n}"), "n": number(i)} for i in range(n)]
            t0 = time.time()
            try:
                r = c.add_records(F, S, rows)
                dt = time.time() - t0
                got = len((r.get("addRecords", {}).get("records") or []))
                for rec in (r.get("addRecords", {}).get("records") or []):
                    if rec.get("recordID"):
                        created_ids.append(rec["recordID"])
                print(f"  批量 {n:>3} 条：✅ 成功 {got} 条，耗时 {dt * 1000:.0f}ms")
                max_ok = n
            except TdocError as e:
                print(f"  批量 {n:>3} 条：❌ {str(e)[:120]}")
                break
            time.sleep(0.2)
        verdicts["batch"] = max_ok
        print(f"  {'✅' if max_ok >= 50 else '⚠️'} 一次最多可写 {max_ok} 条")
    check("④ 批量写入上限（决定一次业务能否原子写完）", t_batch)

    # ---------- 5. 查询分页上限 ----------
    def t_page():
        best = 0
        for lim in (100, 200, 500, 1000):
            try:
                d = c.get_records(F, S, 0, lim).get("getRecords", {})
                got = len(d.get("records") or [])
                print(f"  limit={lim:<5} → 实际返回 {got} 条")
                best = max(best, got)
            except TdocError as e:
                print(f"  limit={lim:<5} → ❌ {str(e)[:100]}")
                break
        verdicts["page"] = best
        print(f"  单页最大约 {best} 条（回放全量时的翻页成本 = 总量 / {max(best, 1)}）")
    check("⑤ 单页查询上限（决定历史数据翻页成本）", t_page)

    # ---------- 6. 并发写入是否丢数据 ----------
    def t_concurrent():
        N, res, errs = 10, [], []
        ids = {}

        def worker(i):
            try:
                r = c.add_records(F, S, [{"name": text(f"{PREFIX}conc{i}"), "n": number(i)}])
                for rec in (r.get("addRecords", {}).get("records") or []):
                    ids[i] = rec.get("recordID")
                res.append(i)
            except Exception as e:  # noqa: BLE001
                errs.append((i, str(e)[:80]))

        ths = [threading.Thread(target=worker, args=(i,)) for i in range(N)]
        t0 = time.time()
        [t.start() for t in ths]
        [t.join() for t in ths]
        dt = time.time() - t0
        created_ids.extend([v for v in ids.values() if v])
        print(f"  10 个并发写入，耗时 {dt * 1000:.0f}ms")
        print(f"  成功 {len(res)} 条，失败 {len(errs)} 条")
        for i, e in errs[:5]:
            print(f"    失败[{i}]: {e}")
        ok = len(res) == N
        verdicts["concurrent"] = ok
        print(f"  {'✅ 全部成功' if ok else '⚠️ 有失败，需要重试队列'}")
    check("⑥ 并发写入是否丢数据", t_concurrent)

    # ---------- 清理 ----------
    print(f"\n{'─' * 64}\n▶ 清理测试数据")
    if created_ids:
        for i in range(0, len(created_ids), 100):
            try:
                c.delete_records(F, S, created_ids[i:i + 100])
                print(f"  已删 {len(created_ids[i:i + 100])} 条")
            except TdocError as e:
                print(f"  删除失败（不影响结论）：{str(e)[:100]}")
    else:
        print("  无数据需清理")

    # ---------- 结论 ----------
    print(f"\n{'═' * 64}\n结论\n{'═' * 64}")
    lat_ok = verdicts.get("latency")
    batch_ok = verdicts.get("batch", 0)
    conc_ok = verdicts.get("concurrent")
    auth_ok = verdicts.get("auth")

    rows = [
        ("授权免回调", "✅" if auth_ok else "❌", "不需要公网 https，本地 App 可用"),
        ("单条延迟 P95<1.5s", "✅" if lat_ok else "⚠️", "前台点一下的等待感"),
        ("批量≥50 条", "✅" if batch_ok >= 50 else "⚠️", f"实测上限 {batch_ok}"),
        ("并发不丢", "✅" if conc_ok else "⚠️", "失败需重试队列兜底"),
        ("单页上限", f"{verdicts.get('page', 0)} 条", "影响历史回放翻页数"),
    ]
    for name, r, note in rows:
        print(f"  {name:<20}{r:<8}{note}")

    hard_pass = auth_ok and lat_ok and batch_ok >= 50
    print()
    if hard_pass and conc_ok:
        print("  ★ 结论：腾讯文档可以承担「事件日志型后端」，可以立项。")
        print("    建议方案 T-lite（本地 SQLite 运算 + 腾讯文档权威事件账本）。")
    elif hard_pass:
        print("  ★ 结论：存储层可用，但并发有失败 —— 必须做重试队列 + 幂等键。")
    else:
        print("  ★ 结论：不建议当主存储，退回「本地 SQLite 主 + 腾讯文档镜像」。")
    print(f"{'═' * 64}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
