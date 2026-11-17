import 'channel.dart';

/// 模拟通道的账单：直接由调用方注入（联调时用本地支付单生成）
typedef MockBillProvider = List<BillRow> Function(DateTime day);

/// 模拟通道：本地联调用，不产生真实资金。
///
/// 只有后台把 `pay_mock_enabled` 设为 1 时才可用，生产环境默认关闭。
/// 它完整走一遍「下单 → 出二维码 → 回调 → 入账」的流程，
/// 用来验证订单状态机、幂等、掉单补偿、对账这些逻辑，不碰真钱。
class MockChannel extends PayChannel {
  MockChannel({required this.enabled, required this.baseUrl, this.billProvider});

  final bool enabled;
  final String baseUrl;
  final MockBillProvider? billProvider;

  @override
  String get code => 'mock';

  @override
  bool get ready => enabled;

  @override
  Future<PayIntent> create({
    required String outTradeNo,
    required int amountCents,
    required String subject,
    required String notifyUrl,
  }) async {
    if (!enabled) {
      throw PayChannelException('mock_disabled', '模拟支付未开启，请在后台打开或配置真实渠道');
    }
    return PayIntent(
      outTradeNo: outTradeNo,
      // 前端把这个 URL 画成二维码；手机扫开就是一键"付款成功"
      qrContent: '$baseUrl/pay/mock/$outTradeNo',
      expireAt: DateTime.now().add(const Duration(minutes: 15)),
    );
  }

  @override
  Future<PayQuery> query(String outTradeNo) async =>
      PayQuery(state: PayState.pending, paidAmountCents: 0);

  @override
  Future<PayCallback?> verifyCallback({
    required Map<String, String> headers,
    required String body,
  }) async =>
      null;

  @override
  Future<RefundResult> refund({
    required String outTradeNo,
    required String outRefundNo,
    required int refundCents,
    required int totalCents,
    String reason = '',
  }) async {
    if (!enabled) {
      throw PayChannelException('mock_disabled', '模拟支付未开启');
    }
    // 模拟通道直接成功，退款单号回显出来便于核对
    return RefundResult(ok: true, refundId: 'MOCKREFUND-$outRefundNo');
  }

  @override
  Future<List<BillRow>> downloadBill(DateTime day) async {
    if (!enabled) throw PayChannelException('mock_disabled', '模拟支付未开启');
    return billProvider?.call(day) ?? <BillRow>[];
  }
}
