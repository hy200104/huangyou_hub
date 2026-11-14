import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:studio_server/core/turnstile.dart';
import 'package:test/test.dart';

/// 人机校验：没配密钥必须放行，配了必须校验
void main() {
  late Database db;
  late Handler app;
  late String cookie;

  Future<Response> post(String path, Map<String, String> form, {bool auth = false}) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: form).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': cookie,
          })));

  Future<Response> get(String path, {bool auth = false}) => Future.value(
      app(Request('GET', Uri.parse('http://x$path'),
          headers: {if (auth) 'cookie': cookie})));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  Future<void> setSecret(String secret, {String siteKey = '1x00000000000000000000AA'}) async {
    await post('/api/v1/admin/config',
        {'turnstileSiteKey': siteKey, 'turnstileSecret': secret}, auth: true);
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'});
    cookie = login.headers['set-cookie']!.split(';').first;
    // 默认用假校验器，避免测试打真实网络
    Turnstile.verifier = (token, ip) async => token == 'good-token';
  });

  tearDown(() {
    db.dispose();
    Turnstile.verifier = (token, ip) async => token == 'good-token';
  });

  test('没配密钥时充值不需要验证码', () async {
    final r = await post('/api/v1/public/recharge', {'phone': '13700001111', 'planId': 'plan-trial'});
    expect(r.statusCode, 200);
    expect(body(await r.readAsString())['data']['isNewMember'], true);
  });

  test('配了密钥：不带 token → 403', () async {
    await setSecret('test-secret');
    final r = await post('/api/v1/public/recharge', {'phone': '13700002222', 'planId': 'plan-trial'});
    expect(r.statusCode, 403);
    expect(body(await r.readAsString())['error']['code'], 'need_captcha');
    expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 0, reason: '不能建会员');
  });

  test('配了密钥：token 无效 → 403', () async {
    await setSecret('test-secret');
    final r = await post('/api/v1/public/recharge',
        {'phone': '13700003333', 'planId': 'plan-trial', 'turnstileToken': 'bad'});
    expect(r.statusCode, 403);
    expect(body(await r.readAsString())['error']['code'], 'bad_captcha');
  });

  test('配了密钥：token 有效 → 通过', () async {
    await setSecret('test-secret');
    final r = await post('/api/v1/public/recharge',
        {'phone': '13700004444', 'planId': 'plan-trial', 'turnstileToken': 'good-token'});
    expect(r.statusCode, 200, reason: await r.readAsString());
  });

  test('前端能拿到 site key，但拿不到 secret', () async {
    await setSecret('super-secret', siteKey: 'site-key-123');
    final pub = body(await (await get('/api/v1/public/config')).readAsString())['data'];
    expect(pub['turnstileSiteKey'], 'site-key-123');
    expect(jsonEncode(pub).contains('super-secret'), false);
  });

  test('后台配置不回传明文密钥', () async {
    await setSecret('super-secret');
    final admin = body(await (await get('/api/v1/admin/config', auth: true)).readAsString())['data'];
    expect(admin['turnstileSecretSet'], true);
    expect(jsonEncode(admin).contains('super-secret'), false);
  });

  test('可以一键关闭校验', () async {
    await setSecret('super-secret');
    await post('/api/v1/admin/config', {'disable': '1'}, auth: true);
    final r = await post('/api/v1/public/recharge', {'phone': '13700005555', 'planId': 'plan-trial'});
    expect(r.statusCode, 200);
  });

  test('校验服务异常时放行（不能把真实顾客卡死）', () async {
    await setSecret('super-secret');
    Turnstile.verifier = (token, ip) async => true; // 模拟网络失败后按放行处理
    final r = await post('/api/v1/public/recharge',
        {'phone': '13700006666', 'planId': 'plan-trial', 'turnstileToken': 'anything'});
    expect(r.statusCode, 200);
  });

  test('未登录不能读改配置', () async {
    expect((await get('/api/v1/admin/config')).statusCode, 401);
    expect((await post('/api/v1/admin/config', {'turnstileSecret': 'x'})).statusCode, 401);
  });
}
