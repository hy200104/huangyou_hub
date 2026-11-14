"""
数据模型冒烟测试 v1.1 —— 纯次卡模型
跑通「办卡(金额→次数) → 预约收定金 → 到店核销(次数+现金补差) → 退定金 → 出报表」，
并断言关键不变量。

运行：python3 tests/smoke_test.py
"""
import os
import sqlite3
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SCHEMA = os.path.join(HERE, "..", "docs", "schema.sql")
DB = "/tmp/studio_smoke.db"

NOW = "2025-03-01 10:00:00"
NOW_DATE = "2025-03-01"

# 充值：充 2000 得 10 次（单价 200 元/次），有效期 1 年
PLAN_PAY, PLAN_TIMES = 200000, 10
UNIT = PLAN_PAY // PLAN_TIMES           # 20000 分 = 200 元/次
EXPIRY = "2026-03-01"

# 预约：拍 800 元的套餐，定金 200
BOOK_START, BOOK_END = "2025-03-05 14:00:00", "2025-03-05 16:00:00"
LIST_AMOUNT, DEPOSIT = 80000, 20000
REFUND_DEADLINE = "2025-02-26"          # 拍摄日 - 7 天

# 核销：用 1 次 + 现金补差
TIMES_USED = 1
TIMES_VALUE = TIMES_USED * UNIT                      # 20000
CASH_PART = LIST_AMOUNT - DEPOSIT - TIMES_VALUE      # 60000 - 20000 = 40000

DB_CONN = None


def new(db, table, **kw):
    db.execute(
        f"INSERT INTO {table}({','.join(kw)}) VALUES({','.join('?' * len(kw))})",
        list(kw.values()),
    )


def times_of(db, member_id):
    return db.execute(
        "SELECT times_balance FROM member_card WHERE member_id=?", (member_id,)
    ).fetchone()[0]


def post_times(db, member_id, change, biz_type, biz_id, value_cents=0,
               batch_id=None, txn_id=None):
    """唯一的次数变动入口：改汇总 + 写流水，同一事务内"""
    db.execute(
        "UPDATE member_card SET times_balance=times_balance+?, version=version+1, "
        "updated_at=? WHERE member_id=?",
        (change, NOW, member_id),
    )
    after = times_of(db, member_id)
    tid = txn_id or f"txn-{biz_id}-{biz_type}"
    new(db, "card_txn", id=tid, member_id=member_id, change_times=change,
        times_after=after, value_cents=value_cents, biz_type=biz_type, biz_id=biz_id,
        batch_id=batch_id, operator_id="s1", created_at=NOW)
    return after, tid


def pay(db, biz_type, biz_id, stage, channel, amount, is_external=1,
        txn_id=None, uid=""):
    new(db, "payment_record", id=f"pay-{biz_id}-{stage}-{channel}{uid}",
        store_id="st1", biz_type=biz_type, biz_id=biz_id, stage=stage, channel=channel,
        amount_cents=amount, is_external=is_external, txn_id=txn_id,
        operator_id="s1", terminal="desk-01", created_at=NOW)


def expect_fail(fn, msg):
    try:
        fn()
    except sqlite3.IntegrityError:
        DB_CONN.rollback()
        return
    raise AssertionError(msg)


def can_refund_deposit(today, shoot_date, days=7, inclusive=True, fee_percent=0,
                       deposit_paid=0):
    """定金退款规则（与 app_config 一一对应）
    today/shoot_date: 'YYYY-MM-DD'
    只比日期字符串，不比 datetime —— 规避时区问题
    返回 (能否退, 应退金额)
    """
    from datetime import date, timedelta
    deadline = (date.fromisoformat(shoot_date) - timedelta(days=days)).isoformat()
    ok = today <= deadline if inclusive else today < deadline
    if not ok:
        return False, 0
    fee = deposit_paid * fee_percent // 100
    return True, deposit_paid - fee


