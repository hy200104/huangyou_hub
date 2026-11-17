import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../core/turnstile.dart';
import '../../src/auth.dart';

/// 进站人机验证（Cloudflare Turnstile）。
///
/// 位置从「充值下单时」挪到了「第一次进首页时」：
/// 通过一次发一张签名票据（cookie），有效期内不再重复打扰。
///
/// 开关 `turnstile_enabled`：
///   * 0 = 关闭（默认）。首页直接进，不弹验证
///   * 1 = 开启。没票据就要求过一次 Turnstile
/// 密钥没配时不弹（否则谁也别想进站）。
void mountHumanGateApi(Router router, AppContext ctx) {
  final db = ctx.db;

  String cfg(String key) => (configOf(db, key) ?? '').trim();

  /// 是否要求验证：开关开 + 密钥齐
  bool required() =>
      cfg('turnstile_enabled') == '1' &&
      cfg('turnstile_site_key').isNotEmpty &&
      cfg('turnstile_secret').isNotEmpty;

  /// 票据有效期（小时），默认 12
  int passHours() {
    final v = int.tryParse(cfg('gate_pass_hours'));
    return (v == null || v <= 0) ? 12 : v.clamp(1, 720);
  }

  /// 票据 = HMAC(密钥, 日期桶) 的片段，不用存库
  String passToken() {
    final secret = cfg('turnstile_secret');
    final bucket = (DateTime.now().millisecondsSinceEpoch ~/ (passHours() * 3600 * 1000));
    final mac = Hmac(sha256, utf8.encode(secret)).convert(utf8.encode('gate:$bucket')).bytes;
    return base64Url.encode(mac).replaceAll('=', '').substring(0, 22);
  }

  /// 是否走 https（隧道会带 X-Forwarded-Proto）
  bool isHttps(Request req) {
    final proto = req.headers['x-forwarded-proto'] ?? req.requestedUri.scheme;
    return proto.split(',').first.trim() == 'https';
  }

  bool passed(Request req) {
    final c = tokenFromCookies(req.headers['cookie'], name: 'gate_pass');
    if (c == null || c.isEmpty) return false;
    // 当前桶或上一个桶都算有效，避免整点被踢
    return c == passToken();
  }

  /// 前端问「要不要弹验证 / 我通过了没」
  router.get('/api/v1/gate/status', (Request req) {
    final need = required();
    return _json({
      'required': need,
      'passed': !need || passed(req),
      'siteKey': need ? cfg('turnstile_site_key') : '',
      'passHours': passHours(),
    });
  });

  /// 提交 Turnstile token，通过就发票据
  router.post('/api/v1/gate/verify', (Request req) async {
    if (!required()) {
      // 开关关着：直接算通过，前端不用处理
      return _withCookie(
          _json({'ok': true, 'skipped': true}), passToken(), passHours(), isHttps(req));
    }
    final f = await readForm(req);
    final token = (f['token'] ?? f['turnstileToken'] ?? '').trim();
    if (token.isEmpty) {
      return _err('need_captcha', '请先完成人机验证', status: 403);
    }
    Turnstile.configure(secret: cfg('turnstile_secret'));
    final ok = await Turnstile.verify(
      token,
      req.headers['cf-connecting-ip'] ??
          (req.headers['x-forwarded-for']?.split(',').first.trim()),
    );
    if (!ok) return _err('bad_captcha', '人机验证未通过，请刷新重试', status: 403);
    return _withCookie(_json({'ok': true}), passToken(), passHours(), isHttps(req));
  });
}

Response _withCookie(Response res, String token, int hours, bool secure) =>
    res.change(headers: {
      ...res.headers,
      'set-cookie': buildSetCookie(
        token,
        name: 'gate_pass',
        ttl: Duration(hours: hours),
        secure: secure,
      ),
    });

Response _json(Object data) => Response.ok(
      jsonEncode({'ok': true, 'data': data}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Response _err(String code, String message, {int status = 400}) => Response(
      status,
      body: jsonEncode({
        'ok': false,
        'error': {'code': code, 'message': message},
      }),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
