import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

import 'channel.dart';

/// 支付宝当面付（扫码支付）通道。
///
/// 依赖后台配置：alipay_app_id / alipay_private_key（应用私钥 PEM）/
///             alipay_public_key（支付宝公钥 PEM，验签用）
///
/// ⚠️ 状态：按官方开放平台规范实现，**尚未对真实应用联调**。
///    凭证到位后先用 0.01 元跑通：下单 → 扫码 → 回调 → 查单 → 退款。
class AlipayChannel extends PayChannel {
  AlipayChannel({
    required this.appId,
    required this.privateKeyPem,
    required this.publicKeyPem,
    this.gateway = 'https://openapi.alipay.com/gateway.do',
  });

  final String appId;
  final String privateKeyPem;
  final String publicKeyPem;
  final String gateway;

  @override
  String get code => 'alipay';

  @override
  bool get ready =>
      appId.isNotEmpty && privateKeyPem.isNotEmpty && publicKeyPem.isNotEmpty;

  @override
  Future<PayIntent> create({
    required String outTradeNo,
    required int amountCents,
    required String subject,
    required String notifyUrl,
  }) async {
    if (!ready) {
      throw PayChannelException('alipay_not_configured', '支付宝还没配置应用 ID 与密钥');
    }
    final biz = jsonEncode({
      'out_trade_no': outTradeNo,
      'total_amount': (amountCents / 100).toStringAsFixed(2),
      'subject': subject,
      'timeout_express': '15m',
    });
    final resp = await _call('alipay.trade.precreate', biz, notifyUrl);
    final qr = resp['qr_code'] as String?;
    if (qr == null || qr.isEmpty) {
      throw PayChannelException('alipay_no_qr', '支付宝没有返回二维码链接：${resp['sub_msg'] ?? resp}');
    }
    return PayIntent(
      outTradeNo: outTradeNo,
      qrContent: qr,
      expireAt: DateTime.now().add(const Duration(minutes: 15)),
    );
  }

  @override
  Future<PayQuery> query(String outTradeNo) async {
    if (!ready) throw PayChannelException('alipay_not_configured', '支付宝还没配置');
    final biz = jsonEncode({'out_trade_no': outTradeNo});
    final resp = await _call('alipay.trade.query', biz, null);
    final state = switch (resp['trade_status']) {
      'TRADE_SUCCESS' || 'TRADE_FINISHED' => PayState.paid,
      'TRADE_CLOSED' => PayState.closed,
      _ => PayState.pending,
    };
    final yuan = double.tryParse('${resp['total_amount'] ?? 0}') ?? 0;
    return PayQuery(
      state: state,
      paidAmountCents: (yuan * 100).round(),
      transactionId: resp['trade_no']?.toString(),
      paidAt: resp['send_pay_date']?.toString(),
    );
  }

  @override
  Future<PayCallback?> verifyCallback({
    required Map<String, String> headers,
    required String body,
  }) async {
    // 支付宝异步通知是 form-urlencoded，参数里的 sign / sign_type 需要剔除后验签
    final params = Uri.splitQueryString(body);
    final sign = params.remove('sign');
    final signType = params.remove('sign_type') ?? 'RSA2';
    if (sign == null) return null;
    if (!_verify(params, sign, signType)) return null;
    if (params['trade_status'] != 'TRADE_SUCCESS' && params['trade_status'] != 'TRADE_FINISHED') {
      return null;
    }
    final yuan = double.tryParse(params['total_amount'] ?? '0') ?? 0;
    return PayCallback(
      outTradeNo: params['out_trade_no'] ?? '',
      transactionId: params['trade_no'] ?? '',
      paidAmountCents: (yuan * 100).round(),
      paidAt: params['gmt_payment'],
      raw: params,
    );
  }

  @override
  Future<RefundResult> refund({
    required String outTradeNo,
    required String outRefundNo,
    required int refundCents,
    required int totalCents,
    String reason = '',
  }) async {
    if (!ready) throw PayChannelException('alipay_not_configured', '支付宝还没配置');
    final biz = jsonEncode({
      'out_trade_no': outTradeNo,
      'refund_amount': (refundCents / 100).toStringAsFixed(2),
      'out_request_no': outRefundNo,
      'refund_reason': reason.isEmpty ? '用户申请退款' : reason,
    });
    final resp = await _call('alipay.trade.refund', biz, null);
    final code = resp['code']?.toString() ?? '';
    final ok = code == '10000' && resp['fund_change'] == 'Y';
    return RefundResult(
      ok: ok,
      refundId: resp['trade_no']?.toString() ?? outRefundNo,
      message: resp['msg']?.toString(),
    );
  }

