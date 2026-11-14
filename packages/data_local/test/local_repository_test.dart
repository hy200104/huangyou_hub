import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:studio_data_local/studio_data_local.dart';
import 'package:studio_domain/studio_domain.dart';
import 'package:test/test.dart';

/// 与 tests/smoke_test.py（Python 版）完全相同的场景，
/// 用来证明 Dart 实现和已经验证过的账务逻辑给出同样的数字。
void main() {
  late Database db;
  late LocalRepository repo;

  final schemaPath = File('../../docs/schema.sql');

  LocalRepository repoAt(DateTime t) => LocalRepository(db,
      storeId: 'st1', operatorId: 's1', clock: () => t);

  setUpAll(() {
    expect(schemaPath.existsSync(), isTrue,
        reason: '找不到 docs/schema.sql（当前目录 ${Directory.current.path}）');
  });

  setUp(() {
    db = sqlite3.openInMemory();
    db.execute(schemaPath.readAsStringSync());
    db.execute('PRAGMA foreign_keys = ON');

    db.execute(
        "INSERT INTO store (id, name, created_at) VALUES ('st1','光影 Studio','2025-03-01 00:00:00')");
    db.execute(
        "INSERT INTO staff (id, store_id, name, role, created_at) "
        "VALUES ('s1','st1','小前台','clerk','2025-03-01 00:00:00')");
    db.execute("INSERT INTO studio (id, store_id, name, price_per_hour_cents) VALUES ('room1','st1','A 棚',15000)");
    db.execute(
        "INSERT INTO member (id, store_id, name, phone, created_at, updated_at) "
        "VALUES ('m1','st1','张三','13800000001','2025-03-01 00:00:00','2025-03-01 00:00:00')");
    db.execute(
        "INSERT INTO member_card (member_id, times_balance, updated_at) "
        "VALUES ('m1', 0, '2025-03-01 00:00:00')");

    db.execute(
        "INSERT INTO recharge_plan (id, store_id, name, pay_cents, total_times, "
        "expiry_months, created_at) "
        "VALUES ('plan-normal','st1','标准卡 2000元/10次',200000,10,12,'2025-03-01 00:00:00')");

    repo = repoAt(DateTime(2025, 3, 1, 10));
  });

  tearDown(() => db.dispose());

  const plan = RechargePlan(
    id: 'plan-normal',
    name: '标准卡 2000元/10次',
    payCents: 200000,
    times: 10,
  );

  group('办卡（金额→次数）', () {
    test('充值 2000 元 → 10 次，单价 200 元，一年后到期', () async {
      final draft = await repo.recharge(
        memberId: 'm1',
        plan: plan,
        channel: PayChannel.wechat,
        operatorId: 's1',
        now: DateTime(2025, 3, 1, 10),
      );

      expect(draft.times, 10);
      expect(draft.unitValueCents, 20000);
      expect(draft.expiryDate, DateTime(2026, 3, 1));

      final card = await repo.loadCard('m1');
      expect(card.timesBalance, 10);
      expect(card.nearestExpiry, DateTime(2026, 3, 1));

      final pay = db.select(
          "SELECT * FROM payment_record WHERE biz_type = 'recharge'");
      expect(pay.single['amount_cents'], 200000);
      expect(pay.single['stage'], 'prepaid');
      expect(pay.single['is_external'], 1);
    });

    test('流水与卡余额一致', () async {
      await repo.recharge(
        memberId: 'm1',
        plan: plan,
        channel: PayChannel.cash,
        operatorId: 's1',
        now: DateTime(2025, 3, 1, 10),
      );
      final sum = db.select(
              "SELECT COALESCE(SUM(change_times),0) AS s FROM card_txn WHERE member_id='m1'")
          .first['s'] as int;
      expect(sum, 10);
    });

    test('撤销未使用的充值 → 次数归零、退款入账', () async {
      await repo.recharge(
        memberId: 'm1',
        plan: plan,
        channel: PayChannel.wechat,
        operatorId: 's1',
        now: DateTime(2025, 3, 1, 10),
      );
      final orderId =
          db.select("SELECT id FROM recharge_order").first['id'] as String;

      await repo.revokeRecharge(
          rechargeOrderId: orderId, operatorId: 's1', reason: '录错');

      expect((await repo.loadCard('m1')).timesBalance, 0);
      final refund = db.select("SELECT * FROM payment_record WHERE stage='refund'");
      expect(refund.single['biz_type'], 'recharge');
      expect(refund.single['amount_cents'], -200000);
    });
  });

  group('预约 + 定金', () {
    test('定金退款截止日 = 拍摄日 − 7 天，创建时落库', () {
      final bookingId = repo.createBooking(
        studioId: 'room1',
        customerName: '张三',
        memberId: 'm1',
        startAt: DateTime(2025, 3, 5, 14),
        endAt: DateTime(2025, 3, 5, 16),
        listAmountCents: 80000,
        depositRequiredCents: 20000,
        now: DateTime(2025, 3, 1, 10),
      );
      final row = db.select('SELECT * FROM booking WHERE id = ?', [bookingId]).first;
      expect(row['deposit_refund_deadline'], '2025-02-26');
      expect(row['settle_mode'], 'deposit_balance');
    });

    test('收定金 → 预约变已确认，现金流 +200', () async {
      final bookingId = repo.createBooking(
        studioId: 'room1',
        customerName: '张三',
        startAt: DateTime(2025, 3, 5, 14),
        endAt: DateTime(2025, 3, 5, 16),
        listAmountCents: 80000,
        depositRequiredCents: 20000,
      );
      await repo.collectDeposit(
          bookingId: bookingId,
          amountCents: 20000,
          channel: PayChannel.wechat,
          operatorId: 's1');

      final b = db.select('SELECT * FROM booking WHERE id = ?', [bookingId]).first;
      expect(b['deposit_paid_cents'], 20000);
      expect(b['status'], 'confirmed');

      final p = db.select("SELECT * FROM payment_record WHERE stage='deposit'");
      expect(p.single['amount_cents'], 20000);
    });

    test('全款模式不收定金', () async {
      final bookingId = repo.createBooking(
        studioId: 'room1',
        customerName: '王五',
        startAt: DateTime(2025, 3, 6, 10),
        endAt: DateTime(2025, 3, 6, 12),
        listAmountCents: 50000,
        mode: SettleMode.full,
        depositRequiredCents: 20000, // 传了也会被忽略
      );
      final row = db.select('SELECT * FROM booking WHERE id = ?', [bookingId]).first;
      expect(row['deposit_required_cents'], 0);
      expect(row['settle_mode'], 'full');
    });
  });

  group('核销：次数 + 现金补差（完整链路）', () {
    late String bookingId;

    setUp(() async {
      await repo.recharge(
        memberId: 'm1',
        plan: plan,
        channel: PayChannel.wechat,
        operatorId: 's1',
        now: DateTime(2025, 3, 1, 10),
      );
      bookingId = repo.createBooking(
        studioId: 'room1',
        customerName: '张三',
        customerPhone: '13800000001',
        memberId: 'm1',
        startAt: DateTime(2025, 3, 5, 14),
        endAt: DateTime(2025, 3, 5, 16),
        listAmountCents: 80000,
        depositRequiredCents: 20000,
        now: DateTime(2025, 3, 1, 10),
      );
      await repo.collectDeposit(
          bookingId: bookingId,
          amountCents: 20000,
          channel: PayChannel.wechat,
          operatorId: 's1');
    });

    test('1 次 + 现金 400 结清 600 元尾款', () async {
      final r = await repo.settle(SettlementRequest(
        listAmountCents: 80000,
        mode: SettleMode.depositBalance,
        depositPaidCents: 20000,
        depositAppliedCents: 20000,
        timesNeeded: 1,
        cashAmountCents: 40000,
        payChannel: PayChannel.cash,
        memberId: 'm1',
        bookingId: bookingId,
        customerName: '张三',
        today: DateTime(2025, 3, 1),
        items: [
          SettlementLine(
                nameSnapshot: '写真套餐',
            qty: 1,
            unitPriceCents: 80000,
            timesCost: 1,
          )
        ],
      ));

      expect(r.totalAmountCents, 80000);
      expect(r.dueAmountCents, 60000);
      expect(r.timesValueCents, 20000);
      expect(r.cashAmountCents, 40000);
      expect(r.paidAmountCents, 60000);

      // 卡内少 1 次，批次剩 9
      expect((await repo.loadCard('m1')).timesBalance, 9);
      final batch = db.select('SELECT * FROM times_batch').first;
      expect(batch['remaining_times'], 9);

      // 预约已核销
      final b = db.select('SELECT * FROM booking WHERE id = ?', [bookingId]).first;
      expect(b['status'], 'served');
    });

    test('次数折抵不记为现金流（is_external = 0）', () async {
      await repo.settle(SettlementRequest(
        listAmountCents: 80000,
        mode: SettleMode.depositBalance,
        depositPaidCents: 20000,
        depositAppliedCents: 20000,
        timesNeeded: 1,
        cashAmountCents: 40000,
        memberId: 'm1',
        bookingId: bookingId,
        today: DateTime(2025, 3, 1),
      ));

      final timesPay = db.select(
          "SELECT * FROM payment_record WHERE channel = 'member_times'");
      expect(timesPay.single['is_external'], 0);
      expect(timesPay.single['amount_cents'], 20000);
    });

    test('日结：现金流 2600、营业收入 800、负债 9 次 1800 元', () async {
      await repo.settle(SettlementRequest(
        listAmountCents: 80000,
        mode: SettleMode.depositBalance,
        depositPaidCents: 20000,
        depositAppliedCents: 20000,
        timesNeeded: 1,
        cashAmountCents: 40000,
        memberId: 'm1',
        bookingId: bookingId,
        today: DateTime(2025, 3, 1),
      ));

      final rep = await repo.dailyReport(DateTime(2025, 3, 1));
      expect(rep.cashInCents, 260000, reason: '充值2000 + 定金200 + 补差400');
      expect(rep.revenueCents, 80000, reason: '营业收入 = 核销原价，不是充值额');
      expect(rep.timesUsed, 1);
      expect(rep.liabilityTimes, 9);
      expect(rep.liabilityCents, 180000);
    });

    test('同一预约不能核销两次（数据库唯一索引兜底）', () async {
      Future<void> once() => repo.settle(SettlementRequest(
            listAmountCents: 80000,
            mode: SettleMode.depositBalance,
            depositPaidCents: 20000,
            depositAppliedCents: 20000,
            timesNeeded: 1,
            cashAmountCents: 40000,
            memberId: 'm1',
            bookingId: bookingId,
            today: DateTime(2025, 3, 1),
          ));

      await once();
      await expectLater(once(), throwsA(anything));
      expect(db.select('SELECT COUNT(*) AS c FROM settlement').first['c'], 1);
    });

    test('次数不够 → 抛异常且不写任何数据（事务回滚）', () async {
      // 先用掉 9 次，只留 1 次
      await repo.settle(SettlementRequest(
        listAmountCents: 80000,
        mode: SettleMode.depositBalance,
        depositPaidCents: 20000,
        depositAppliedCents: 20000,
        timesNeeded: 1,
        cashAmountCents: 40000,
        memberId: 'm1',
        bookingId: bookingId,
        today: DateTime(2025, 3, 1),
      ));
      final booking2 = repo.createBooking(
        studioId: 'room1',
        customerName: '张三',
        memberId: 'm1',
        startAt: DateTime(2025, 3, 8, 10),
        endAt: DateTime(2025, 3, 8, 12),
        listAmountCents: 80000,
        mode: SettleMode.full,
      );
      final settlementBefore =
          db.select('SELECT COUNT(*) AS c FROM settlement').first['c'] as int;

      await expectLater(
        repo.settle(SettlementRequest(
          listAmountCents: 800000,
          mode: SettleMode.full,
          timesNeeded: 99,
          cashAmountCents: 0,
          memberId: 'm1',
          bookingId: booking2,
          today: DateTime(2025, 3, 1),
        )),
        throwsA(isA<DomainException>()
            .having((e) => e.code, 'code', DomainErrorCode.timesInsufficient)),
      );

      expect(db.select('SELECT COUNT(*) AS c FROM settlement').first['c'],
          settlementBefore);
      expect((await repo.loadCard('m1')).timesBalance, 9,
          reason: '失败的操作不能扣掉次数');
    });
  });

  group('退定金', () {
    test('拍摄前 23 天 → 可全额退，现金流 −200', () async {
      final bookingId = repo.createBooking(
        studioId: 'room1',
        customerName: '李四',
        startAt: DateTime(2025, 4, 10, 10),
        endAt: DateTime(2025, 4, 10, 12),
        listAmountCents: 80000,
        depositRequiredCents: 20000,
        now: DateTime(2025, 3, 1),
      );
      await repo.collectDeposit(
          bookingId: bookingId,
          amountCents: 20000,
          channel: PayChannel.alipay,
          operatorId: 's1');

      final decision =
          await repo.evaluateDepositRefund(bookingId, today: DateTime(2025, 3, 18));
      expect(decision.allowed, isTrue);
      expect(decision.refundCents, 20000);

      await repo.refundDeposit(bookingId: bookingId, operatorId: 's1');
      final b = db.select('SELECT * FROM booking WHERE id = ?', [bookingId]).first;
      expect(b['status'], 'cancelled');
      expect(b['deposit_refunded_cents'], 20000);
    });

    test('第 8 天 → 不可退，抛异常且不改数据', () async {
      final bookingId = repo.createBooking(
        studioId: 'room1',
        customerName: '李四',
        startAt: DateTime(2025, 4, 10, 10),
        endAt: DateTime(2025, 4, 10, 12),
        listAmountCents: 80000,
        depositRequiredCents: 20000,
      );
      await repo.collectDeposit(
          bookingId: bookingId,
          amountCents: 20000,
          channel: PayChannel.cash,
          operatorId: 's1');

      // 拍摄 04-10，截止日 = 04-03：当天仍可退（含边界），04-04 起不可退
      expect((await repo.evaluateDepositRefund(bookingId, today: DateTime(2025, 4, 3)))
          .allowed, isTrue);
      expect((await repo.evaluateDepositRefund(bookingId, today: DateTime(2025, 4, 4)))
          .allowed, isFalse);
      expect((await repo.evaluateDepositRefund(bookingId, today: DateTime(2025, 4, 5)))
          .allowed, isFalse);
      // 用「04-05 的时钟」尝试退款，必须被拒绝
      await expectLater(
        repoAt(DateTime(2025, 4, 5)).refundDeposit(
            bookingId: bookingId, operatorId: 's1'),
        throwsA(isA<DomainException>()),
      );
      final b = db.select('SELECT * FROM booking WHERE id = ?', [bookingId]).first;
      expect(b['status'], 'confirmed', reason: '退款失败，状态不能变');
    });
  });
}
