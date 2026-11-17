import 'dart:convert';

/// 支付渠道统一接口。
///
/// 加新渠道（微信/支付宝/云闪付/银行）只要实现这个类，
/// 业务代码和订单状态机一行都不用改。
abstract class PayChannel {
  /// 渠道标识，落库用：wechat / alipay / mock
  String get code;

  /// 是否已配置齐全（凭证缺一律返回 false，前端据此隐藏选项）
  bool get ready;

  /// 下单，返回二维码内容（前端渲染成 QR）
  Future<PayIntent> create({
    required String outTradeNo,
    required int amountCents,
    required String subject,
    required String notifyUrl,
  });

  /// 主动查单（掉单补偿用）
  Future<PayQuery> query(String outTradeNo);

  /// 回调验签：返回验签通过的订单号，失败返回 null
  Future<PayCallback?> verifyCallback({
    required Map<String, String> headers,
    required String body,
  });

  /// 退款（全额或部分）。金额单位分。
  Future<RefundResult> refund({
    required String outTradeNo,
    required String outRefundNo,
    required int refundCents,
    required int totalCents,
    String reason = '',
  });

  /// 下载某天的对账单（逐笔），用于和本地账目核对
  Future<List<BillRow>> downloadBill(DateTime day);
}

class RefundResult {
  RefundResult({required this.ok, required this.refundId, this.message});

  final bool ok;
  final String refundId;
  final String? message;
}

/// 渠道账单里的一行
class BillRow {
  BillRow({
    required this.outTradeNo,
    required this.transactionId,
    required this.amountCents,
    this.refundedCents = 0,
    this.paidAt,
  });

  final String outTradeNo;
  final String transactionId;
  final int amountCents;
  final int refundedCents;
  final String? paidAt;
}

class PayIntent {
  PayIntent({required this.outTradeNo, required this.qrContent, required this.expireAt});

  final String outTradeNo;

  /// 二维码里放的内容（微信是 weixin://wxpay/... 链接，支付宝是 https 收银台链接）
  final String qrContent;
  final DateTime expireAt;
}

enum PayState { pending, paid, closed, refunded }

class PayQuery {
  PayQuery({required this.state, required this.paidAmountCents, this.transactionId, this.paidAt});

  final PayState state;
  final int paidAmountCents;
  final String? transactionId;
  final String? paidAt;
}

class PayCallback {
  PayCallback({
    required this.outTradeNo,
    required this.transactionId,
    required this.paidAmountCents,
    this.paidAt,
    this.raw = const {},
  });

  final String outTradeNo;
  final String transactionId;
  final int paidAmountCents;
  final String? paidAt;
  final Map<String, dynamic> raw;
}

/// 渠道未配置或调用失败
class PayChannelException implements Exception {
  PayChannelException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'PayChannelException($code): $message';
}

/// 生成商户订单号：业务前缀 + 时间 + 随机
String newOutTradeNo(String prefix) {
  final t = DateTime.now();
  final stamp = '${t.year}${t.month.toString().padLeft(2, '0')}'
      '${t.day.toString().padLeft(2, '0')}'
      '${t.hour.toString().padLeft(2, '0')}'
      '${t.minute.toString().padLeft(2, '0')}'
      '${t.second.toString().padLeft(2, '0')}';
  final rnd = (t.microsecond % 10000).toString().padLeft(4, '0');
  return '$prefix$stamp$rnd';
}

/// 常见时间格式：微信是 RFC3339，支付宝是 yyyy-MM-dd HH:mm:ss
String rfc3339(DateTime t) => t.toUtc().toIso8601String();
String ymdhms(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:'
    '${t.second.toString().padLeft(2, '0')}';

String jsonBody(Map<String, dynamic> m) => jsonEncode(m);
