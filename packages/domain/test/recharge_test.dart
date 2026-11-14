import 'package:studio_domain/studio_domain.dart';
import 'package:test/test.dart';

void main() {
  group('充值：金额换算成次数', () {
    test('2000 元 / 10 次 = 200 元/次', () {
      expect(RechargeMath.unitValueCents(200000, 10), 20000);
    });

    test('600 元 / 3 次 = 200 元/次', () {
      expect(RechargeMath.unitValueCents(60000, 3), 20000);
    });

    test('1000 元 / 3 次 = 333.33 → 四舍五入 333 元', () {
      expect(RechargeMath.unitValueCents(100000, 3), 33333);
    });

    test('零头记在 roundingRemainderCents，账上能解释', () {
      const plan = RechargePlan(id: 'p', name: '测试', payCents: 100000, times: 3);
      final draft = RechargeMath.build(
        memberId: 'm1',
        rechargeOrderId: 'r1',
        plan: plan,
        createdAt: DateTime(2025, 3, 1),
      );
      expect(draft.unitValueCents, 33333);
      // 33333 × 3 = 99999，比实收 100000 少 1 分
      expect(draft.roundingRemainderCents, 1);
    });

    test('金额或次数非法 → 抛异常', () {
      expect(() => RechargeMath.unitValueCents(0, 10),
          throwsA(isA<DomainException>()));
      expect(() => RechargeMath.unitValueCents(200000, 0),
          throwsA(isA<DomainException>()));
    });
  });

  group('充值：有效期一年', () {
    test('2025-03-01 充值 → 2026-03-01 到期', () {
      expect(
        RechargeMath.addMonths(DateTime(2025, 3, 1), 12),
        DateTime(2026, 3, 1),
      );
    });

    test('月末对齐：1 月 31 日 + 1 个月 = 2 月 28 日', () {
      expect(
        RechargeMath.addMonths(DateTime(2025, 1, 31), 1),
        DateTime(2025, 2, 28),
      );
    });

    test('闰年：2025-01-31 + 13 个月 = 2026-02-28', () {
      expect(
        RechargeMath.addMonths(DateTime(2025, 1, 31), 13),
        DateTime(2026, 2, 28),
      );
    });

    test('12 月 + 1 个月 → 次年 1 月', () {
      expect(
        RechargeMath.addMonths(DateTime(2025, 12, 15), 1),
        DateTime(2026, 1, 15),
      );
    });
  });

  group('充值：撤销与退卡', () {
    test('一次没用过 → 可以撤销', () {
      expect(
        () => RechargeMath.assertCanRevoke(timesIssued: 10, timesRemaining: 10),
        returnsNormally,
      );
    });

    test('已用 2 次 → 拒绝，提示已用量', () {
      expect(
        () => RechargeMath.assertCanRevoke(timesIssued: 10, timesRemaining: 8),
        throwsA(isA<DomainException>().having(
            (e) => e.message, 'message', contains('已使用 2 次'))),
      );
    });

    test('退卡：剩余 5 次 × 200 元 = 1000 元，无手续费', () {
      expect(RechargeMath.refundCents(timesRemaining: 5, unitValueCents: 20000),
          100000);
    });

    test('没有剩余次数 → 抛异常', () {
      expect(() => RechargeMath.refundCents(timesRemaining: 0, unitValueCents: 20000),
          throwsA(isA<DomainException>()));
    });
  });

  group('次数批次', () {
    TimesBatch b(String id, int total, int remaining, String expiry,
            {BatchStatus status = BatchStatus.active,
            Set<String>? scope,
            int unit = 20000}) =>
        TimesBatch(
          id: id,
          memberId: 'm1',
          totalTimes: total,
          remainingTimes: remaining,
          unitValueCents: unit,
          expiryDate: DateTime.parse(expiry),
          status: status,
          scopeServiceIds: scope,
        );

    test('到期日当天仍可用（含边界）', () {
      expect(b('b1', 5, 5, '2025-03-01').isUsableOn(DateTime(2025, 3, 1)), isTrue);
    });

    test('到期次日不可用', () {
      expect(b('b1', 5, 5, '2025-03-01').isUsableOn(DateTime(2025, 3, 2)), isFalse);
    });

    test('限定项目的批次，别的项目不能用', () {
      final batch = b('b1', 5, 5, '2026-03-01', scope: {'sv-portrait'});
      expect(batch.isUsableOn(DateTime(2025, 3, 1), serviceId: 'sv-portrait'), isTrue);
      expect(batch.isUsableOn(DateTime(2025, 3, 1), serviceId: 'sv-idphoto'), isFalse);
    });

    test('扣完的批次状态变 exhausted', () {
      final left = b('b1', 3, 3, '2026-03-01').consume(3);
      expect(left.remainingTimes, 0);
      expect(left.status, BatchStatus.exhausted);
    });

    test('扣减顺序：先到期的先用', () {
      final list = TimesBatch.sortForConsumption([
        b('late', 5, 5, '2026-03-01'),
        b('early', 5, 5, '2025-09-01'),
        b('mid', 5, 5, '2026-01-01'),
      ]);
      expect(list.map((x) => x.id).toList(), ['early', 'mid', 'late']);
    });

    test('储值负债 = 剩余次数 × 单价', () {
      final total = TimesBatch.liabilityCents([
        b('b1', 10, 9, '2026-03-01'),
        b('b2', 5, 2, '2026-05-01', unit: 18000),
      ]);
      expect(total, 9 * 20000 + 2 * 18000);
    });
  });
}
