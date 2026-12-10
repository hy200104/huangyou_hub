import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 自助充值：手机号即注册，生成随机取件码
void main() {
  late Database db;
  late Handler app;
  late String cookie;

  Future<Response> post(String path, Map<String, String> form) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: form).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            'cookie': cookie,
          })));

  Future<Response> get(String path) =>
      Future.value(app(Request('GET', Uri.parse('http://x$path'))));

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

  test('套餐列表公开可见（不需要登录）', () async {
    final r = await get('/api/v1/recharge-plans');
    expect(r.statusCode, 200);
    expect((body(await r.readAsString())['data'] as List).length, 3);
  });

  test('新手机号：自动注册 + 充值 + 返回随机取件码', () async {
    final r = await post('/api/v1/public/recharge', {'phone': '13700001234', 'planId': 'plan-normal'});
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    final d = body(raw)['data'];

    expect(d['isNewMember'], true);
    expect(d['pin'], matches(r'^\d{4}$'), reason: '必须发一个 4 位取件码');
    expect(d['timesAdded'], 10);
    expect(d['timesBalance'], 10);

    // 会员真的建了，且取件码是哈希存的
    final m = db.select("SELECT * FROM member WHERE phone='13700001234'").single;
    expect(m['name'], '手机尾号1234');
    expect(m['pin_hash'], isNot(d['pin']));
    expect(verifyPassword(d['pin'] as String, m['pin_hash'] as String), true);

    // 钱和次数都进账
    expect(db.select('SELECT COUNT(*) AS c FROM payment_record WHERE is_external=1').first['c'], 1);
    expect(db.select('SELECT COUNT(*) AS c FROM times_batch').first['c'], 1);
    expect(db.select("SELECT COUNT(*) AS c FROM audit_log WHERE action='member.self_recharge'").first['c'], 1);
  });

  test('返回的取件码能直接登录会员中心', () async {
    final r = await post('/api/v1/public/recharge', {'phone': '13700002222', 'planId': 'plan-trial'});
    final pin = body(await r.readAsString())['data']['pin'] as String;

    final login = await post('/api/v1/member/login', {'phone': '13700002222', 'pin': pin});
    expect(login.statusCode, 200);
  });

  test('老会员再充：不重复注册，也不再发码', () async {
    final first = await post('/api/v1/public/recharge', {'phone': '13700003333', 'planId': 'plan-trial'});
    final pin1 = body(await first.readAsString())['data']['pin'];

    db.execute('DELETE FROM rate_limit'); // 本节验证的是重复充值逻辑，不是防刷
    final second = await post('/api/v1/public/recharge', {'phone': '13700003333', 'planId': 'plan-normal'});
    final d2 = body(await second.readAsString())['data'];
    expect(d2['isNewMember'], false);
    expect(d2['pin'], isNull, reason: '老会员不重置取件码');
    expect(d2['timesBalance'], 13, reason: '3 次 + 10 次');

    expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 1);
    // 原来的码仍然有效
    final login = await post('/api/v1/member/login', {'phone': '13700003333', 'pin': pin1 as String});
    expect(login.statusCode, 200);
  });

  test('手机号格式校验', () async {
    final r = await post('/api/v1/public/recharge', {'phone': '123', 'planId': 'plan-normal'});
    expect(r.statusCode, 400);
  });

  test('套餐不存在 → 404', () async {
    final r = await post('/api/v1/public/recharge', {'phone': '13700004444', 'planId': 'nope'});
    expect(r.statusCode, 404);
  });

  test('停用的会员不能自助充值', () async {
    await post('/api/v1/public/recharge', {'phone': '13700005555', 'planId': 'plan-trial'});
    db.execute("UPDATE member SET status='frozen' WHERE phone='13700005555'");
    db.execute('DELETE FROM rate_limit');
    final r = await post('/api/v1/public/recharge', {'phone': '13700005555', 'planId': 'plan-trial'});
    expect(r.statusCode, 409);
  });
}
