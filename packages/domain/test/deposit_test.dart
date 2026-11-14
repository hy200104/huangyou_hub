import 'package:studio_domain/studio_domain.dart';
import 'package:test/test.dart';

DateTime d(String s) => DateTime.parse(s);

void main() {
  group('定金退款：拍摄日前 7 天（含边界）', () {
    final policy = DepositPolicy.standard;
    final shoot = d('2025-03-15');

    DepositRefundDecision eval(String today, {int paid = 20000, int refunded = 0}) =>
        policy.evaluate(
          shootDate: shoot,
          today: d(today),
          depositPaidCents: paid,
          alreadyRefundedCents: refunded,
        );

    test('提前 23 天 → 全额退', () {
      final r = eval('2025-02-20');
      expect(r.allowed, isTrue);
      expect(r.refundCents, 20000);
    });

    test('提前 8 天 → 全额退', () {
      expect(eval('2025-03-07').allowed, isTrue);
    });

    test('第 7 天当天（03-08）→ 可退，含边界', () {
      final r = eval('2025-03-08');
      expect(r.allowed, isTrue);
      expect(r.refundCents, 20000);
    });

    test('第 8 天（03-09）→ 不退', () {
      final r = eval('2025-03-09');
      expect(r.allowed, isFalse);
      expect(r.refundCents, 0);
      expect(r.reason, contains('不足 7 天'));
    });

    test('拍摄前一天 → 不退', () => expect(eval('2025-03-14').allowed, isFalse));

    test('拍摄当天 → 不退', () => expect(eval('2025-03-15').allowed, isFalse));

    test('已过拍摄日 → 不退，且提示已过期', () {
      final r = eval('2025-03-16');
      expect(r.allowed, isFalse);
      expect(r.reason, contains('已过拍摄日'));
    });

    test('退款截止日 = 拍摄日 − 7 天', () {
      expect(policy.deadlineFor(shoot), d('2025-03-08'));
    });
  });

  group('定金退款：边界开关', () {
    final shoot = d('2025-03-15');

    test('inclusive = false 时，第 7 天当天不能退', () {
      const p = DepositPolicy(boundaryInclusive: false);
      final r = p.evaluate(
          shootDate: shoot, today: d('2025-03-08'), depositPaidCents: 20000);
      expect(r.allowed, isFalse);
    });

    test('改成 3 天：第 3 天（03-12）能退，第 2 天（03-13）不退', () {
      const p = DepositPolicy(refundDays: 3);
      bool ok(String today) => p
          .evaluate(
              shootDate: shoot,
              today: d(today),
              depositPaidCents: 20000)
          .allowed;

      expect(ok('2025-03-12'), isTrue, reason: '提前 3 天，正好在截止日');
      expect(ok('2025-03-11'), isTrue, reason: '提前 4 天，比截止日更早，当然能退');
      expect(ok('2025-03-13'), isFalse, reason: '提前 2 天，已过截止日');
    });
  });

  group('定金退款：手续费与异常', () {
    final shoot = d('2025-03-15');

    test('手续费 5% → 退 95%', () {
      const p = DepositPolicy(feePercent: 5);
      final r = p.evaluate(
          shootDate: shoot, today: d('2025-02-01'), depositPaidCents: 20000);
      expect(r.refundCents, 19000);
    });

    test('没有定金 → 不可退', () {
      final r = DepositPolicy.standard.evaluate(
          shootDate: shoot, today: d('2025-02-01'), depositPaidCents: 0);
      expect(r.allowed, isFalse);
      expect(r.reason, contains('没有已收定金'));
    });

    test('已退过 → 不可重复退', () {
      final r = DepositPolicy.standard.evaluate(
        shootDate: shoot,
        today: d('2025-02-01'),
        depositPaidCents: 20000,
        alreadyRefundedCents: 20000,
      );
      expect(r.allowed, isFalse);
      expect(r.reason, contains('不能重复退'));
    });

    test('只比日期不比时间：当天任意时刻都算同一天', () {
      final r = DepositPolicy.standard.evaluate(
        shootDate: DateTime(2025, 3, 15, 9),
        today: DateTime(2025, 3, 8, 23, 59, 59),
        depositPaidCents: 20000,
      );
      expect(r.allowed, isTrue, reason: '03-08 23:59 仍属于第 7 天');
    });
  });
}
