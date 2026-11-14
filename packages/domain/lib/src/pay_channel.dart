/// 收款通道（外部资金）。
///
/// 会员次数是内部核销，不是资金通道，所以不在这里——
/// 它在 payment_record 里表现为 channel='member_times' + is_external=0。
enum PayChannel {
  cash('cash'),
  wechat('wechat'),
  alipay('alipay'),
  pos('pos'),
  transfer('transfer');

  const PayChannel(this.dbValue);

  /// 与 schema.sql 中 payment_record.channel 的取值一致
  final String dbValue;

  static PayChannel fromDb(String v) =>
      PayChannel.values.firstWhere((e) => e.dbValue == v);

  String get label => switch (this) {
        PayChannel.cash => '现金',
        PayChannel.wechat => '微信',
        PayChannel.alipay => '支付宝',
        PayChannel.pos => '刷卡',
        PayChannel.transfer => '转账',
      };
}
