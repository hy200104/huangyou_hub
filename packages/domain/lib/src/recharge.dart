import 'errors.dart';

/// 充值档次（可自定义，不写死枚举）
class RechargePlan {
  const RechargePlan({
    required this.id,
    required this.name,
    required this.payCents,
    required this.times,
    this.expiryMonths = 12,
  })  : assert(payCents > 0),
        assert(times > 0),
        assert(expiryMonths > 0);

  final String id;
  final String name;

  /// 实收金额（分）
  final int payCents;

  /// 入账次数
  final int times;

  /// 有效期月数，默认 12（一年）
  final int expiryMonths;

  /// 单次折算金额 = 实收 ÷ 次数（四舍五入到分）
  int get unitValueCents => RechargeMath.unitValueCents(payCents, times);
}

/// 一次充值生成的东西：一条充值单 + 一个次数批次
class RechargeDraft {
  const RechargeDraft({
    required this.memberId,
    required this.rechargeOrderId,
    required this.payCents,
    required this.times,
    required this.unitValueCents,
    required this.expiryDate,
  });

  final String memberId;
  final String rechargeOrderId;
  final int payCents;
  final int times;
  final int unitValueCents;
  final DateTime expiryDate;

  /// 四舍五入产生的零头（分）。次数 × 单价 与 实收 的差，
  /// 金额很小（几个次卡合计不超过几次的分），但账上要能解释清楚。
  int get roundingRemainderCents => payCents - times * unitValueCents;
}

/// 充值相关的纯计算，全部是无副作用的静态方法
abstract final class RechargeMath {
  /// 单次折算金额。
  ///
  /// 例：600 元 / 3 次 = 200 元；1000 元 / 3 次 = 333.33 → 333 元（四舍五入到分）。
  /// 这个值**在充值那一刻算好存进批次，永远不再重算**——
  /// 档次以后调价，不能让老客户的收入口径跟着变。
  static int unitValueCents(int payCents, int times) {
    if (payCents <= 0) {
      throw const DomainException(
          DomainErrorCode.negativeAmount, '充值金额必须大于 0');
    }
    if (times <= 0) {
      throw const DomainException(DomainErrorCode.zeroTimes, '充值次数必须大于 0');
    }
    return (payCents + times ~/ 2) ~/ times;
  }

  /// 加月份，自动处理月末（1 月 31 日 + 1 个月 = 2 月 28/29 日）。
  ///
  /// 返回值**只保留日期部分**：到期日是一个「哪一天」，不是「哪一刻」，
  /// 带上时分秒会让数据库（存 YYYY-MM-DD）与内存对象比较时对不上。
  static DateTime addMonths(DateTime d, int months) {
    final totalMonths = d.month - 1 + months;
    final year = d.year + (totalMonths ~/ 12);
    final month = (totalMonths % 12) + 1;
    final lastDayOfMonth = DateTime(year, month + 1, 0).day;
    final day = d.day > lastDayOfMonth ? lastDayOfMonth : d.day;
    return DateTime(year, month, day);
  }

  /// 根据档次生成一次充值的结果
  static RechargeDraft build({
    required String memberId,
    required String rechargeOrderId,
    required RechargePlan plan,
    required DateTime createdAt,
  }) {
    return RechargeDraft(
      memberId: memberId,
      rechargeOrderId: rechargeOrderId,
      payCents: plan.payCents,
      times: plan.times,
      unitValueCents: unitValueCents(plan.payCents, plan.times),
      expiryDate: addMonths(createdAt, plan.expiryMonths),
    );
  }

  /// 手工充值（不进档次，临时议价）：规则完全一样，只是没有 plan
  static RechargeDraft buildCustom({
    required String memberId,
    required String rechargeOrderId,
    required int payCents,
    required int times,
    required DateTime createdAt,
    int expiryMonths = 12,
  }) {
    return RechargeDraft(
      memberId: memberId,
      rechargeOrderId: rechargeOrderId,
      payCents: payCents,
      times: times,
      unitValueCents: unitValueCents(payCents, times),
      expiryDate: addMonths(createdAt, expiryMonths),
    );
  }

  /// 撤销充值的守卫：要求该笔产生的次数一次都没用过
  static void assertCanRevoke({
    required int timesIssued,
    required int timesRemaining,
  }) {
    final used = timesIssued - timesRemaining;
    if (used > 0) {
      throw DomainException(
        DomainErrorCode.rechargeAlreadyConsumed,
        '已使用 $used 次，无法整单撤销',
        detail: {'used': used, 'issued': timesIssued},
      );
    }
  }

  /// 退卡退款：按批次单价折算，无手续费
  static int refundCents({required int timesRemaining, required int unitValueCents}) {
    if (timesRemaining <= 0) {
      throw const DomainException(DomainErrorCode.nothingToRefund, '没有可退的次数');
    }
    return timesRemaining * unitValueCents;
  }
}
