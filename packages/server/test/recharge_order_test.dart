import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 真实收款：先出订单，确认到账后才开通
void main() {
  late Database db;
  late Handler app;
  late String cookie;

  Future<Response> post(String path, Map<String, String> form, {bool auth = true}) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: form).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': cookie,
          })));

  Future<Response> get(String path, {bool auth = true}) => Future.value(
      app(Request('GET', Uri.parse('http://x$path'),
          headers: {if (auth) 'cookie': cookie})));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  Future<Map<String, dynamic>> newOrder({String phone = '13800001234'}) async {
    final r = await post('/api/v1/public/recharge-order',
        {'phone': phone, 'planId': 'plan-normal', 'name': '林小满'}, auth: false);
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    return body(raw)['data'] as Map<String, dynamic>;
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, auth: false);
    cookie = login.headers['set-cookie']!.split(';').first;
  });

  tearDown(() => db.dispose());

  group('下单', () {
    test('下单只生成待确认订单，不建会员、不加次数', () async {
      final d = await newOrder();
      expect(d['status'], 'pending');
      expect(d['orderNo'], startsWith('R'));
      expect(d['payCents'], 200000);
      expect(d['times'], 10);

      expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 0, reason: '未付款不能建会员');
      expect(db.select('SELECT COUNT(*) AS c FROM times_batch').first['c'], 0);
      expect(db.select('SELECT COUNT(*) AS c FROM payment_record').first['c'], 0);
    });

    test('同一手机号重复下单复用待确认订单', () async {
      final a = await newOrder();
      final b = await newOrder();
      expect(b['orderNo'], a['orderNo']);
      expect(b['reused'], true);
      expect(db.select("SELECT COUNT(*) AS c FROM recharge_order WHERE status='pending'").first['c'], 1);
    });

    test('套餐不存在 → 404', () async {
      final r = await post('/api/v1/public/recharge-order',
          {'phone': '13800001234', 'planId': 'nope'}, auth: false);
      expect(r.statusCode, 404);
    });

    test('手机号格式错 → 400', () async {
      final r = await post('/api/v1/public/recharge-order',
          {'phone': '123', 'planId': 'plan-normal'}, auth: false);
      expect(r.statusCode, 400);
    });
  });

  group('确认到账', () {
    test('确认后才建会员、发次数、写收款流水', () async {
      await newOrder();
      final id = db.select("SELECT id FROM recharge_order WHERE status='pending'")
          .first['id'] as String;

      final r = await post('/api/v1/admin/recharge-orders/$id/confirm', {'channel': 'wechat'});
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final res = body(raw)['data'];
      expect(res['times'], 10);
      expect(res['pin'], matches(r'^\d{4}$'));

      final m = db.select('SELECT * FROM member WHERE phone=?', ['13800001234']);
      expect(m.length, 1);
      expect(m.first['pin_plain'], res['pin']);

      final batches = db.select('SELECT remaining_times FROM times_batch WHERE status=\'active\'');
      expect(batches.fold<int>(0, (s, b) => s + (b['remaining_times'] as int)), 10);

      final pay = db.select("SELECT * FROM payment_record WHERE biz_type='recharge'");
      expect(pay.length, 1);
      expect(pay.first['amount_cents'], 200000);

      final ord = db.select('SELECT * FROM recharge_order WHERE id=?', [id]).single;
      expect(ord['status'], 'paid');
      expect(ord['paid_at'], isNotNull);
    });

    test('重复确认 → 409', () async {
      await newOrder();
      final id = db.select("SELECT id FROM recharge_order LIMIT 1").first['id'] as String;
      await post('/api/v1/admin/recharge-orders/$id/confirm', {});
      final again = await post('/api/v1/admin/recharge-orders/$id/confirm', {});
      expect(again.statusCode, 409);
    });

    test('未登录不能确认', () async {
      await newOrder();
      final id = db.select("SELECT id FROM recharge_order LIMIT 1").first['id'] as String;
      final r = await post('/api/v1/admin/recharge-orders/$id/confirm', {}, auth: false);
      expect(r.statusCode, 401);
    });

    test('作废后不能确认', () async {
      await newOrder();
      final id = db.select("SELECT id FROM recharge_order LIMIT 1").first['id'] as String;
      await post('/api/v1/admin/recharge-orders/$id/cancel', {'reason': '顾客未付款'});
      final r = await post('/api/v1/admin/recharge-orders/$id/confirm', {});
      expect(r.statusCode, 409);
    });
  });

  group('顾客查状态', () {
    test('待确认时状态是 pending，确认后能拿到取件码', () async {
      final d = await newOrder();
      final orderNo = d['orderNo'] as String;

      final before = body(await (await post('/api/v1/public/recharge-order/status',
          {'orderNo': orderNo, 'phone': '13800001234'}, auth: false)).readAsString())['data'];
      expect(before['status'], 'pending');
      expect(before['pin'], isNull);

      final id = db.select("SELECT id FROM recharge_order LIMIT 1").first['id'] as String;
      await post('/api/v1/admin/recharge-orders/$id/confirm', {});

      final after = body(await (await post('/api/v1/public/recharge-order/status',
          {'orderNo': orderNo, 'phone': '13800001234'}, auth: false)).readAsString())['data'];
      expect(after['status'], 'paid');
      expect(after['pin'], matches(r'^\d{4}$'));
    });

    test('手机号不对查不到', () async {
      final d = await newOrder();
      final r = await post('/api/v1/public/recharge-order/status',
          {'orderNo': d['orderNo'] as String, 'phone': '13900009999'}, auth: false);
      expect(r.statusCode, 404);
    });
  });

  group('后台列表', () {
    test('默认只看待确认', () async {
      await newOrder();
      final d = body(await (await get('/api/v1/admin/recharge-orders')).readAsString())['data'] as List;
      expect(d.length, 1);
      expect(d[0]['status'], 'pending');
      expect(d[0]['phone'], '13800001234');
      expect(d[0]['payCents'], 200000);
    });

    test('未登录 401', () async {
      expect((await get('/api/v1/admin/recharge-orders', auth: false)).statusCode, 401);
    });
  });
}