def check_refund_boundary():
    SHOOT = "2025-03-15"          # 拍摄日
    D, P = 7, 20000               # 7 天，定金 200 元
    cases = [
        ("2025-02-20", True,  "提前 23 天"),
        ("2025-03-07", True,  "提前 8 天"),
        ("2025-03-08", True,  "第 7 天当天 —— 含边界，可退"),
        ("2025-03-09", False, "第 8 天 —— 不退"),
        ("2025-03-14", False, "前一天"),
        ("2025-03-15", False, "当天"),
        ("2025-03-16", False, "已过拍摄日"),
    ]
    for today, expect_ok, note in cases:
        ok, refund = can_refund_deposit(today, SHOOT, days=D, inclusive=True,
                                        fee_percent=0, deposit_paid=P)
        assert ok == expect_ok, f"{today} {note}: 期望 {expect_ok} 实际 {ok}"
        if ok:
            assert refund == P, f"无手续费应全额退，实际 {refund}"

    # 反向验证：若配置改成「不含边界」，第 7 天就不能退
    ok, _ = can_refund_deposit("2025-03-08", SHOOT, days=D, inclusive=False,
                               fee_percent=0, deposit_paid=P)
    assert ok is False, "inclusive=False 时第 7 天应不可退"

    print("-" * 62)
    print("定金退款边界（拍摄日 2025-03-15｜7 天｜含边界｜无手续费）：")
    for today, expect_ok, note in cases:
        mark = "✅ 可退 200.00 元" if expect_ok else "❌ 不退"
        print(f"  {today}  {mark:<20}{note}")


