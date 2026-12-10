import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/core/turnstile.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 进站人机验证：开关 + 位置在首页 + 票据复用
void main() {
  late Database db;
  late Handler app;
  late String admin;

  Map<String, dynamic> B(String s) => jsonDecode(s) as Map<String, dynamic>;

  Future<Response> post(String path, Map<String, String> f,
          {String? cookie, String? clientIp}) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: f).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (cookie != null) 'cookie': cookie,
            if (clientIp != null) 'cf-connecting-ip': clientIp,
          })));

  Future<Response> get(String path, {String? cookie}) => Future.value(
      app(Request('GET', Uri.parse('http://x$path'),
          headers: {if (cookie != null) 'cookie': cookie})));

  Future<void> configure({required bool on, String secret = 'sec-123',
    String siteKey = '1x00000000000000000000AA', String? gate}) async {
    // 闸门开启后，管理接口本身也要求闸门票据，这里一并带上
    final ck = gate == null ? admin : '$admin; $gate';
    await post('/api/v1/admin/config', {
      'turnstileEnabled': on ? '1' : '0',
      'turnstileSiteKey': siteKey,
      'turnstileSecret': secret,
    }, cookie: ck);
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final l = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'});
    admin = l.headers['set-cookie']!.split(';').first;
    Turnstile.verifier = (token, ip) async => token == 'good-token';
  });
  tearDown(() => db.dispose());

  Future<Map<String, dynamic>> status({String? cookie}) async =>
      B(await (await get('/api/v1/gate/status', cookie: cookie)).readAsString())['data'];

  test('默认关闭：首页不弹验证，直接算通过', () async {
    final s = await status();
    expect(s['required'], false);
    expect(s['passed'], true);
  });

  test('打开开关但没填密钥：仍然不弹（否则谁都进不来）', () async {
    await configure(on: true, secret: '', siteKey: '');
    final s = await status();
    expect(s['required'], false);
    expect(s['passed'], true);
  });

  test('开关打开 + 密钥齐：未通过的人 required=true', () async {
    await configure(on: true);
    final s = await status();
    expect(s['required'], true);
    expect(s['passed'], false);
    expect(s['siteKey'], '1x00000000000000000000AA');
  });

  test('校验通过后发票据，同一个人再访问算通过', () async {
    await configure(on: true);
    final r = await post('/api/v1/gate/verify', {'token': 'good-token'});
    expect(r.statusCode, 200, reason: await r.readAsString());
    final setCookie = r.headers['set-cookie']!;
    expect(setCookie, contains('gate_pass='));

    final cookie = setCookie.split(';').first;
    final s = await status(cookie: cookie);
    expect(s['passed'], true);
  });

  test('token 无效：403，不发票据', () async {
    await configure(on: true);
    final r = await post('/api/v1/gate/verify', {'token': 'bad'});
    expect(r.statusCode, 403);
    expect(r.headers['set-cookie'], isNull);
    expect(B(await r.readAsString())['error']['code'], 'bad_captcha');
  });

  test('不带 token：403 need_captcha', () async {
    await configure(on: true);
    final r = await post('/api/v1/gate/verify', {});
    expect(r.statusCode, 403);
    expect(B(await r.readAsString())['error']['code'], 'need_captcha');
  });

  test('伪造的票据不认', () async {
    await configure(on: true);
    final s = await status(cookie: 'gate_pass=forged-value');
    expect(s['passed'], false);
  });

  test('换了密钥后旧票据失效', () async {
    await configure(on: true);
    final r = await post('/api/v1/gate/verify', {'token': 'good-token'});
    final cookie = r.headers['set-cookie']!.split(';').first;
    await configure(on: true, secret: 'another-secret', gate: cookie);
    final s = await status(cookie: cookie);
    expect(s['passed'], false, reason: '换密钥必须让旧票作废');
  });

  test('开关关掉后即使没票也放行', () async {
    await configure(on: false);
    final s = await status();
    expect(s['required'], false);
  });

  test('充值下单不再要求 Turnstile（已挪到首页）', () async {
    await configure(on: true);
    db.execute("INSERT INTO recharge_plan (id, store_id, name, pay_cents, total_times, "
        "expiry_months, active, sort_no, created_at) VALUES ('gp','store-1','套餐',30000,3,12,1,1,"
        "'2025-03-01 10:00:00')");
    final v = await post('/api/v1/gate/verify', {'token': 'good-token'});
    final gate = v.headers['set-cookie']!.split(';').first;
    // 未验证：连公开下单也拦（全站强制）
    final blocked = await post('/api/v1/public/recharge-order',
        {'planId': 'gp', 'phone': '13800000009'});
    expect(blocked.statusCode, 401);
    // 验证后：公开下单不再要求二次验证
    final r = await post('/api/v1/public/recharge-order',
        {'planId': 'gp', 'phone': '13800000009'}, cookie: gate);
    expect(r.statusCode, 200, reason: await r.readAsString());
  });

  test('票据有效期可配', () async {
    // 闸门开启后，改配置本身也要带票据：先在关闸状态下改，再开闸验证
    await post('/api/v1/admin/config', {'gatePassHours': '48'}, cookie: admin);
    await configure(on: true);
    final s = await status();
    expect(s['passHours'], 48);
  });

  test('闸门开启后业务接口与页面都被拦截', () async {
    await configure(on: true);
    // 业务 API：统一 401 JSON，不给业务数据
    final api = await post('/api/v1/public/recharge-order',
        {'planId': 'x', 'phone': '13800000009'});
    expect(api.statusCode, 401);
    expect(B(await api.readAsString())['error']['code'], 'gate_required');
    // 页面：返回自包含验证页，而不是站点内容
    final page = await get('/admin');
    expect(page.statusCode, 200);
    final html = await page.readAsString();
    expect(html.contains('人机验证'), true);
    expect(html.contains('<div id="root">'), false, reason: '未验证不得加载 SPA');
    // 通过验证后放行
    final v = await post('/api/v1/gate/verify', {'token': 'good-token'});
    final gate = v.headers['set-cookie']!.split(';').first;
    final ok = await post('/api/v1/public/recharge-order',
        {'planId': 'x', 'phone': '13800000009'}, cookie: gate);
    expect(ok.statusCode, isNot(401));
  });
}
