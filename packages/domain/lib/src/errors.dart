/// 业务规则被违反时抛出。UI 层捕获后直接展示 [message]（已是对店员友好的中文）。
class DomainException implements Exception {
  const DomainException(this.code, this.message, {this.detail});

  /// 机器可读的错误码，用于 UI 分支或日志聚合
  final String code;

  /// 给人看的中文说明
  final String message;

  /// 可选的补充信息（如差额多少分）
  final Map<String, Object?>? detail;

  @override
  String toString() => 'DomainException($code): $message';
}

/// 错误码集中定义，避免各处拼字符串
abstract final class DomainErrorCode {
  static const negativeAmount = 'negative_amount';
  static const zeroTimes = 'zero_times';
  static const discountExceeds = 'discount_exceeds';
  static const depositExceeds = 'deposit_exceeds';
  static const depositNotPaid = 'deposit_not_paid';
  static const amountMismatch = 'amount_mismatch';
  static const timesInsufficient = 'times_insufficient';
  static const timesValueExceedsDue = 'times_value_exceeds_due';
  static const batchScopeMismatch = 'batch_scope_mismatch';
  static const rechargeAlreadyConsumed = 'recharge_already_consumed';
  static const depositAlreadyRefunded = 'deposit_already_refunded';
  static const nothingToRefund = 'nothing_to_refund';
}
