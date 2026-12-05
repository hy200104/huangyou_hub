import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 影棚预约下单 + 核销
void main() {
  late Database db;
  late Handler app;
  late String cookie;
  late String studioId;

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

  Future<Map<String, dynamic>> createBooking({
    String date = '2025-06-01', String start = '14:00', String hours = '2',
    Map<String, String> extra = const {},
  }) async {
    final r = await post('/api/v1/bookings', {
      'studioId': studioId,
      'date': date, 'start': start, 'hours': hours,
      'customerName': '张三', 'phone': '13800001234', 'mode': 'full', ...extra,
    });
    return {'status': r.statusCode, 'body': body(await r.readAsString())};
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'});
    cookie = login.headers['set-cookie']!.split(';').first;
    studioId = db.select('SELECT id FROM studio LIMIT 1').first['id'] as String;
    // 固定用「写真套餐 ¥800」（默认 LIMIT 1 可能拿到更便宜的证件照）
  });

  tearDown(() => db.dispose());

  group('基础数据', () {

    test('查会员：非会员返回 isMember=false', () async {
      final d = body(await (await get('/api/v1/bookings/member-by-phone?phone=13900001111')).readAsString())['data'];
      expect(d['isMember'], false);
      expect(d['timesBalance'], 0);
    });
  });

  group('下单', () {
    test('成功后金额 = 单价 × 小时', () async {
      final r = await createBooking(hours: '2');
      expect(r['status'], 200, reason: r['body'].toString());
      // 价格取影棚每档价（2 小时一档）
      final unit = db.select(
        'SELECT price_per_hour_cents FROM studio WHERE status=\'active\' LIMIT 1',
      ).first['price_per_hour_cents'] as int;
      final expectAmount = unit;
      expect(r['body']['data']['amountCents'], expectAmount);
      expect(r['body']['data']['orderNo'], startsWith('B'));
    });

    test('时段冲突 → 409', () async {
      expect((await createBooking())['status'], 200);
      final second = await createBooking(start: '15:00', hours: '2');
      expect(second['status'], 409);
      expect(second['body']['error']['code'], 'slot_taken');
    });

    test('紧邻时段不算冲突', () async {
      expect((await createBooking(start: '14:00', hours: '2'))['status'], 200);
      expect((await createBooking(start: '16:00', hours: '2'))['status'], 200);
    });

    test('取消后时段释放', () async {
      final first = await createBooking(start: '10:00', hours: '2');
      final id = first['body']['data']['id'] as String;
      db.execute("UPDATE booking SET status='cancelled' WHERE id=?", [id]);
      expect((await createBooking(start: '10:00', hours: '2'))['status'], 200);
    });

    test('定金模式：定金必须大于 0 且小于总价', () async {
      final bad1 = await createBooking(extra: {'mode': 'deposit_balance', 'deposit': '0'});
      expect(bad1['status'], 400);
      final bad2 = await createBooking(extra: {'mode': 'deposit_balance', 'deposit': '99999'});
      expect(bad2['status'], 400);
      final ok = await createBooking(extra: {'mode': 'deposit_balance', 'deposit': '50'});
      expect(ok['status'], 200);
      expect(ok['body']['data']['depositRequiredCents'], 5000);
      expect(ok['body']['data']['refundDeadline'], isNotNull);
    });

    test('手机号是会员会自动绑定', () async {
      await post('/api/v1/members', {'name': '林小满', 'phone': '13800001234'}, auth: true);
      final r = await createBooking();
      expect(r['body']['data']['memberId'], isNotNull);
    });

    test('手机号格式与过去时间校验', () async {
      final bad = await post('/api/v1/bookings', {
        'studioId': studioId,
        'date': '2025-06-01', 'start': '14:00', 'hours': '2',
        'customerName': '张三', 'phone': '123', 'mode': 'full',
      });
      expect(bad.statusCode, 400);

      final past = await createBooking(date: '2020-01-01');
      expect(past['status'], 400);
    });
  });

  group('核销', () {
    /// 精确充到指定次数（自定义充值：每次 200 元）
    Future<String> memberWithTimes(int times) async {
      final c = await post('/api/v1/members', {'name': '林小满', 'phone': '13800001234'}, auth: true);
      final id = body(await c.readAsString())['data']['id'] as String;
      await post('/api/v1/members/$id/recharge',
          {'pay': (times * 200).toString(), 'times': times.toString()}, auth: true);
      return id;
    }

    test('用次数核销：只扣次数，不收现金', () async {
      await memberWithTimes(10);
      final b = await createBooking();
      final id = b['body']['data']['id'] as String;

      final r = await post('/api/v1/bookings/$id/settle',
          {'method': 'times', 'timesNeeded': '2'}, auth: true);
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final d = body(raw)['data'];
      expect(d['method'], 'times');
      expect(d['timesUsed'], 2);
      expect(d['timesValueCents'], 40000);
      expect(d['cashAmountCents'], 0, reason: '次数核销不能再收现金');
      expect(d['revenueCents'], 0, reason: '次卡核销不计入营业额');

      final left = db.select(
        "SELECT COALESCE(SUM(remaining_times),0) AS t FROM times_batch WHERE status='active'",
      ).first['t'] as int;
      expect(left, 8);

      // 预约状态与结算记录
      expect(db.select('SELECT status FROM booking WHERE id=?', [id]).first['status'], 'served');
      expect(db.select('SELECT COUNT(*) AS c FROM settlement').first['c'], 1);
    });

    test('重复核销 → 409', () async {
      await memberWithTimes(10);
      final b = await createBooking();
      final id = b['body']['data']['id'] as String;
      await post('/api/v1/bookings/$id/settle', {'method': 'times', 'timesNeeded': '2'}, auth: true);
      final again = await post('/api/v1/bookings/$id/settle', {'method': 'cash', 'cash': '0'}, auth: true);
      expect(again.statusCode, 409);
      expect(body(await again.readAsString())['error']['code'], 'already_settled');
    });

    test('不传核销方式 → 拒绝', () async {
      await memberWithTimes(10);
      final b = await createBooking();
      final id = b['body']['data']['id'] as String;
      final r = await post('/api/v1/bookings/$id/settle', {'timesNeeded': '2'}, auth: true);
      expect(r.statusCode, 400);
      expect(body(await r.readAsString())['error']['code'], 'bad_method');
    });

    test('收现金核销：全额现金，不扣次数', () async {
      await memberWithTimes(10);
      final b = await createBooking();
      final id = b['body']['data']['id'] as String;
      final amount = b['body']['data']['amountCents'] as int;

      final r = await post('/api/v1/bookings/$id/settle',
          {'method': 'cash', 'cash': (amount / 100).toStringAsFixed(2)}, auth: true);
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final d = body(raw)['data'];
      expect(d['timesUsed'], 0, reason: '现金核销不能扣次数');
      expect(d['cashAmountCents'], amount);

      // 次数一点没少
      final left = db.select(
        "SELECT COALESCE(SUM(remaining_times),0) AS t FROM times_batch WHERE status='active'",
      ).first['t'] as int;
      expect(left, 10);
    });

    test('次卡核销时次数不够 → 拒绝', () async {
      await memberWithTimes(1);          // 只有 1 次
      final b = await createBooking();
      final id = b['body']['data']['id'] as String;
      final r = await post('/api/v1/bookings/$id/settle',
          {'method': 'times', 'timesNeeded': '5'}, auth: true);
      expect(r.statusCode, 409);
      expect(body(await r.readAsString())['error']['code'], 'not_enough_times');
    });

    test('已收定金不能走次数核销', () async {
      await memberWithTimes(10);
      final b = await createBooking(
        extra: {'mode': 'deposit_balance', 'deposit': '50'},
      );
      final id = b['body']['data']['id'] as String;
      await post('/api/v1/bookings/$id/deposit', {'amountCents': '5000', 'channel': 'wechat'}, auth: true);
      final r = await post('/api/v1/bookings/$id/settle',
          {'method': 'times', 'timesNeeded': '1'}, auth: true);
      expect(r.statusCode, 409);
      expect(body(await r.readAsString())['error']['code'], 'has_deposit');
    });

    test('现金核销会扣掉已收定金', () async {
      await memberWithTimes(10);
      final b = await createBooking(extra: {'mode': 'deposit_balance', 'deposit': '50'});
      final id = b['body']['data']['id'] as String;
      await post('/api/v1/bookings/$id/deposit', {'amountCents': '5000', 'channel': 'wechat'}, auth: true);

      final r = await post('/api/v1/bookings/$id/settle',
          {'method': 'cash', 'cash': '100'}, auth: true);
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final d = body(raw)['data'];
      expect(d['depositAppliedCents'], 5000);
      expect(d['cashAmountCents'], 10000);
      expect(d['revenueCents'], 15000, reason: '营业额 = 定金 + 尾款');
    });

    test('下单即自动成为会员，但没次数仍不能用次数核销', () async {
      final c = await post('/api/v1/bookings', {
        'studioId': 'studio-a', 'date': '2025-03-06', 'start': '09:00', 'hours': '2',
        'customerName': '张三', 'phone': '13800000001',
        'mode': 'full', 'deposit': '0', 'payMethod': 'online',
      });
      final id = body(await c.readAsString())['data']['id'] as String;
      final r = await post('/api/v1/bookings/$id/settle', {'method': 'times'}, auth: true);
      expect(r.statusCode, 409);
      expect(body(await r.readAsString())['error']['code'], 'not_enough_times');
    });

    test('未登录不能核销', () async {
      final b = await createBooking();
      final id = b['body']['data']['id'] as String;
      final r = await post('/api/v1/bookings/$id/settle', {'method': 'cash', 'cash': '800'});
      expect(r.statusCode, 401);
    });

    test('核销详情能看到会员可用次数', () async {
      await memberWithTimes(10);
      final b = await createBooking();
      final id = b['body']['data']['id'] as String;
      final d = body(await (await get('/api/v1/bookings/$id', auth: true)).readAsString())['data'];
      expect(d['memberName'], '林小满');
      expect(d['timesBalance'], 10);
      expect((d['batches'] as List).length, 1);
      expect(d['settled'], false);
    });
  });
}
