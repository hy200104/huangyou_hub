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
