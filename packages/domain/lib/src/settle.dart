import 'errors.dart';
import 'pay_channel.dart';
import 'times_batch.dart';

/// 结算模式：定尾 / 全款 二选一（数据库层面也强制，见 schema.sql）
enum SettleMode {
  /// 定尾：先收定金，核销时补尾款
  depositBalance,

  /// 全款：无定金，一次性付清
  full,
}

/// 一次核销的输入
class SettlementRequest {
  const SettlementRequest({
    required this.listAmountCents,
    required this.mode,
    required this.today,
    this.batches = const [],
    this.discountCents = 0,
    this.depositPaidCents = 0,
    this.depositAppliedCents = 0,
    this.timesNeeded = 0,
    this.cashAmountCents = 0,
    this.serviceId,
    this.bookingId,
    this.memberId,
    this.customerName,
    this.customerPhone,
    this.payChannel = PayChannel.cash,
    this.items = const [],
    this.timesCountsAsRevenue = true,
  });

  /// 消费明细原价合计
  final int listAmountCents;

  final SettleMode mode;

  /// 次卡核销时次数是否计入本次营业额。
  ///
  /// 默认 true（次数折抵算作收入，冲抵应收）。
  /// 设为 false 时：纯扣次数、不产生营业额——适用「钱在充值时已收，
  /// 核销只是消费次数」的口径。
  final bool timesCountsAsRevenue;

  /// 该会员当前所有批次（引擎自己挑可用的、按先到期先用扣）。
  /// [LocalRepository] 会忽略传入值，改为从数据库读权威数据。
  final List<TimesBatch> batches;

  final DateTime today;

  final int discountCents;

  /// 该预约实际收到的定金
  final int depositPaidCents;

  /// 本次核销要抵扣的定金
  final int depositAppliedCents;

  /// 本次要扣的次数
  final int timesNeeded;

  /// 现金/微信/支付宝补差
  final int cashAmountCents;

  /// 用于匹配批次的适用范围
  final String? serviceId;

  /// 关联预约（定尾模式）；散客直接到店为 null
  final String? bookingId;

  final String? memberId;

  final String? customerName;

  final String? customerPhone;

  /// 现金/微信等补差走的通道
  final PayChannel payChannel;

  /// 消费明细（用于落 settlement_item）
  final List<SettlementLine> items;
}

/// 消费明细的一行（对应 settlement_item）
class SettlementLine {
  const SettlementLine({
    required this.nameSnapshot,
    required this.qty,
    required this.unitPriceCents,
    this.serviceItemId,
    this.timesCost = 0,
  });

  final String? serviceItemId;
  final String nameSnapshot;
  final int qty;
  final int unitPriceCents;

  /// 本行扣了几次
  final int timesCost;

  int get amountCents => qty * unitPriceCents;
}

/// 一次扣次的分配结果（对应一条 card_txn）
class TimesAllocation {
  const TimesAllocation({
    required this.batchId,
    required this.times,
    required this.unitValueCents,
  });

  final String batchId;
  final int times;
  final int unitValueCents;

  int get amountCents => times * unitValueCents;
}

/// 核销结果，字段与 settlement / payment_record 表一一对应
class SettlementResult {
  const SettlementResult({
    required this.listAmountCents,
    required this.discountCents,
    required this.totalAmountCents,
    required this.depositAppliedCents,
    required this.dueAmountCents,
    required this.timesUsed,
    required this.timesValueCents,
    required this.cashAmountCents,
    required this.paidAmountCents,
    required this.allocations,
    required this.updatedBatches,
  });

  /// 原价
  final int listAmountCents;

  /// 折扣
  final int discountCents;

  /// 营业收入 = 原价 − 折扣（核销口径，这才是"今天赚了多少"）
  final int totalAmountCents;

  /// 定金抵扣
  final int depositAppliedCents;

  /// 本次应收 = 营业收入 − 定金抵扣
  final int dueAmountCents;

