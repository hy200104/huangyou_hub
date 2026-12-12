import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';

import '../core/http.dart';
import 'auth.dart';

/// 全站人机验证闸门：开关打开且密钥齐全时，除验证页与验证接口外一律拦截。
bool gateRequired(Database db) =>
    (configOf(db, 'turnstile_enabled') ?? '0') == '1' &&
    (configOf(db, 'turnstile_site_key') ?? '').trim().isNotEmpty &&
    (configOf(db, 'turnstile_secret') ?? '').trim().isNotEmpty;

String gateSiteKey(Database db) => (configOf(db, 'turnstile_site_key') ?? '').trim();

int gatePassHours(Database db) {
  final v = int.tryParse(configOf(db, 'gate_pass_hours') ?? '');
  return (v == null || v <= 0) ? 12 : v.clamp(1, 720);
}

/// 通过票据：HMAC(secret, 小时桶)，不落库；换密钥即全部失效
String gateTokenForBucket(Database db, int bucket) {
  final secret = (configOf(db, 'turnstile_secret') ?? '').trim();
  final mac = Hmac(sha256, utf8.encode(secret)).convert(utf8.encode('gate:$bucket')).bytes;
  return base64Url.encode(mac).replaceAll('=', '').substring(0, 22);
}

String gateToken(Database db) {
  final bucket = DateTime.now().millisecondsSinceEpoch ~/ (gatePassHours(db) * 3600 * 1000);
  return gateTokenForBucket(db, bucket);
}

bool gatePassed(Database db, Request req) {
  final c = tokenFromCookies(req.headers['cookie'], name: 'gate_pass');
  if (c == null || c.isEmpty) return false;
  final bucket = DateTime.now().millisecondsSinceEpoch ~/ (gatePassHours(db) * 3600 * 1000);
  if (c == gateTokenForBucket(db, bucket)) return true;
  if (c == gateTokenForBucket(db, bucket - 1)) return true;
  return false;
}

/// 不需要验证的路径：验证页本身、验证接口、健康检查、静态资源
bool gateExemptPath(String path) {
  if (path == '/gate') return true;
  if (path.startsWith('/api/v1/gate')) return true;
  if (path == '/api/v1/health') return true;
  // 支付渠道是服务器到服务器回调，不可能带 gate_pass cookie；不豁免会让
  // 「开启人机验证」直接变成「所有在线支付不入账」。
  if (path.startsWith('/api/v1/pay/callback/')) return true;
  if (path.startsWith('/api/v1/pay/mock/')) return true;
  for (final p in const ['/assets/', '/fonts/', '/brand/', '/uploads/']) {
    if (path.startsWith(p)) return true;
  }
  return path == '/favicon.ico' ||
      path == '/favicon-32.png' ||
      path == '/icon-192.png' ||
      path == '/icon-512.png' ||
      path == '/icon-mark.png' ||
      path == '/apple-touch-icon.png';
}

/// 验证页：完全自包含，不依赖 SPA，避免被绕过
Response gatePageHtml({required String siteKey, required String next}) {
  final safeNext = next.startsWith('/') ? next : '/';
  final body = '''<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>人机验证 · 尘光映画</title>
<style>
:root{color-scheme:dark}
body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;
background:#0f1115;color:#e8eaef;font:15px/1.6 -apple-system,BlinkMacSystemFont,"PingFang SC","Helvetica Neue",Arial,sans-serif}
.card{width:min(420px,92vw);padding:28px 26px;border-radius:18px;border:1px solid #262b36;
background:linear-gradient(180deg,#151821,#11141a);box-shadow:0 18px 48px rgba(0,0,0,.45);text-align:center}
h1{font-size:18px;margin:0 0 6px;font-weight:600}
p{margin:0 0 18px;color:#9aa3b2;font-size:13px}
#box{display:flex;justify-content:center;min-height:70px}
.err{margin-top:14px;color:#ff6b5b;font-size:13px;min-height:18px}
.foot{margin-top:16px;color:#5f6878;font-size:12px}
</style>
</head>
<body>
<div class="card">
  <h1>先确认一下你是真人</h1>
  <p>本站开启人机验证，通过后自动返回原页面。</p>
  <div id="box"></div>
  <div class="err" id="err"></div>
  <div class="foot">验证仅在浏览器本地完成，不会向你索取账号信息</div>
</div>
<script src="https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit" async defer></script>
<script>
(function(){
  var NEXT = __NEXT__;
  var KEY = __KEY__;
  var err = document.getElementById('err');
  function fail(m){ err.textContent = m || '验证未通过，请重试'; }
  function ready(){
    if (!window.turnstile) { return setTimeout(ready, 120); }
    window.turnstile.render('#box', {
      sitekey: KEY, theme: 'dark', language: 'zh-cn',
      callback: function(token){
        fetch('/api/v1/gate/verify', {
          method: 'POST',
          headers: {'content-type': 'application/x-www-form-urlencoded'},
          body: 'token=' + encodeURIComponent(token),
          credentials: 'same-origin'
        }).then(function(r){ return r.json(); }).then(function(j){
          if (j && j.ok) { location.replace(NEXT); }
          else { fail(j && j.error ? j.error.message : ''); window.turnstile.reset(); }
        }).catch(function(){ fail('网络异常，请重试'); window.turnstile.reset(); });
      },
      'error-callback': function(){ fail('验证组件加载失败，请检查网络后刷新'); },
      'expired-callback': function(){ fail('验证已过期，请重新勾选'); }
    });
  }
  ready();
})();
</script>
</body>
</html>''';
  final html = body
      .replaceAll('__NEXT__', jsonEncode(safeNext))
      .replaceAll('__KEY__', jsonEncode(siteKey));
  return Response.ok(html, headers: {
    'content-type': 'text/html; charset=utf-8',
    'cache-control': 'no-store',
  });
}
