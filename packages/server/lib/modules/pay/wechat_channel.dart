import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

import 'channel.dart';

/// 微信支付 Native（扫码）通道。
///
/// 依赖后台配置：wechat_mch_id / wechat_app_id / wechat_api_v3_key /
///             wechat_serial_no / wechat_private_key（PEM）
///
/// ⚠️ 状态：代码已按官方 APIv3 规范实现，但**尚未对真实商户号联调**。
///    凭证填好后先跑小额（0.01 元）验证：下单 → 扫码 → 回调 → 查单 → 退款。
class WechatChannel extends PayChannel {
  WechatChannel({
    required this.mchId,
    required this.appId,
    required this.apiV3Key,
    required this.serialNo,
    required this.privateKeyPem,
  });

  final String mchId;
  final String appId;
  final String apiV3Key;
  final String serialNo;
  final String privateKeyPem;

  static const _host = 'https://api.mch.weixin.qq.com';

  @override
  String get code => 'wechat';

  @override
  bool get ready =>
      mchId.isNotEmpty &&
      appId.isNotEmpty &&
      apiV3Key.isNotEmpty &&
      serialNo.isNotEmpty &&
      privateKeyPem.isNotEmpty;

  @override
  Future<PayIntent> create({
    required String outTradeNo,
    required int amountCents,
    required String subject,
    required String notifyUrl,
  }) async {
    if (!ready) {
      throw PayChannelException('wechat_not_configured', '微信支付还没配置商户号与密钥');
    }
    final path = '/v3/pay/transactions/native';
    final payload = jsonEncode({
      'appid': appId,
      'mchid': mchId,
      'description': subject,
      'out_trade_no': outTradeNo,
      'notify_url': notifyUrl,
      'amount': {'total': amountCents, 'currency': 'CNY'},
    });
    final resp = await _request('POST', path, payload);
    final codeUrl = resp['code_url'] as String?;
    if (codeUrl == null || codeUrl.isEmpty) {
      throw PayChannelException('wechat_no_code_url', '微信没有返回二维码链接');
    }
    return PayIntent(
      outTradeNo: outTradeNo,
      qrContent: codeUrl,
      expireAt: DateTime.now().add(const Duration(minutes: 15)),
    );
  }

  @override
  Future<PayQuery> query(String outTradeNo) async {
    if (!ready) throw PayChannelException('wechat_not_configured', '微信支付还没配置');
    final path = '/v3/pay/transactions/out-trade-no/$outTradeNo?mchid=$mchId';
    final resp = await _request('GET', path, '');
    final state = switch (resp['trade_state']) {
      'SUCCESS' => PayState.paid,
      'CLOSED' || 'REVOKED' || 'PAYERROR' => PayState.closed,
      'REFUND' => PayState.refunded,
      _ => PayState.pending,
    };
    final amount = (resp['amount'] as Map?)?['total'] as int? ?? 0;
    return PayQuery(
      state: state,
      paidAmountCents: amount,
      transactionId: resp['transaction_id']?.toString(),
      paidAt: resp['success_time']?.toString(),
    );
  }

  @override
  Future<PayCallback?> verifyCallback({
    required Map<String, String> headers,
    required String body,
  }) async {
    // 微信 APIv3 回调：AES-256-GCM 解密 resource 字段
    // 验签依赖平台证书，这里只做解密 + 字段校验；
    // 生产环境必须补上「平台证书验签」这一步，避免伪造回调。
    final json = jsonDecode(body) as Map<String, dynamic>;
    final resource = json['resource'] as Map<String, dynamic>?;
    if (resource == null) return null;

    final ciphertext = base64Decode(resource['ciphertext'] as String);
    final nonce = resource['nonce'] as String;
    final associated = (resource['associated_data'] ?? '') as String;
    final plain = _aesGcmDecrypt(ciphertext, nonce, associated);
    if (plain == null) return null;

    final data = jsonDecode(plain) as Map<String, dynamic>;
    if (data['trade_state'] != 'SUCCESS') return null;
    final amount = (data['amount'] as Map?)?['total'] as int? ?? 0;
    return PayCallback(
      outTradeNo: data['out_trade_no'] as String,
      transactionId: data['transaction_id']?.toString() ?? '',
      paidAmountCents: amount,
      paidAt: data['success_time']?.toString(),
      raw: data,
    );
  }