  /// 扣了几次
  final int timesUsed;

  /// 次数折抵金额
  final int timesValueCents;

  /// 现金/微信补差
  final int cashAmountCents;

  /// 本次实收 = 次数折抵 + 现金
  final int paidAmountCents;

  /// 逐批次的扣减明细
  final List<TimesAllocation> allocations;

  /// 扣减后的批次，可直接覆盖落库
  final List<TimesBatch> updatedBatches;
}

/// 核销前的预览，给 UI 用（不抛异常）
class SettlementPreview {
  const SettlementPreview({
    required this.totalAmountCents,
    required this.dueAmountCents,
    required this.availableTimes,
    required this.timesValueCents,
    required this.shortfallTimes,
    required this.suggestedCashCents,
  });

  final int totalAmountCents;
  final int dueAmountCents;

  /// 会员当前可用于本单的次数
  final int availableTimes;

  /// 这些次数折抵多少金额
  final int timesValueCents;

  /// 次数不够还差几次（0 = 够用）
  final int shortfallTimes;

  /// 还需要现金补多少（可能为负 = 次数折抵超额，应减少扣次）
  final int suggestedCashCents;
}

/// 核销引擎：纯计算，无副作用
abstract final class SettlementEngine {
  /// 校验金额勾稽关系，返回营业收入
  static int _validateAmounts(SettlementRequest r) {
    if (r.listAmountCents < 0) {
      throw const DomainException(DomainErrorCode.negativeAmount, '原价不能为负');
    }
    if (r.discountCents < 0) {
      throw const DomainException(DomainErrorCode.negativeAmount, '折扣不能为负');
    }
    if (r.discountCents > r.listAmountCents) {
      throw DomainException(
        DomainErrorCode.discountExceeds,
        '折扣 ${_y(r.discountCents)} 元超过原价 ${_y(r.listAmountCents)} 元',
      );
    }

    final total = r.listAmountCents - r.discountCents;

    if (r.mode == SettleMode.full) {
      if (r.depositAppliedCents != 0) {
        throw const DomainException(
            DomainErrorCode.depositExceeds, '全款模式不允许抵扣定金');
      }
    } else {
      if (r.depositAppliedCents > r.depositPaidCents) {
        throw DomainException(
          DomainErrorCode.depositExceeds,
          '抵扣定金 ${_y(r.depositAppliedCents)} 元超过已收定金 ${_y(r.depositPaidCents)} 元',
        );
      }
      if (r.depositAppliedCents > total) {
        throw DomainException(
          DomainErrorCode.depositExceeds,
          '抵扣定金 ${_y(r.depositAppliedCents)} 元超过本次应收 ${_y(total)} 元',
        );
      }
    }

    if (r.timesNeeded < 0) {
      throw const DomainException(DomainErrorCode.negativeAmount, '扣次不能为负');
    }
    if (r.cashAmountCents < 0) {
      throw const DomainException(DomainErrorCode.negativeAmount, '补差金额不能为负');
    }
    return total;
  }

  /// 只挑今天可用、且适用于本服务项目的批次，按先到期先用排序
  static List<TimesBatch> usableBatches(SettlementRequest r) {
    return TimesBatch.sortForConsumption(
      r.batches.where((b) => b.isUsableOn(r.today, serviceId: r.serviceId)),
    );
  }

  static int availableTimes(SettlementRequest r) =>
      usableBatches(r).fold(0, (s, b) => s + b.remainingTimes);

  /// 核销前预览：算给客人看，不抛异常
  static SettlementPreview preview(SettlementRequest r) {
    final total = r.listAmountCents - r.discountCents;
    final due = total - r.depositAppliedCents;
    final usable = usableBatches(r);

    var taken = 0;
    var value = 0;
    for (final b in usable) {
      if (taken >= r.timesNeeded) break;
      final n = (r.timesNeeded - taken) < b.remainingTimes
          ? (r.timesNeeded - taken)
          : b.remainingTimes;
      taken += n;
      value += n * b.unitValueCents;
    }

    return SettlementPreview(
      totalAmountCents: total,
      dueAmountCents: due,
      availableTimes: usable.fold(0, (s, b) => s + b.remainingTimes),
      timesValueCents: value,
      shortfallTimes: r.timesNeeded - taken,
      suggestedCashCents: due - value,
    );
  }

