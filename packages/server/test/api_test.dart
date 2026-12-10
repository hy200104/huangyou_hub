import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

void main() {
  late Database db;
  late Handler app;
  late String cookie;

  Future<Response> get(String path, {bool auth = true}) => Future.value(
      app(Request('GET', Uri.parse('http://x$path'),
          headers: auth ? {'cookie': cookie} : {})));

  Future<Response> post(String path, Map<String, String> form, {bool auth = true}) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: form).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': cookie,
          })));

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await post('/login',
        {'password': 'shop2025', 'password2': 'shop2025'}, auth: false);
    cookie = login.headers['set-cookie']!.split(';').first;
  });

  tearDown(() => db.dispose());

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  test('health 公开可访问', () async {
    final r = await get('/api/v1/health', auth: false);
    expect(r.statusCode, 200);
    final b = body(await r.readAsString());
    expect(b['ok'], true);
    expect(b['data']['service'], 'studio-booking');
  });

  test('未登录调业务接口 → 401 JSON（不是重定向）', () async {
    final r = await get('/api/v1/members', auth: false);
    expect(r.statusCode, 401);
    final b = body(await r.readAsString());
    expect(b['ok'], false);
    expect(b['error']['code'], 'unauthorized');
  });

  test('密码错误 → 401', () async {
    final r = await post('/api/v1/login', {'password': 'wrong'}, auth: false);
    expect(r.statusCode, 401);
  });

  test('登录后可拿到 me', () async {
    final r = await get('/api/v1/me');
    expect(r.statusCode, 200);
    expect(body(await r.readAsString())['data']['role'], 'owner');
  });

  test('会员列表返回次卡余额，而不是金额余额', () async {
    await post('/api/v1/members', {'name': '林小满', 'phone': '13800001234'});
    final mid = db.select('SELECT id FROM member').first['id'] as String;
    await post('/api/v1/members/$mid/recharge', {'planId': 'plan-normal', 'channel': 'wechat'});

    final r = await get('/api/v1/members');
    final data = body(await r.readAsString())['data'];
    expect(data['total'], 1);
    expect(data['items'][0]['name'], '林小满');
    expect(data['items'][0]['timesBalance'], 10);
    expect(data['items'][0]['balance'], isNull, reason: '次卡模型没有金额余额');
  });

  test('会员详情带批次与充值记录', () async {
    await post('/api/v1/members', {'name': '林小满', 'phone': '13800001234'});
    final mid = db.select('SELECT id FROM member').first['id'] as String;
    await post('/api/v1/members/$mid/recharge', {'planId': 'plan-normal', 'channel': 'wechat'});

    final r = await get('/api/v1/members/$mid');
    final d = body(await r.readAsString())['data'];
    expect(d['batches'].length, 1);
    expect(d['batches'][0]['remainingTimes'], 10);
    expect(d['batches'][0]['unitValueCents'], 20000);
    expect(d['recharges'].length, 1);
    expect(d['recharges'][0]['totalTimes'], 10);
  });

  test('预约列表分页 + 状态筛选', () async {
    await post('/api/v1/bookings', {
      'date': '2025-03-05', 'start': '14:00', 'hours': '2',
      'studioId': 'studio-a',
      'mode': 'deposit_balance', 'deposit': '50', 'customerName': '张三', 'phone': '13800001234',
    });
    final r = await get('/api/v1/bookings?status=pending_deposit&pageSize=10');
    final d = body(await r.readAsString())['data'];
    expect(d['total'], 1);
    expect(d['items'][0]['customerName'], '张三');
    expect(d['items'][0]['studioName'], 'A 棚');
    expect(d['items'][0]['totalCents'], 15000, reason: 'A 棚每档价 150 元，2 小时一档');

    final none = await get('/api/v1/bookings?status=completed');
    expect(body(await none.readAsString())['data']['total'], 0);
  });

  test('看板返回真实统计与 7 天趋势', () async {
    final r = await get('/api/v1/overview');
    final d = body(await r.readAsString())['data'];
    expect(d['trend'].length, 7);
    expect(d['liabilityTimes'], 0);
    expect(d['recentBookings'], isA<List>());
  });

  test('日结接口按日期聚合', () async {
    final r = await get('/api/v1/dayclose?date=2025-03-01');
    final d = body(await r.readAsString())['data'];
    expect(d['cashCents'], 0);
    expect(d['byChannel'], isA<List>());
  });

  group('批量状态流转', () {
    Future<String> newBooking() async {
      await post('/api/v1/bookings', {
        'date': '2025-03-07', 'start': '10:00', 'hours': '2',
        'studioId': 'studio-a',
        'mode': 'full', 'deposit': '0', 'customerName': '批量测试', 'phone': '13800001234',
      });
      return db.select('SELECT id FROM booking ORDER BY created_at DESC LIMIT 1')
          .first['id'] as String;
    }

    test('确认 → 完成', () async {
      final id = await newBooking();
      expect((await post('/api/v1/bookings/$id/status', {'status': 'confirmed'})).statusCode, 200);
      expect(db.select('SELECT status FROM booking WHERE id=?', [id]).first['status'], 'confirmed');
      // served 只能由 /api/v1/bookings/<id>/settle 产生。手工置 served 会绕过核销
      // （不写 settlement、不扣次数）却从待办里消失，必须拒绝。
      expect((await post('/api/v1/bookings/$id/status', {'status': 'served'})).statusCode, 400);
      expect(db.select('SELECT status FROM booking WHERE id=?', [id]).first['status'], 'confirmed');
      expect(db.select('SELECT COUNT(*) AS c FROM booking_status_log').first['c'], 1);
    });

    test('非法状态 → 400', () async {
      final id = await newBooking();
      final r = await post('/api/v1/bookings/$id/status', {'status': 'flying'});
      expect(r.statusCode, 400);
    });

    test('已收定金的单不能批量取消', () async {
      final created = await post('/api/v1/bookings', {
        'date': '2025-03-08', 'start': '10:00', 'hours': '2',
        'studioId': 'studio-a',
        'mode': 'deposit_balance', 'deposit': '50', 'customerName': '有定金', 'phone': '13800001234',
      });
      expect(created.statusCode, 200, reason: await created.readAsString());
      final id = db.select('SELECT id FROM booking ORDER BY created_at DESC LIMIT 1')
          .first['id'] as String;
      await post('/api/v1/bookings/$id/deposit', {'amountCents': '5000', 'channel': 'wechat'});
      final r = await post('/api/v1/bookings/$id/status', {'status': 'cancelled'});
      expect(r.statusCode, 409);
      expect(db.select('SELECT status FROM booking WHERE id=?', [id]).first['status'],
          isNot('cancelled'));
    });

    test('未登录 → 401', () async {
      final id = await newBooking();
      final r = await post('/api/v1/bookings/$id/status', {'status': 'confirmed'}, auth: false);
      expect(r.statusCode, 401);
    });
  });

  test('未配置 cors_origin 时不下发 CORS 头（默认安全）', () async {
    final r = await get('/api/v1/members');
    expect(r.headers['access-control-allow-origin'], isNull);
  });

  test('配置 cors_origin 后带 CORS 头，OPTIONS 预检通过', () async {
    db.execute(
      "INSERT INTO app_config (key, value, updated_at) VALUES ('cors_origin', 'https://huangyou.win', '2025-03-01 10:00:00') "
      'ON CONFLICT(key) DO UPDATE SET value=excluded.value',
    );
    // 配置在启动时读取，这里重新构建一次 app
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final pre = await app(Request('OPTIONS', Uri.parse('http://x/api/v1/members')));
    expect(pre.statusCode, 200);
    expect(pre.headers['access-control-allow-origin'], isNotNull);

    final r = await get('/api/v1/members');
    expect(r.headers['access-control-allow-origin'], isNotNull);
  });
}
