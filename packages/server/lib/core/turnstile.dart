import 'dart:convert';
import 'dart:io';

/// Cloudflare Turnstile 人机校验。
///
/// 设计原则：
///   * 没配置密钥 → 直接放行（本地开发、还没开通时不能把注册流程卡死）
///   * 配置了密钥 → 必须带 token 且校验通过
///   * 校验服务连不上时 **放行** 而不是拒绝：宁可少拦一次机器人，
///     也不要让所有真实顾客都充不了值
typedef TurnstileVerifier = Future<bool> Function(String token, String? remoteIp);

Future<bool> _realVerify(String token, String? remoteIp) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    final req = await client.postUrl(
      Uri.parse('https://challenges.cloudflare.com/turnstile/v0/siteverify'),
    );
    req.headers.contentType = ContentType('application', 'x-www-form-urlencoded');
    final body = <String, String>{
      'secret': _secret!,
      'response': token,
      if (remoteIp != null && remoteIp.isNotEmpty) 'remoteip': remoteIp,
    };
    req.write(body.entries
        .map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&'));
    final res = await req.close().timeout(const Duration(seconds: 8));
    final text = await res.transform(utf8.decoder).join();
    final json = jsonDecode(text) as Map<String, dynamic>;
    return json['success'] == true;
  } catch (e) {
    stderr.writeln('[Turnstile] 校验请求失败，按放行处理: $e');
    return true;
  } finally {
    client.close(force: true);
  }
}

String? _secret;

class Turnstile {
  /// 测试里可以替换成假实现
  static TurnstileVerifier verifier = _realVerify;

  static void configure({String? secret}) => _secret = (secret?.isEmpty ?? true) ? null : secret;

  static bool get enabled => _secret != null;

  static Future<bool> verify(String token, String? remoteIp) =>
      verifier(token, remoteIp);
}
