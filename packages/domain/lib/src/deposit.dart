
/// 定金退款政策（对应 app_config 的三个配置项）
///
/// 已定稿：拍摄日前 7 天（含第 7 天当天）可全额退，无手续费。
class DepositPolicy {
  const DepositPolicy({
    this.refundDays = 7,
    this.boundaryInclusive = true,
    this.feePercent = 0,
  })  : assert(refundDays >= 0),
        assert(feePercent >= 0 && feePercent <= 100);

  /// 拍摄日前多少天
  final int refundDays;

  /// 第 N 天当天是否仍可退（true = 含边界）
  final bool boundaryInclusive;

  /// 手续费百分比，0 = 全额退
  final int feePercent;

  static const standard = DepositPolicy();

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// 退款截止日 = 拍摄日 − N 天。预约创建时算好存进 booking.deposit_refund_deadline，
  /// 之后规则再改也不影响历史单据。
  DateTime deadlineFor(DateTime shootDate) =>
      _dateOnly(shootDate).subtract(Duration(days: refundDays));

  /// 退款评估。只比日期，不比时间——绕开时区与夏令时。
  DepositRefundDecision evaluate({
    required DateTime shootDate,
    required DateTime today,
    required int depositPaidCents,
    int alreadyRefundedCents = 0,
    int alreadyForfeitedCents = 0,
  }) {
    final t = _dateOnly(today);
    final shoot = _dateOnly(shootDate);
    final deadline = deadlineFor(shoot);
    final daysBefore = shoot.difference(t).inDays;

    DepositRefundDecision deny(String reason) => DepositRefundDecision(
          allowed: false,
          refundCents: 0,
          deadline: deadline,
          daysBeforeShoot: daysBefore,
          reason: reason,
        );

    if (depositPaidCents <= 0) {
      return deny('该预约没有已收定金');
    }
    if (alreadyRefundedCents > 0) {
      return deny('定金已退过，不能重复退');
    }
    if (alreadyForfeitedCents > 0) {
      return deny('定金已按没收处理');
    }

    final withinWindow = boundaryInclusive
        ? !t.isAfter(deadline) // t <= deadline
        : t.isBefore(deadline); // t <  deadline

    if (!withinWindow) {
      if (t.isAfter(shoot)) {
        return deny('已过拍摄日（$shoot），定金不退');
      }
      return deny('距拍摄仅 $daysBefore 天，不足 $refundDays 天，定金不退');
    }

    final fee = depositPaidCents * feePercent ~/ 100;
    final refund = depositPaidCents - fee;

    return DepositRefundDecision(
      allowed: true,
      refundCents: refund,
      deadline: deadline,
      daysBeforeShoot: daysBefore,
      reason: fee == 0
          ? '拍摄前 $daysBefore 天，可全额退 ${_y(refund)} 元'
          : '拍摄前 $daysBefore 天，扣除手续费 ${_y(fee)} 元后',
    );
  }

  static String _y(int cents) => (cents / 100).toStringAsFixed(2);
}

/// 退款评估结果，UI 直接展示 [reason]
class DepositRefundDecision {
  const DepositRefundDecision({
    required this.allowed,
    required this.refundCents,
    required this.deadline,
    required this.daysBeforeShoot,
    required this.reason,
  });

  final bool allowed;
  final int refundCents;
  final DateTime deadline;
  final int daysBeforeShoot;
  final String reason;

  @override
  String toString() =>
      'DepositRefundDecision(allowed: $allowed, refund: $refundCents, reason: $reason)';
}
