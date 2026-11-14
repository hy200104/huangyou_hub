import 'package:studio_domain/studio_domain.dart';
import 'package:test/test.dart';

final today = DateTime(2025, 3, 1);

TimesBatch batch(
  String id,
  int remaining,
  String expiry, {
  int unit = 20000,
  BatchStatus status = BatchStatus.active,
  Set<String>? scope,
}) =>
    TimesBatch(
      id: id,
      memberId: 'm1',
      totalTimes: remaining,
      remainingTimes: remaining,
      unitValueCents: unit,
      expiryDate: DateTime.parse(expiry),
      status: status,
      scopeServiceIds: scope,
    );

void main() {
  group('核销：次数 + 现金补差（冒烟场景）', () {
    // 原价 800，定金已收 200 抵扣，扣 1 次（200 元），现金补 400
    final r = SettlementEngine.settle(SettlementRequest(
      listAmountCents: 80000,
      mode: SettleMode.depositBalance,
      depositPaidCents: 20000,
      depositAppliedCents: 20000,
      timesNeeded: 1,
      cashAmountCents: 40000,
      batches: [batch('b1', 10, '2026-03-01')],
      today: today,
    ));

    test('营业收入 = 原价 − 折扣（不是充值额）', () {
      expect(r.totalAmountCents, 80000);
    });

    test('本次应收 = 营业收入 − 定金抵扣', () {
      expect(r.dueAmountCents, 60000);
    });

    test('次数折抵 200 + 现金 400 = 实收 600', () {
      expect(r.timesValueCents, 20000);
      expect(r.cashAmountCents, 40000);
      expect(r.paidAmountCents, 60000);
    });

    test('扣减排到批次上', () {
      expect(r.allocations.single.batchId, 'b1');
      expect(r.updatedBatches.single.remainingTimes, 9);
    });
  });

  group('核销：扣次顺序', () {
    test('先到期的先用，跨批次拆分', () {
      final r = SettlementEngine.settle(SettlementRequest(
        listAmountCents: 60000,
        mode: SettleMode.full,
        timesNeeded: 3,
        cashAmountCents: 0,
        batches: [
          batch('late', 5, '2026-03-01'),
          batch('early', 2, '2025-09-01'),
        ],
        today: today,
      ));
      expect(r.allocations.map((a) => a.batchId).toList(), ['early', 'late']);
      expect(r.allocations[0].times, 2);
      expect(r.allocations[1].times, 1);
    });

    test('过期批次不参与扣减', () {
      final r = SettlementEngine.settle(SettlementRequest(
        listAmountCents: 20000,
        mode: SettleMode.full,
        timesNeeded: 1,
        cashAmountCents: 0,
        batches: [
          batch('expired', 5, '2025-01-01'),
          batch('ok', 5, '2026-03-01'),
        ],
        today: today,
      ));
      expect(r.allocations.single.batchId, 'ok');
    });

    test('作废批次不参与扣减', () {
      final r = SettlementEngine.settle(SettlementRequest(
        listAmountCents: 20000,
        mode: SettleMode.full,
        timesNeeded: 1,
        cashAmountCents: 0,
        batches: [
          batch('voided', 5, '2026-03-01', status: BatchStatus.voided),
          batch('ok', 5, '2026-03-01'),
        ],
        today: today,
      ));
      expect(r.allocations.single.batchId, 'ok');
    });

    test('限定项目的批次只能用于该项目', () {
      final r = SettlementEngine.settle(SettlementRequest(
        listAmountCents: 20000,
        mode: SettleMode.full,
        timesNeeded: 1,
        cashAmountCents: 0,
        serviceId: 'sv-portrait',
        batches: [
          batch('idphoto', 5, '2026-03-01', scope: {'sv-idphoto'}),
          batch('portrait', 5, '2026-03-01', scope: {'sv-portrait'}),
        ],
        today: today,
      ));
      expect(r.allocations.single.batchId, 'portrait');
    });
  });

  group('核销：金额校验', () {
    SettlementRequest base({
      int list = 80000,
      int discount = 0,
      int depositPaid = 0,
      int depositApplied = 0,
      int times = 0,
      int cash = 80000,
      SettleMode mode = SettleMode.full,
      List<TimesBatch>? batches,
    }) =>
        SettlementRequest(
          listAmountCents: list,
          discountCents: discount,
          mode: mode,
          depositPaidCents: depositPaid,
          depositAppliedCents: depositApplied,
          timesNeeded: times,
          cashAmountCents: cash,
          batches: batches ?? [batch('b1', 10, '2026-03-01')],
          today: today,
        );

    test('实收少于应收 → amountMismatch，提示还差多少', () {
      expect(
        () => SettlementEngine.settle(base(cash: 79900)),
        throwsA(isA<DomainException>()
            .having((e) => e.code, 'code', DomainErrorCode.amountMismatch)
            .having((e) => e.message, 'message', contains('还差 1.00 元'))),
      );
    });

    test('实收多于应收 → 提示多收', () {
      expect(
        () => SettlementEngine.settle(base(cash: 80100)),
        throwsA(isA<DomainException>()
            .having((e) => e.message, 'message', contains('多收 1.00 元'))),
      );
    });

    test('折扣超过原价 → 拒绝', () {
      expect(
        () => SettlementEngine.settle(base(discount: 90000)),
        throwsA(isA<DomainException>()
            .having((e) => e.code, 'code', DomainErrorCode.discountExceeds)),
      );
    });

    test('折扣正常 → 营业收入相应减少', () {
      final r = SettlementEngine.settle(base(discount: 10000, cash: 70000));
      expect(r.totalAmountCents, 70000);
    });

    test('全款模式带定金抵扣 → 拒绝', () {
      expect(
        () => SettlementEngine.settle(base(
          mode: SettleMode.full,
          depositPaid: 20000,
          depositApplied: 20000,
          cash: 60000,
        )),
        throwsA(isA<DomainException>()
            .having((e) => e.code, 'code', DomainErrorCode.depositExceeds)),
      );
    });

    test('定金抵扣超过已收定金 → 拒绝', () {
      expect(
        () => SettlementEngine.settle(base(
          mode: SettleMode.depositBalance,
          depositPaid: 10000,
          depositApplied: 20000,
          cash: 60000,
        )),
        throwsA(isA<DomainException>()
            .having((e) => e.code, 'code', DomainErrorCode.depositExceeds)),
      );
    });
  });

  group('核销：次数异常', () {
    test('次数不够 → timesInsufficient，报可用次数', () {
      expect(
        () => SettlementEngine.settle(SettlementRequest(
          listAmountCents: 60000,
          mode: SettleMode.full,
          timesNeeded: 3,
          cashAmountCents: 0,
          batches: [batch('b1', 2, '2026-03-01')],
          today: today,
        )),
        throwsA(isA<DomainException>()
            .having((e) => e.code, 'code', DomainErrorCode.timesInsufficient)
            .having((e) => e.message, 'message', contains('需要 3 次，只有 2 次'))),
      );
    });

    test('次数折抵金额超过应收 → 提示减少扣次', () {
      // 应收 100 元，但扣 1 次值 200 元
      expect(
        () => SettlementEngine.settle(SettlementRequest(
          listAmountCents: 10000,
          mode: SettleMode.full,
          timesNeeded: 1,
          cashAmountCents: 0,
          batches: [batch('b1', 5, '2026-03-01')],
          today: today,
        )),
        throwsA(isA<DomainException>()
            .having((e) => e.code, 'code', DomainErrorCode.timesValueExceedsDue)),
      );
    });

    test('不扣次纯现金也可以', () {
      final r = SettlementEngine.settle(SettlementRequest(
        listAmountCents: 80000,
        mode: SettleMode.full,
        timesNeeded: 0,
        cashAmountCents: 80000,
        batches: [batch('b1', 5, '2026-03-01')],
        today: today,
      ));
      expect(r.timesUsed, 0);
      expect(r.allocations, isEmpty);
      expect(r.updatedBatches, isEmpty);
    });
  });

  group('核销：预览（给收银界面用）', () {
    test('次数不足时提示还差几次、要补多少现金', () {
      final p = SettlementEngine.preview(SettlementRequest(
        listAmountCents: 60000,
        mode: SettleMode.full,
        timesNeeded: 3,
        batches: [batch('b1', 2, '2026-03-01')],
        today: today,
      ));
      expect(p.availableTimes, 2);
      expect(p.timesValueCents, 40000);
      expect(p.shortfallTimes, 1);
      expect(p.suggestedCashCents, 20000);
    });

    test('次数足够时差额为 0', () {
      final p = SettlementEngine.preview(SettlementRequest(
        listAmountCents: 40000,
        mode: SettleMode.full,
        timesNeeded: 2,
        batches: [batch('b1', 5, '2026-03-01')],
        today: today,
      ));
      expect(p.shortfallTimes, 0);
      expect(p.suggestedCashCents, 0);
    });

    test('预览不抛异常（即使次数不够）', () {
      expect(
        () => SettlementEngine.preview(SettlementRequest(
          listAmountCents: 60000,
          mode: SettleMode.full,
          timesNeeded: 99,
          batches: [batch('b1', 1, '2026-03-01')],
          today: today,
        )),
        returnsNormally,
      );
    });
  });
}
