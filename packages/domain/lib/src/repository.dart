import 'deposit.dart';
import 'pay_channel.dart';
import 'recharge.dart';
import 'settle.dart';
import 'times_batch.dart';

/// 会员卡快照（界面上那一行「张三 剩余 9 次 最近到期 2026-03-01」）
class MemberCard {
  const MemberCard({
    required this.memberId,
    required this.memberName,
    required this.batches,
  });

  final String memberId;
  final String memberName;
  final List<TimesBatch> batches;

  int get timesBalance => TimesBatch.totalRemaining(batches);

  int get liabilityCents => TimesBatch.liabilityCents(batches);

  DateTime? get nearestExpiry => batches
      .where((b) => b.status == BatchStatus.active && b.remainingTimes > 0)
      .map((b) => b.expiryDate)
      .fold<DateTime?>(null, (min, d) => min == null || d.isBefore(min) ? d : min);
}

/// 日结快照（三张报表合一）
class DailyReport {
  const DailyReport({
    required this.bizDate,
    required this.cashInCents,
    required this.revenueCents,
    required this.timesUsed,
    required this.liabilityTimes,
    required this.liabilityCents,
  });

  final DateTime bizDate;

  /// 现金流：当天实际进账的外部资金（充值 + 定金 + 尾款 + 全款 − 退款）
  final int cashInCents;

  /// 营业收入：当天核销单原价合计（不是充值额）
  final int revenueCents;

  final int timesUsed;

  /// 期末未消耗次数
  final int liabilityTimes;

  /// 期末储值负债（未消耗次数 × 单价）
  final int liabilityCents;
}

/// 存储抽象层。
///
/// 桌面端现在用本地 SQLite 实现；将来接云（Turso / 自建后端）只需新增一个实现，
/// UI 代码一行都不用改。
abstract interface class StudioRepository {
  // ---------- 会员与充值 ----------
  Future<MemberCard> loadCard(String memberId);

  Future<RechargeDraft> recharge({
    required String memberId,
    required RechargePlan plan,
    required PayChannel channel,
    required String operatorId,
    DateTime? now,
    /// 幂等键：同一键只落一张充值单（防管理后台双击重复充值）
    String? idempotencyKey,
  });

  /// 确认一笔「待确认」的顾客自助充值单：复用原单，不另插记录。
  /// 实现必须保证并发/连点下次数只发一次。
  Future<RechargeDraft> confirmRechargeOrder({
    required String orderId,
    required String memberId,
    required PayChannel channel,
    required String operatorId,
    DateTime? now,
  });

  /// 撤销充值：要求该笔产生的次数一次都没用过
  Future<void> revokeRecharge({
    required String rechargeOrderId,
    required String operatorId,
    String? reason,
  });

  // ---------- 预约与定金 ----------
  Future<void> collectDeposit({
    required String bookingId,
    required int amountCents,
    required PayChannel channel,
    required String operatorId,
  });

  Future<DepositRefundDecision> evaluateDepositRefund(
    String bookingId, {
    DateTime? today,
  });

  Future<void> refundDeposit({
    required String bookingId,
    required String operatorId,
    String? reason,
  });

  // ---------- 核销 ----------
  /// 结算在同一个事务里完成：扣批次 + 写流水 + 落单据，任一步失败全部回滚
  Future<SettlementResult> settle(SettlementRequest request);

  // ---------- 报表 ----------
  Future<DailyReport> dailyReport(DateTime bizDate);
}