def main():
    global DB_CONN
    if os.path.exists(DB):
        os.remove(DB)
    db = DB_CONN = sqlite3.connect(DB)
    db.executescript(open(SCHEMA, encoding="utf-8").read())
    db.execute("PRAGMA foreign_keys=ON")

    # ---------- 基础数据 ----------
    new(db, "store", id="st1", name="光影 Studio", created_at=NOW)
    new(db, "staff", id="s1", store_id="st1", name="小前台", role="clerk", created_at=NOW)
    new(db, "studio", id="room1", store_id="st1", name="A 棚")
    new(db, "service_item", id="sv1", store_id="st1", name="写真套餐",
        pricing_mode="per_package", unit_price_cents=LIST_AMOUNT, times_cost=1,
        duration_min=120)
    new(db, "member", id="m1", store_id="st1", name="张三", phone="13800000001",
        created_at=NOW, updated_at=NOW)
    new(db, "member_card", member_id="m1", times_balance=0, updated_at=NOW)

    # ---------- ① 充值：金额换算成次数 ----------
    new(db, "recharge_plan", id="p1", store_id="st1", name="充2000得10次",
        pay_cents=PLAN_PAY, total_times=PLAN_TIMES, expiry_months=12, created_at=NOW)
    new(db, "recharge_order", id="r1", order_no="R20250301-0001", store_id="st1",
        member_id="m1", plan_id="p1", pay_cents=PLAN_PAY, total_times=PLAN_TIMES,
        unit_value_cents=UNIT, expiry_date=EXPIRY, pay_channel="wechat",
        status="paid", operator_id="s1", created_at=NOW)
    new(db, "times_batch", id="b1", member_id="m1", recharge_order_id="r1",
        total_times=PLAN_TIMES, remaining_times=PLAN_TIMES, unit_value_cents=UNIT,
        expiry_date=EXPIRY, status="active", created_at=NOW)
    post_times(db, "m1", PLAN_TIMES, "recharge", "r1", value_cents=PLAN_PAY, batch_id="b1")
    db.execute("UPDATE member_card SET lifetime_recharge_cents=? WHERE member_id='m1'",
               (PLAN_PAY,))
    pay(db, "recharge", "r1", "prepaid", "wechat", PLAN_PAY)

    assert times_of(db, "m1") == PLAN_TIMES

    # ---------- ② 预约（定尾模式）+ 收定金 ----------
    new(db, "booking", id="bk1", order_no="B20250301-0001", store_id="st1",
        studio_id="room1", member_id="m1", customer_name="张三",
        customer_phone="13800000001", service_item_id="sv1",
        start_at=BOOK_START, end_at=BOOK_END, settle_mode="deposit_balance",
        list_amount_cents=LIST_AMOUNT, total_amount_cents=LIST_AMOUNT,
        deposit_required_cents=DEPOSIT, deposit_paid_cents=DEPOSIT,
        deposit_refund_deadline=REFUND_DEADLINE, status="confirmed",
        operator_id="s1", created_at=NOW, updated_at=NOW)
    pay(db, "booking_deposit", "bk1", "deposit", "wechat", DEPOSIT)

    # ---------- ③ 核销：次数 + 现金补差 ----------
    due = LIST_AMOUNT - DEPOSIT                       # 60000
    paid = TIMES_VALUE + CASH_PART                    # 20000 + 40000
    assert due == paid

    new(db, "settlement", id="se1", order_no="S20250301-0001", store_id="st1",
        booking_id="bk1", member_id="m1", customer_name="张三",
        settle_mode="deposit_balance", list_amount_cents=LIST_AMOUNT,
        discount_cents=0, total_amount_cents=LIST_AMOUNT,
        deposit_applied_cents=DEPOSIT, times_used=TIMES_USED,
        times_value_cents=TIMES_VALUE, cash_amount_cents=CASH_PART,
        due_amount_cents=due, paid_amount_cents=paid, status="settled",
        settled_at=NOW, created_at=NOW, operator_id="s1")
    new(db, "settlement_item", id="si1", settlement_id="se1", service_item_id="sv1",
        name_snapshot="写真套餐", qty=1, times_cost=1,
        unit_price_cents=LIST_AMOUNT, amount_cents=LIST_AMOUNT)

    # 扣次数批次（先到期先用）
    db.execute("UPDATE times_batch SET remaining_times=remaining_times-1 WHERE id='b1'")
    _, txn = post_times(db, "m1", -TIMES_USED, "consume", "se1",
                        value_cents=TIMES_VALUE, batch_id="b1")
    pay(db, "settlement", "se1", "balance", "member_times", TIMES_VALUE,
        is_external=0, txn_id=txn)
    pay(db, "settlement", "se1", "balance", "cash", CASH_PART)
    db.execute("UPDATE booking SET status='served' WHERE id='bk1'")
    db.commit()

    assert times_of(db, "m1") == PLAN_TIMES - TIMES_USED

    # ---------- ④ 退定金（拍摄前 7 天以上）----------
    new(db, "booking", id="bk2", order_no="B20250301-0002", store_id="st1",
        studio_id="room1", customer_name="李四", customer_phone="13900000002",
        service_item_id="sv1", start_at="2025-04-10 10:00:00",
        end_at="2025-04-10 12:00:00", settle_mode="deposit_balance",
        list_amount_cents=LIST_AMOUNT, total_amount_cents=LIST_AMOUNT,
        deposit_required_cents=DEPOSIT, deposit_paid_cents=DEPOSIT,
        deposit_refund_deadline="2025-04-03", status="confirmed",
        operator_id="s1", created_at=NOW, updated_at=NOW)
    pay(db, "booking_deposit", "bk2", "deposit", "alipay", DEPOSIT)

    # 今日 03-01 <= 退款截止日 04-03 → 可全额退
    assert NOW_DATE <= "2025-04-03"
    db.execute("UPDATE booking SET status='cancelled', deposit_refunded_cents=?, "
               "cancel_reason='客人改期' WHERE id='bk2'", (DEPOSIT,))
    new(db, "payment_record", id="pay-bk2-refund", store_id="st1",
        biz_type="deposit_refund", biz_id="bk2", stage="refund", channel="alipay",
        amount_cents=-DEPOSIT, is_external=1, operator_id="s1",
        remark="拍摄前7天以上，全额退", created_at=NOW)
    db.commit()

    # ---------- ⑤ 腾讯文档推送幂等（同一日期同一数据集只推一次）----------
    def push(dataset):
        new(db, "report_push_log", id=f"push-{dataset}", store_id="st1",
            biz_date=NOW_DATE, target="tencent_doc", dataset=dataset,
            row_count=1, status="success", created_at=NOW)

    push("payment")
    push("consume")
    push("liability")
    db.commit()
    expect_fail(lambda: push("payment"),
                "同一天同一数据集重复推送没被拦住，唯一索引失效")
    n = db.execute("SELECT COUNT(*) FROM report_push_log WHERE biz_date=?",
                   (NOW_DATE,)).fetchone()[0]
    assert n == 3, f"推送日志应为 3 条，实际 {n}"

    # ---------- ⑥ 约束断言 ----------
    # 幂等：同一预约不能核销第二次
    expect_fail(
        lambda: new(db, "settlement", id="se2", order_no="S-x", store_id="st1",
                    booking_id="bk1", settle_mode="full", created_at=NOW),
        "重复核销竟然成功了，唯一索引失效")

    # 次数不能为负
    expect_fail(
        lambda: db.execute(
            "UPDATE member_card SET times_balance=-1 WHERE member_id='m1'"),
        "次数被扣成负数，CHECK 约束失效")

    # 全款模式不允许带定金
    expect_fail(
        lambda: new(db, "booking", id="bk3", order_no="B3", store_id="st1",
                    studio_id="room1", customer_name="王五",
                    start_at="2025-05-01 10:00:00", end_at="2025-05-01 12:00:00",
                    settle_mode="full", deposit_required_cents=5000,
                    created_at=NOW, updated_at=NOW),
        "全款模式带了定金，CHECK 约束失效")

    # 批次剩余不能超过总数
    expect_fail(
        lambda: db.execute("UPDATE times_batch SET remaining_times=99 WHERE id='b1'"),
        "批次剩余次数超过总数，CHECK 约束失效")

    # 汇总 == 流水合计
    s = db.execute("SELECT COALESCE(SUM(change_times),0) FROM card_txn "
                   "WHERE member_id='m1'").fetchone()[0]
    assert s == times_of(db, "m1"), f"流水合计 {s} 与卡余额 {times_of(db,'m1')} 不一致"

    # 批次剩余合计 == 卡余额
    b = db.execute("SELECT SUM(remaining_times) FROM times_batch WHERE member_id='m1' "
                   "AND status='active'").fetchone()[0]
    assert b == times_of(db, "m1"), f"批次合计 {b} 与卡余额不一致"

    # 现金流 = 充值2000 + 定金200 + 定金200 + 补差400 - 退定金200 = 2600
    external = db.execute("SELECT SUM(amount_cents) FROM payment_record "
                          "WHERE is_external=1").fetchone()[0]
    assert external == 260000, external

    # 营业收入 = 核销单原价合计 800 元（不是充值额）
    revenue = db.execute("SELECT SUM(revenue_cents) FROM v_daily_revenue").fetchone()[0]
    assert revenue == LIST_AMOUNT, revenue

    # ---------- ⑦ 定金退款边界（含第 7 天、无手续费）----------
    check_refund_boundary()

    print("=" * 62)
    print("【会员卡】剩余次数 :", times_of(db, "m1"), "次")
    print("【会员卡】累计充值 :", PLAN_PAY / 100, "元")
    print("【现金流】今日合计 :", external / 100,
          "元 = 充值2000 + 定金200 + 定金200 + 补差400 - 退定金200")
    print("【营业收入】今日   :", revenue / 100, "元 = 核销单原价（不是充值额）")
    print("-" * 62)
    print("收款流水（按 阶段 / 通道）：")
    for stage, channel, amt in db.execute(
            "SELECT stage, channel, SUM(amount_cents)/100.0 FROM payment_record "
            "GROUP BY stage, channel ORDER BY stage, channel"):
        ext = "  [内部核销，不进现金流]" if channel == "member_times" else ""
        print(f"  {stage:<10}{channel:<14}{amt:>9.2f} 元{ext}")
    print("-" * 62)
    print("储值负债（未消耗）:", db.execute(
        "SELECT times_left||' 次 / '||(liability_cents/100.0)||' 元' "
        "FROM v_member_liability").fetchone()[0])
    dep = db.execute("SELECT deposit_cents/100.0 FROM v_deposit_liability").fetchone()
    print("定金负债（已收未核销）:", (dep[0] if dep else 0.0), "元")
    print("=" * 62)
    print("✅ 全部断言通过")


if __name__ == "__main__":
    sys.exit(main())