  /// 执行核销。所有校验不通过都会抛 [DomainException]，
  /// 调用方在同一个数据库事务里执行，异常即回滚。
  static SettlementResult settle(SettlementRequest r) {
    final total = _validateAmounts(r);
    final due = total - r.depositAppliedCents;

    // ---- 扣次：先到期先用，逐批扣 ----
    final allocations = <TimesAllocation>[];
    final updated = <String, TimesBatch>{};
    var remainingToTake = r.timesNeeded;

    for (final b in usableBatches(r)) {
      if (remainingToTake <= 0) break;
      final take =
          remainingToTake < b.remainingTimes ? remainingToTake : b.remainingTimes;
      allocations.add(TimesAllocation(
        batchId: b.id,
        times: take,
        unitValueCents: b.unitValueCents,
      ));
      updated[b.id] = b.consume(take);
      remainingToTake -= take;
    }

    if (remainingToTake > 0) {
      final avail = availableTimes(r);
      throw DomainException(
        DomainErrorCode.timesInsufficient,
        '会员可用次数不足：需要 ${r.timesNeeded} 次，只有 $avail 次',
        detail: {'needed': r.timesNeeded, 'available': avail},
      );
    }

    final timesValue =
        allocations.fold(0, (s, a) => s + a.amountCents);

    // 纯次卡核销：不涉及金额，跳过勾稽，营业额记 0
    if (!r.timesCountsAsRevenue) {
      if (r.cashAmountCents != 0 || r.depositAppliedCents != 0) {
        throw const DomainException(
          DomainErrorCode.amountMismatch,
          '次卡核销不能同时收现金或用定金抵扣',
        );
      }
      // paid 仍等于「次数价值」，满足库表 CHECK(times_value + cash = paid)；
      // 但 total（营业收入）为 0 —— 次卡核销不再产生营业额。
      return SettlementResult(
        listAmountCents: 0,
        discountCents: 0,
        totalAmountCents: 0,
        depositAppliedCents: 0,
        dueAmountCents: 0,
        timesUsed: r.timesNeeded,
        timesValueCents: timesValue,
        cashAmountCents: 0,
        paidAmountCents: timesValue,
        allocations: allocations,
        updatedBatches: updated.values.toList(),
      );
    }

    if (timesValue > due) {
      throw DomainException(
        DomainErrorCode.timesValueExceedsDue,
        '次数折抵 ${_y(timesValue)} 元超过本次应收 ${_y(due)} 元，请减少扣次',
        detail: {'timesValue': timesValue, 'due': due},
      );
    }

    final paid = timesValue + r.cashAmountCents;
    if (paid != due) {
      final diff = due - paid;
      throw DomainException(
        DomainErrorCode.amountMismatch,
        diff > 0
            ? '还差 ${_y(diff)} 元未收'
            : '多收 ${_y(-diff)} 元，请核对',
        detail: {'due': due, 'paid': paid, 'diff': diff},
      );
    }

    return SettlementResult(
      listAmountCents: r.listAmountCents,
      discountCents: r.discountCents,
      totalAmountCents: total,
      depositAppliedCents: r.depositAppliedCents,
      dueAmountCents: due,
      timesUsed: r.timesNeeded,
      timesValueCents: timesValue,
      cashAmountCents: r.cashAmountCents,
      paidAmountCents: paid,
      allocations: allocations,
      updatedBatches: updated.values.toList(),
    );
  }

  static String _y(int cents) => (cents / 100).toStringAsFixed(2);
}
