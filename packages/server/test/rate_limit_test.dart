import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 公开充值接口的防刷：同手机号 30 秒 1 次
void main() {
  late Database db;
  late Handler app;
  late String cookie;

  Future<Response> post(String path, Map<String, String> form, {String? ip}) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: form).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            'cookie': cookie,
            if (ip != null) 'cf-connecting-ip': ip,
          })));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    // /api/v1/public/recharge 已收紧为需要店员会话（此前匿名即可白拿预付次数）
    final login = await Future.value(app(Request('POST', Uri.parse('http://x/login'),
        body: Uri(queryParameters: {'password': 'shop2025', 'password2': 'shop2025'}).query,
        headers: {'content-type': 'application/x-www-form-urlencoded'})));
    cookie = login.headers['set-cookie']!.split(';').first;
  });

  tearDown(() => db.dispose());

  test('同一手机号 30 秒内第二次 → 429', () async {
    final r1 = await post('/api/v1/public/recharge',
        {'phone': '13700001111', 'planId': 'plan-trial'}, ip: '1.1.1.1');
    expect(r1.statusCode, 200, reason: await r1.readAsString());

    final r2 = await post('/api/v1/public/recharge',
        {'phone': '13700001111', 'planId': 'plan-trial'}, ip: '1.1.1.1');
    expect(r2.statusCode, 429);
    final msg = body(await r2.readAsString())['error']['message'] as String;
    expect(msg, contains('秒后再试'));

    // 只成交了一单
    expect(db.select('SELECT COUNT(*) AS c FROM recharge_order').first['c'], 1);
  });

  test('不同手机号不受影响（同一 IP 有余量）', () async {
    for (final p in ['13700002222', '13700003333', '13700004444']) {
      final r = await post('/api/v1/public/recharge', {'phone': p, 'planId': 'plan-trial'}, ip: '2.2.2.2');
      expect(r.statusCode, 200, reason: '$p: ${await r.readAsString()}');
    }
  });

  test('同一 IP 短时间内大量不同手机号 → 被拦', () async {
    var blocked = false;
    for (var i = 0; i < 6; i++) {
      final r = await post('/api/v1/public/recharge',
          {'phone': '1370000100$i', 'planId': 'plan-trial'}, ip: '3.3.3.3');
      if (r.statusCode == 429) { blocked = true; break; }
    }
    expect(blocked, true, reason: '同 IP 刷号必须被拦住');
  });

  test('窗口过后可以再充', () async {
    await post('/api/v1/public/recharge', {'phone': '13700005555', 'planId': 'plan-trial'}, ip: '4.4.4.4');
    // 手动把窗口时间往前推 31 秒
    db.execute(
      'UPDATE rate_limit SET window_start=?',
      [DateTime.now().subtract(const Duration(seconds: 31)).toIso8601String()],
    );
    final r = await post('/api/v1/public/recharge', {'phone': '13700005555', 'planId': 'plan-trial'}, ip: '4.4.4.4');
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect(db.select('SELECT COUNT(*) AS c FROM recharge_order').first['c'], 2);
  });

  test('被限流时不会创建会员', () async {
    await post('/api/v1/public/recharge', {'phone': '13700006666', 'planId': 'plan-trial'}, ip: '5.5.5.5');
    final before = db.select('SELECT COUNT(*) AS c FROM member').first['c'];
    await post('/api/v1/public/recharge', {'phone': '13700006666', 'planId': 'plan-trial'}, ip: '5.5.5.5');
    expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], before);
  });
}
