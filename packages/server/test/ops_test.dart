import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 日结 / 退款 / 审计 / 游客订单查询
/// 由 python hashlib.pbkdf2_hmac('sha256', b'test123456', b'0123456789abcdef', 120000)
/// + base64url 无填充生成，用于验证 reset-admin-password.sh 与 Dart 实现兼容
const pyHash = r'pbkdf2$120000$MDEyMzQ1Njc4OWFiY2RlZg$qkchuTRa6lk2u1-c0KreecGXgzmAv-0VNTq-HYRHHKw';

void main() {
  late Database db;
  late Handler app;
  late String cookie;
  late String studioId;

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

  Future<Map<String, dynamic>> newBooking({String mode = 'full', String deposit = '0'}) async {
    final r = await post('/api/v1/bookings', {
      'studioId': studioId,
      'date': '2025-06-01', 'start': '14:00', 'hours': '2',
      'customerName': '张三', 'phone': '13800001234',
      'mode': mode, 'deposit': deposit,
    });
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    return body(raw)['data'] as Map<String, dynamic>;
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    seedShow(db);
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, auth: false);
    cookie = login.headers['set-cookie']!.split(';').first;
    studioId = db.select('SELECT id FROM studio LIMIT 1').first['id'] as String;
  });

  tearDown(() => db.dispose());

  test('应急重置脚本生成的哈希能被 Dart 校验', () {
    expect(verifyPassword('test123456', pyHash), true);
    expect(verifyPassword('wrong', pyHash), false);
  });

  group('日结', () {
    test('充值 + 核销后，日结金额与次数对得上', () async {
      // 会员充值 2000（10 次）
      final c = await post('/api/v1/members', {'name': '林小满', 'phone': '13800001234'});
      final mid = body(await c.readAsString())['data']['id'] as String;
      await post('/api/v1/members/$mid/recharge', {'planId': 'plan-normal'});

      // 下单并核销：二选一，这里走「用次数」
      final b = await newBooking();
      await post('/api/v1/bookings/${b['id']}/settle',
          {'method': 'times', 'timesNeeded': '2'});

      final d = body(await (await get('/api/v1/admin/dayclose?date=2025-03-01')).readAsString())['data'];
      // 充值走的是 created_at=2025-03-01，核销也是当天
      expect(d['rechargeCount'], 1);
      expect(d['settleCount'], 1);
      expect(d['revenueCents'], 0, reason: '次卡核销不计入营业额（钱在充值时已收）');
      expect(d['timesUsed'], 2);
      expect(d['bookingCount'], 1);
      expect((d['items'] as List).length, 1);
      expect(d['items'][0]['timesUsed'], 2);
    });

    test('非法日期被拒', () async {
      final r = await get('/api/v1/admin/dayclose?date=2025-3-1');
      expect(r.statusCode, 400);
    });

    test('未登录 401', () async {
      expect((await get('/api/v1/admin/dayclose', auth: false)).statusCode, 401);
    });
  });

  group('定金退款', () {
    test('退还定金后写审计并取消预约', () async {
      final b = await newBooking(mode: 'deposit_balance', deposit: '100');
      final id = b['id'] as String;
      await post('/api/v1/bookings/$id/deposit', {'amountCents': '10000', 'channel': 'wechat'});

      final r = await post('/api/v1/bookings/$id/refund', {'decision': 'refund', 'reason': '客户改期'});
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      expect(body(raw)['data']['amountCents'], 10000);

      final row = db.select('SELECT status, cancel_reason FROM booking WHERE id=?', [id]).single;
      expect(row['status'], 'cancelled');
      expect(row['cancel_reason'], contains('定金已退'));
      expect(db.select(
        "SELECT COUNT(*) AS c FROM audit_log WHERE action='booking.deposit_refund'").first['c'], 1);
    });

    test('没收定金也记录', () async {
      final b = await newBooking(mode: 'deposit_balance', deposit: '100');
      final id = b['id'] as String;
      await post('/api/v1/bookings/$id/deposit', {'amountCents': '10000', 'channel': 'wechat'});
      final r = await post('/api/v1/bookings/$id/refund', {'decision': 'forfeit', 'reason': 'no show'});
      expect(r.statusCode, 200, reason: await r.readAsString());
      expect(db.select(
        "SELECT COUNT(*) AS c FROM audit_log WHERE action='booking.deposit_forfeit'").first['c'], 1);
    });

    test('没有定金的单不能退', () async {
      final b = await newBooking();
      final r = await post('/api/v1/bookings/${b['id']}/refund', {'decision': 'refund'});
      expect(r.statusCode, 409);
    });

    test('非法 decision 被拒', () async {
      final b = await newBooking(mode: 'deposit_balance', deposit: '100');
      final r = await post('/api/v1/bookings/${b['id']}/refund', {'decision': 'whatever'});
      expect(r.statusCode, 400);
    });
  });

  group('审计日志', () {
    test('能查到操作记录', () async {
      final b = await newBooking(mode: 'deposit_balance', deposit: '100');
      await post('/api/v1/bookings/${b['id']}/deposit', {'amountCents': '10000', 'channel': 'wechat'});
      await post('/api/v1/bookings/${b['id']}/refund', {'decision': 'refund'});

      final d = body(await (await get('/api/v1/admin/audit')).readAsString())['data'];
      expect(d['total'], greaterThan(0));
      final actions = (d['items'] as List).map((x) => x['action']).toList();
      expect(actions, contains('booking.deposit_refund'));
      expect(d['items'][0]['staffName'], isNotEmpty);
    });

    test('按动作筛选', () async {
      final b = await newBooking(mode: 'deposit_balance', deposit: '100');
      await post('/api/v1/bookings/${b['id']}/deposit', {'amountCents': '10000', 'channel': 'wechat'});
      await post('/api/v1/bookings/${b['id']}/refund', {'decision': 'refund'});
      final d = body(await (await get('/api/v1/admin/audit?action=refund')).readAsString())['data'];
      expect((d['items'] as List).every((x) => x['action'].toString().contains('refund')), true);
    });

    test('未登录 401', () async {
      expect((await get('/api/v1/admin/audit', auth: false)).statusCode, 401);
    });
  });

  group('顾客自助查询（手机号 + 取件码）', () {
    test('下单后自动拿到取件码，用它查出自己的预约', () async {
      final b = await newBooking();
      final code = b['pickupCode'] as String;
      expect(code.length, 4);

      final r = await post('/api/v1/orders/lookup',
          {'phone': '13800001234', 'pin': code}, auth: false);
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final d = body(raw)['data'] as Map<String, dynamic>;
      expect((d['bookings'] as List).length, 1);
      expect((d['member'] as Map)['phone'], '13800001234');
    });

    test('取件码不对查不到', () async {
      await newBooking();
      final r = await post('/api/v1/orders/lookup',
          {'phone': '13800001234', 'pin': '0000'}, auth: false);
      expect(r.statusCode, 401);
      expect(body(await r.readAsString())['error']['code'], 'login_failed');
    });

    test('手机号不对查不到', () async {
      final b = await newBooking();
      final r = await post('/api/v1/orders/lookup',
          {'phone': '13900000000', 'pin': b['pickupCode'] as String}, auth: false);
      expect(r.statusCode, 401);
    });

    test('取件码格式不对直接被拒', () async {
      final r = await post('/api/v1/orders/lookup',
          {'phone': '13800001234', 'pin': 'abc'}, auth: false);
      expect(r.statusCode, 400);
      expect(body(await r.readAsString())['error']['code'], 'bad_pin');
    });

    test('一个手机号的正片、场照、预约一次全查出来', () async {
      final b = await newBooking();
      final code = b['pickupCode'] as String;

      Future<void> mkPhoto() async {
        await post('/api/v1/track2/photo-orders', {
          'customerName': '张三', 'phone': '13800001234', 'wechat': '1',
          'theme': '角色A', 'scene': 'indoor',
          'date': '2026-12-20', 'startTime': '14:00', 'endTime': '16:00',
        }, auth: false);
      }
      await mkPhoto();

      final r = await post('/api/v1/orders/lookup',
          {'phone': '13800001234', 'pin': code}, auth: false);
      final d = body(await r.readAsString())['data'] as Map<String, dynamic>;
      expect((d['bookings'] as List).length, 1);
      expect((d['photoOrders'] as List).length, 1);
      expect((d['eventOrders'] as List), isEmpty);
    });

    test('同一个手机号只有一个取件码', () async {
      final b1 = await newBooking();
      final r = await post('/api/v1/bookings', {
        'studioId': studioId, 'date': '2025-06-02', 'start': '10:00', 'hours': '2',
        'customerName': '张三', 'phone': '13800001234', 'mode': 'full', 'deposit': '0',
      }, auth: false);
      final b2 = body(await r.readAsString())['data'] as Map<String, dynamic>;
      // 加固：既有取件码绝不回传，只有本次新发码才返回
      expect(b1['pickupCode'], matches(r'^\d{4}$'));
      expect(b2['pickupCode'], '');
      expect(b2['isNewMember'], false);
      expect(db.select("SELECT COUNT(*) AS c FROM member WHERE phone='13800001234'")
          .first['c'], 1);
    });
  });

}

void seedShow(Database db) {
  db.execute("DELETE FROM show_slot WHERE event_id='ev1'");
  db.execute("DELETE FROM show_event WHERE id='ev1'");
  db.execute(
    "INSERT INTO show_event (id, store_id, name, event_date, venue, city, open, "
    "price_per_shot_cents, created_at) "
    "VALUES ('ev1','store-1','测试漫展','2026-04-18','会展中心','南阳',1,2000,'2025-01-01 00:00:00')",
  );
  db.execute(
    "INSERT INTO show_slot (id, event_id, time_range, total, left_count, sort_no) "
    "VALUES ('ev1s1','ev1','10:00-12:00',8,8,1)",
  );
}
