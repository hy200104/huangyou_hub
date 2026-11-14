import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:studio_data_local/studio_data_local.dart';
import 'package:studio_domain/studio_domain.dart';
import 'package:test/test.dart';

/// 验证：充值 → 建预约 → 核销，次数在每一步是否同步
void main() {
  test('次数同步：建预约不扣，核销才扣，且批次与卡同步', () async {
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    db.execute(File('../../docs/schema.sql').readAsStringSync());
    db.execute(File('../../docs/seed.sql').readAsStringSync());
    db.execute('PRAGMA foreign_keys = ON');

    final repo = LocalRepository(
      db,
      storeId: 'store-1',
      operatorId: db.select('SELECT id FROM staff LIMIT 1').first['id'] as String,
      clock: () => DateTime(2025, 3, 1, 10),
    );

    // ---- 1. 建会员 ----
    db.execute(
      'INSERT INTO member (id, store_id, name, phone, status, created_at, updated_at) '
      "VALUES ('m1','store-1','林小满','13800001234','normal','2025-03-01 10:00:00','2025-03-01 10:00:00')",
    );
    db.execute(
      'INSERT INTO member_card (member_id, times_balance, lifetime_recharge_cents, updated_at) '
      "VALUES ('m1',0,0,'2025-03-01 10:00:00')",
    );

    // ---- 2. 充值 10 次 ----
    await repo.recharge(
      memberId: 'm1',
      plan: const RechargePlan(
        id: 'plan-normal', name: '标准卡', payCents: 200000, times: 10, expiryMonths: 12,
      ),
      channel: PayChannel.wechat,
      operatorId: db.select('SELECT id FROM staff LIMIT 1').first['id'] as String,
    );
    int cardTimes() => db.select('SELECT times_balance AS t FROM member_card WHERE member_id=?', ['m1']).first['t'] as int;
    int batchLeft() => db.select(
          "SELECT COALESCE(SUM(remaining_times),0) AS t FROM times_batch "
          "WHERE member_id='m1' AND status='active'",
        ).first['t'] as int;

    print('  充值后：卡 ${cardTimes()} 次 · 批次合计 ${batchLeft()} 次');
    expect(cardTimes(), 10);
    expect(batchLeft(), 10);

    // ---- 3. 建预约（次卡支付）----
    final studioId = db.select('SELECT id FROM studio LIMIT 1').first['id'] as String;
    db.execute(
      'INSERT INTO booking (id, store_id, order_no, studio_id, member_id, '
      'customer_name, customer_phone, start_at, end_at, settle_mode, total_amount_cents, '
      'deposit_paid_cents, status, created_at, updated_at) '
      "VALUES ('b1','store-1','XG001','$studioId','m1','林小满','13800001234',"
      "'2025-03-05 14:00:00','2025-03-05 16:00:00','deposit_balance',160000,0,'confirmed',"
      "'2025-03-01 10:00:00','2025-03-01 10:00:00')",
    );

    print('  建预约后：卡 ${cardTimes()} 次 · 批次合计 ${batchLeft()} 次  ← 预约不预占');
    expect(cardTimes(), 10, reason: '下单阶段不应该动次数');
    expect(batchLeft(), 10);

    // ---- 4. 核销 2 小时 × 2 次 ----
    final result = await repo.settle(SettlementRequest(
      listAmountCents: 160000,
      mode: SettleMode.depositBalance,
      timesNeeded: 2,
      cashAmountCents: 120000,
      payChannel: PayChannel.wechat,
      memberId: 'm1',
      bookingId: 'b1',
      customerName: '林小满',
      today: DateTime(2025, 3, 5),
      items: const [],
    ));

    print('  核销后：卡 ${cardTimes()} 次 · 批次合计 ${batchLeft()} 次');
    print('  结算结果：用次数 ${result.timesUsed} 次（折抵 ¥${result.timesValueCents / 100}）· 现金补 ¥${result.cashAmountCents / 100}');

    expect(cardTimes(), 8, reason: '核销后卡余额必须同步减 2');
    expect(batchLeft(), 8, reason: '批次剩余必须同步减 2');
    expect(result.timesUsed, 2);
    expect(result.cashAmountCents, 120000, reason: '2 次 × 200 元 = 400 元，缺 1200 元现金补');

    // ---- 5. 流水与审计 ----
    final txn = db.select(
      "SELECT * FROM card_txn WHERE member_id='m1' AND biz_type='consume'",
    );
    print('  次数流水：${txn.map((r) => '${r["change_times"]} → ${r["times_after"]}').join(', ')}');
    expect(txn.length, 1);
    expect(txn.first['change_times'], -2);
    expect(txn.first['times_after'], 8);

    // ---- 6. 会员中心看到的数字（走 /api/v1/member/me 同一条查询）----
    final left = db.select(
      "SELECT COALESCE(SUM(remaining_times),0) AS t FROM times_batch "
      "WHERE member_id='m1' AND status='active' AND remaining_times>0",
    ).first['t'] as int;
    print('  会员中心会显示：$left 次');
    expect(left, 8);
  });
}
