/// 次数批次状态
enum BatchStatus {
  /// 可用
  active,

  /// 已用完
  exhausted,

  /// 已过期
  expired,

  /// 已作废（撤销充值、退卡）
  voided,
}

/// 次数批次：一次充值产生一批，带自己的有效期与适用范围。
///
/// 为什么不是一个「剩余次数」计数器：
/// 只存总数就答不出「这 9 次什么时候过期」「其中几次是去年的」「退 3 次退多少钱」。
class TimesBatch {
  const TimesBatch({
    required this.id,
    required this.memberId,
    required this.totalTimes,
    required this.remainingTimes,
    required this.unitValueCents,
    required this.expiryDate,
    this.scopeServiceIds,
    this.status = BatchStatus.active,
  })  : assert(totalTimes > 0),
        assert(remainingTimes >= 0),
        assert(remainingTimes <= totalTimes);

  final String id;
  final String memberId;
  final int totalTimes;

  /// 剩余次数
  final int remainingTimes;

  /// 单次折算金额（分），充值那一刻算好，不再变
  final int unitValueCents;

  /// 到期日（含当天）
  final DateTime expiryDate;

  /// 适用的服务项目 ID 集合；null 表示通用
  final Set<String>? scopeServiceIds;

  final BatchStatus status;

  int get usedTimes => totalTimes - remainingTimes;

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// 到期日当天仍然可用（与定金规则同口径：含边界）
  bool isExpiredOn(DateTime today) =>
      _dateOnly(today).isAfter(_dateOnly(expiryDate));

  bool isUsableOn(DateTime today, {String? serviceId}) {
    if (status != BatchStatus.active) return false;
    if (remainingTimes <= 0) return false;
    if (isExpiredOn(today)) return false;
    if (scopeServiceIds != null && scopeServiceIds!.isNotEmpty) {
      if (serviceId == null) return false;
      if (!scopeServiceIds!.contains(serviceId)) return false;
    }
    return true;
  }

  /// 扣次后返回新批次（纯函数，不改原对象）
  TimesBatch consume(int times) {
    assert(times > 0);
    assert(times <= remainingTimes);
    final left = remainingTimes - times;
    return TimesBatch(
      id: id,
      memberId: memberId,
      totalTimes: totalTimes,
      remainingTimes: left,
      unitValueCents: unitValueCents,
      expiryDate: expiryDate,
      scopeServiceIds: scopeServiceIds,
      status: left == 0 ? BatchStatus.exhausted : status,
    );
  }

  /// 核销时的扣减顺序：先到期的先用（FIFO by expiry），客人不吃亏
  static List<TimesBatch> sortForConsumption(Iterable<TimesBatch> batches) {
    final list = batches.toList()
      ..sort((a, b) {
        final c = a.expiryDate.compareTo(b.expiryDate);
        if (c != 0) return c;
        return a.id.compareTo(b.id);
      });
    return list;
  }

  /// 汇总剩余次数（只算 active 的）
  static int totalRemaining(Iterable<TimesBatch> batches) => batches
      .where((b) => b.status == BatchStatus.active)
      .fold(0, (sum, b) => sum + b.remainingTimes);

  /// 储值负债：未消耗次数 × 折算单价
  static int liabilityCents(Iterable<TimesBatch> batches) => batches
      .where((b) => b.status == BatchStatus.active)
      .fold(0, (sum, b) => sum + b.remainingTimes * b.unitValueCents);
}