  @override
  Future<List<BillRow>> downloadBill(DateTime day) async {
    if (!ready) throw PayChannelException('alipay_not_configured', '支付宝还没配置');
    final ymd = '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    // 先要下载地址，再拉 zip 账单
    final biz = jsonEncode({
      'bill_type': 'trade',
      'bill_date': ymd,
    });
    final resp = await _call('alipay.data.dataservice.bill.downloadurl.query', biz, null);
    final url = resp['bill_download_url']?.toString();
    if (url == null || url.isEmpty) return [];

    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(url));
      final r = await req.close();
      final bytes = await r.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
      if (r.statusCode >= 300) {
        throw PayChannelException('alipay_bill_${r.statusCode}', '账单下载失败');
      }
      // 官方账单是 zip 包，里面是 GBK 的 CSV；这里只处理未压缩的兜底情况
      final text = utf8.decode(bytes, allowMalformed: true);
      return _parseAlipayBill(text);
    } finally {
      client.close(force: true);
    }
  }

  List<BillRow> _parseAlipayBill(String csv) {
    final out = <BillRow>[];
    for (final raw in csv.split('\n')) {
      final line = raw.trim();
      if (!line.startsWith('20')) continue;
      final cols = line.split(',').map((c) => c.trim().replaceAll('#', '')).toList();
      if (cols.length < 12) continue;
      // 支付宝明细列：交易号,商户订单号,业务类型,商品名称,创建时间,完成时间,门店编号,门店名称,操作员,终端号,对方账户,订单金额,...
      final tradeNo = cols[0];
      final outTradeNo = cols[1];
      if (outTradeNo.isEmpty) continue;
      final amount = double.tryParse(cols[11]) ?? 0;
      final refund = cols.length > 12 ? (double.tryParse(cols[12]) ?? 0) : 0;
      out.add(BillRow(
        outTradeNo: outTradeNo,
        transactionId: tradeNo,
        amountCents: (amount * 100).round(),
        refundedCents: (refund * 100).round(),
        paidAt: cols[5].isEmpty ? null : cols[5],
      ));
    }
    return out;
  }

  // ---------------- 内部实现 ----------------

  Future<Map<String, dynamic>> _call(String method, String bizContent, String? notifyUrl) async {
    final params = <String, String>{
      'app_id': appId,
      'method': method,
      'format': 'JSON',
      'charset': 'utf-8',
      'sign_type': 'RSA2',
      'timestamp': _ts(),
      'version': '1.0',
      'biz_content': bizContent,
      if (notifyUrl != null) 'notify_url': notifyUrl,
    };
    params['sign'] = _sign(params);

    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse(gateway));
      req.headers.set('content-type', 'application/x-www-form-urlencoded;charset=utf-8');
      req.write(params.entries
          .map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
          .join('&'));
      final resp = await req.close();
      final text = await resp.transform(utf8.decoder).join();
      final json = jsonDecode(text) as Map<String, dynamic>;
      final key = '${method.replaceAll('.', '_')}_response';
      return (json[key] as Map?)?.cast<String, dynamic>() ?? json;
    } finally {
      client.close(force: true);
    }
  }

  String _ts() {
    final t = DateTime.now();
    return '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:'
        '${t.second.toString().padLeft(2, '0')}';
  }

  /// 待签名串：参数按字典序拼接 k=v&k=v（跳过空值与 sign）
  String _signContent(Map<String, String> params) {
    final keys = params.keys.where((k) => k != 'sign' && params[k]!.isNotEmpty).toList()..sort();
    return keys.map((k) => '$k=${params[k]}').join('&');
  }

  String _sign(Map<String, String> params) {
    final content = utf8.encode(_signContent(params));
    final key = _parsePrivateKey(privateKeyPem);
    final signer = Signer('SHA-256/RSA')..init(true, PrivateKeyParameter<RSAPrivateKey>(key));
    final sig = signer.generateSignature(Uint8List.fromList(content)) as RSASignature;
    return base64Encode(sig.bytes);
  }

  bool _verify(Map<String, String> params, String sign, String signType) {
    try {
      final content = utf8.encode(_signContent(params));
      final key = _parsePublicKey(publicKeyPem);
      final sig = RSASignature(base64Decode(sign));
      final verifier = Signer('SHA-256/RSA')..init(false, PublicKeyParameter<RSAPublicKey>(key));
      return verifier.verifySignature(Uint8List.fromList(content), sig);
    } catch (_) {
      return false;
    }
  }

  RSAPrivateKey _parsePrivateKey(String pem) {
    final b64 = pem.replaceAll(RegExp(r'-----(BEGIN|END)[^-]+-----'), '').replaceAll(RegExp(r'\s'), '');
    final seq = ASN1Parser(base64Decode(b64)).nextObject() as ASN1Sequence;
    final el = seq.elements!;
    BigInt intAt(int i) => (el[i] as ASN1Integer).integer!;
    return RSAPrivateKey(intAt(1), intAt(3), intAt(4), intAt(5));
  }

  RSAPublicKey _parsePublicKey(String pem) {
    final b64 = pem.replaceAll(RegExp(r'-----(BEGIN|END)[^-]+-----'), '').replaceAll(RegExp(r'\s'), '');
    final seq = ASN1Parser(base64Decode(b64)).nextObject() as ASN1Sequence;
    // 公钥结构：SEQUENCE { modulus INTEGER, publicExponent INTEGER }
    final el = seq.elements!;
    final n = (el[0] as ASN1Integer).integer!;
    final e = (el[1] as ASN1Integer).integer!;
    return RSAPublicKey(n, e);
  }
}