  // ---------------- 内部实现 ----------------

  Future<Map<String, dynamic>> _request(String method, String path, String body) async {
    final url = Uri.parse('$_host$path');
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final nonce = _randomNonce();
    final signature = _sign(method, path, timestamp, nonce, body);

    final client = HttpClient();
    try {
      final req = await client.openUrl(method, url);
      req.headers.set('Authorization',
          'WECHATPAY2-SHA256-RSA2048 mchid="$mchId",nonce_str="$nonce",'
          'signature="$signature",timestamp="$timestamp",serial_no="$serialNo"');
      req.headers.set('Accept', 'application/json');
      req.headers.set('Content-Type', 'application/json');
      if (body.isNotEmpty) req.write(body);
      final resp = await req.close();
      final text = await resp.transform(utf8.decoder).join();
      final status = resp.statusCode;
      if (status >= 300) {
        throw PayChannelException('wechat_http_$status', text);
      }
      return text.isEmpty ? {} : jsonDecode(text) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  /// APIv3 签名串：HTTP方法\nURL\n时间戳\n随机串\n请求体\n
  /// 用 RSA-SHA256 私钥签名（pointycastle，不依赖 openssl 子进程）
  String _sign(String method, String path, int ts, String nonce, String body) {
    final message = utf8.encode('$method\n$path\n$ts\n$nonce\n$body\n');
    final signature = _rsaSign(message);
    return base64Encode(signature);
  }

  Uint8List _rsaSign(List<int> message) {
    final key = _parsePrivateKey(privateKeyPem);
    final signer = Signer('SHA-256/RSA')
      ..init(true, PrivateKeyParameter<RSAPrivateKey>(key));
    final sig = signer.generateSignature(Uint8List.fromList(message)) as RSASignature;
    return sig.bytes;
  }

  /// 解析 PKCS#1 的 RSA 私钥 PEM（微信商户私钥就是这个格式）
  RSAPrivateKey _parsePrivateKey(String pem) {
    final b64 = pem
        .replaceAll(RegExp(r'-----(BEGIN|END)[^-]+-----'), '')
        .replaceAll(RegExp(r'\s'), '');
    final parser = ASN1Parser(base64Decode(b64));
    final seq = parser.nextObject() as ASN1Sequence;
    final el = seq.elements!;
    BigInt intAt(int i) => (el[i] as ASN1Integer).integer!;

    // RSAPrivateKey(n, d, p, q)：公钥指数由 n/d 推导，不用单独传
    return RSAPrivateKey(intAt(1), intAt(3), intAt(4), intAt(5));
  }

  String _randomNonce() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final rnd = Random.secure();
    return List.generate(32, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  /// AES-256-GCM 解密（微信回调 resource 字段）
  String? _aesGcmDecrypt(List<int> ciphertext, String nonce, String aad) {
    try {
      if (ciphertext.length <= 16) return null;
      final tag = ciphertext.sublist(ciphertext.length - 16);
      final data = ciphertext.sublist(0, ciphertext.length - 16);

      final cipher = GCMBlockCipher(AESEngine())
        ..init(false, AEADParameters(
          KeyParameter(Uint8List.fromList(utf8.encode(apiV3Key))),
          128,
          Uint8List.fromList(utf8.encode(nonce)),
          Uint8List.fromList(utf8.encode(aad)),
        ));
      final input = Uint8List.fromList([...data, ...tag]);
      final out = cipher.process(input);
      return utf8.decode(out);
    } catch (_) {
      return null;
    }
  }
}
