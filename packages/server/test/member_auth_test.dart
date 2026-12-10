import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 会员自助登录：手机号 + 4 位取件码
void main() {
  late Database db;
  late Handler app;
  late String staffCookie;
  late String memberId;

  Future<Response> post(String path, Map<String, String> form, {String? cookie}) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: form).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (cookie != null) 'cookie': cookie,
          })));

  Future<Response> get(String path, {String? cookie}) => Future.value(
      app(Request('GET', Uri.parse('http://x$path'),
          headers: {if (cookie != null) 'cookie': cookie})));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  Future<String> loginCookie(String phone, String pin) async {
    final r = await post('/api/v1/member/login', {'phone': phone, 'pin': pin});
    expect(r.statusCode, 200, reason: await r.readAsString());
    return r.headers['set-cookie']!.split(';').first;
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    seedShow(db);
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));

    final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'});
    staffCookie = login.headers['set-cookie']!.split(';').first;

    await post('/api/v1/members', {'name': '林小满', 'phone': '13800001234'}, cookie: staffCookie);
    memberId = db.select('SELECT id FROM member').first['id'] as String;
  });

  tearDown(() => db.dispose());

  group('新建会员（旧后台下线后唯一入口）', () {
    test('建会员成功，重复手机号被拒', () async {
      final r = await post('/api/v1/members',
          {'name': '新客人', 'phone': '13600006666', 'pin': '2468'}, cookie: staffCookie);
      expect(r.statusCode, 200);
      final d = body(await r.readAsString())['data'];
      expect(d['hasPin'], true);
      expect(db.select("SELECT COUNT(*) AS c FROM member WHERE phone='13600006666'").first['c'], 1);

      final dup = await post('/api/v1/members',
          {'name': '重复', 'phone': '13600006666'}, cookie: staffCookie);
      expect(dup.statusCode, 409);
    });

    test('手机号不合法 → 400', () async {
      final r = await post('/api/v1/members', {'name': 'x', 'phone': '123'}, cookie: staffCookie);
      expect(r.statusCode, 400);
    });

    test('建号时带的取件码可以直接登录', () async {
      await post('/api/v1/members',
          {'name': '直登', 'phone': '13600007777', 'pin': '1357'}, cookie: staffCookie);
      final cookie = await loginCookie('13600007777', '1357');
      final me = await get('/api/v1/member/me', cookie: cookie);
      expect(body(await me.readAsString())['data']['name'], '直登');
    });

    test('未登录不能建会员', () async {
      final r = await post('/api/v1/members', {'name': 'x', 'phone': '13600008888'});
      expect(r.statusCode, 401);
    });
  });

  group('设置取件码', () {
    test('店员可以设置 4 位码，库里不是明文', () async {
      final r = await post('/api/v1/members/$memberId/pin', {'pin': '3721'}, cookie: staffCookie);
      expect(r.statusCode, 200);
      final hash = db.select('SELECT pin_hash FROM member WHERE id=?', [memberId]).first['pin_hash'];
      expect(hash, isNot('3721'));
      expect(hash, startsWith('pbkdf2\$'));
    });

    test('非 4 位数字被拒', () async {
      for (final bad in ['123', '12345', 'abcd', '']) {
        final r = await post('/api/v1/members/$memberId/pin', {'pin': bad}, cookie: staffCookie);
        expect(r.statusCode, 400, reason: 'pin=$bad 应被拒绝');
      }
    });

    test('未登录不能设置', () async {
      final r = await post('/api/v1/members/$memberId/pin', {'pin': '3721'});
      expect(r.statusCode, 401);
    });
  });

  group('会员登录', () {
    setUp(() async {
      await post('/api/v1/members/$memberId/pin', {'pin': '3721'}, cookie: staffCookie);
    });

    test('手机号 + 正确码 → 拿到 member_sid', () async {
      final r = await post('/api/v1/member/login', {'phone': '13800001234', 'pin': '3721'});
      expect(r.statusCode, 200);
      expect(r.headers['set-cookie'], contains('member_sid='));
      expect(r.headers['set-cookie'], contains('HttpOnly'));
    });

    test('code 错误 → 401，且不泄露手机号是否存在', () async {
      final r1 = await post('/api/v1/member/login', {'phone': '13800001234', 'pin': '0000'});
      expect(r1.statusCode, 401);
      final r2 = await post('/api/v1/member/login', {'phone': '13900009999', 'pin': '0000'});
      expect(r2.statusCode, 401);
      expect(body(await r1.readAsString())['error']['message'],
          body(await r2.readAsString())['error']['message']);
    });

    test('连续错 5 次锁定', () async {
      for (var i = 0; i < 5; i++) {
        await post('/api/v1/member/login', {'phone': '13800001234', 'pin': '0000'});
      }
      final r = await post('/api/v1/member/login', {'phone': '13800001234', 'pin': '3721'});
      expect(r.statusCode, 429, reason: '锁定后即使密码正确也要等');
    });

    test('没设过码 → 409 提示到店设置', () async {
      await post('/api/v1/members', {'name': '没设码', 'phone': '13700007777'}, cookie: staffCookie);
      final r = await post('/api/v1/member/login', {'phone': '13700007777', 'pin': '1234'});
      expect(r.statusCode, 409);
    });

    test('停用会员不能登录', () async {
      db.execute("UPDATE member SET status='frozen' WHERE id=?", [memberId]);
      final r = await post('/api/v1/member/login', {'phone': '13800001234', 'pin': '3721'});
      expect(r.statusCode, 403);
    });
  });

  group('我的预约', () {
    test('返回本人的影棚 / 正片 / 场照订单', () async {
      await post('/api/v1/members/$memberId/pin', {'pin': '3721'}, cookie: staffCookie);
      final cookie = await loginCookie('13800001234', '3721');

      // 影棚
      final studioId = db.select('SELECT id FROM studio LIMIT 1').first['id'] as String;
      await post('/api/v1/bookings', {
        'studioId': studioId,
        'date': '2025-06-01', 'start': '14:00', 'hours': '2',
        'customerName': '林小满', 'phone': '13800001234', 'mode': 'full',
      });

      // 正片
      await post('/api/v1/track2/photo-orders', {
        'theme': '秋日', 'date': '2026-12-17', 'period': 'afternoon',
        'customerName': '林小满', 'wechat': '123456789', 'phone': '13800001234',
      });

      // 场照
      await post('/api/v1/track2/event-orders', {
        'series': '角色',
        'slotId': 'ev1s1', 'customerName': '林小满', 'phone': '13800001234',
        'cosName': '禾禾',
      });

      final r = await get('/api/v1/member/bookings', cookie: cookie);
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final d = body(raw)['data'];

      expect((d['studio'] as List).length, 1);
      expect((d['photo'] as List).length, 1);
      expect((d['event'] as List).length, 1);
      expect(d['studio'][0]['studioName'], isNotEmpty);
      expect(d['photo'][0]['serviceName'], '正片拍摄');
      expect(d['event'][0]['voucherCode'].toString().length, 5);
    });

    test('看不到别人的订单', () async {
      await post('/api/v1/members/$memberId/pin', {'pin': '3721'}, cookie: staffCookie);
      final cookie = await loginCookie('13800001234', '3721');
      await post('/api/v1/track2/photo-orders', { 'theme': '测试主题', 'date': '2026-12-17', 'period': 'afternoon', 'customerName': '别人', 'wechat': '123456789', 'phone': '13900001111',
      });
      final d = body(await (await get('/api/v1/member/bookings', cookie: cookie)).readAsString())['data'];
      expect((d['photo'] as List).length, 0);
    });

    test('未登录 → 401', () async {
      expect((await get('/api/v1/member/bookings')).statusCode, 401);
    });
  });

  group('我的账户', () {
    test('返回剩余次数与充值记录', () async {
      await post('/api/v1/members/$memberId/pin', {'pin': '3721'}, cookie: staffCookie);
      await post('/api/v1/members/$memberId/recharge', {'planId': 'plan-normal', 'channel': 'wechat'},
          cookie: staffCookie);
      final cookie = await loginCookie('13800001234', '3721');

      final r = await get('/api/v1/member/me', cookie: cookie);
      expect(r.statusCode, 200);
      final d = body(await r.readAsString())['data'];
      expect(d['name'], '林小满');
      expect(d['timesBalance'], 10);
      expect((d['batches'] as List).length, 1);
      expect((d['recharges'] as List).length, 1);
    });

    test('未登录 → 401', () async {
      final r = await get('/api/v1/member/me');
      expect(r.statusCode, 401);
    });

    test('退出后会话失效', () async {
      await post('/api/v1/members/$memberId/pin', {'pin': '3721'}, cookie: staffCookie);
      final cookie = await loginCookie('13800001234', '3721');
      await post('/api/v1/member/logout', {}, cookie: cookie);
      final r = await get('/api/v1/member/me', cookie: cookie);
      expect(r.statusCode, 401);
    });

    test('重设取件码会踢掉已登录设备', () async {
      await post('/api/v1/members/$memberId/pin', {'pin': '3721'}, cookie: staffCookie);
      final cookie = await loginCookie('13800001234', '3721');
      await post('/api/v1/members/$memberId/pin', {'pin': '8888'}, cookie: staffCookie);
      final r = await get('/api/v1/member/me', cookie: cookie);
      expect(r.statusCode, 401);
    });

    test('会员会话不能当店员会话用', () async {
      await post('/api/v1/members/$memberId/pin', {'pin': '3721'}, cookie: staffCookie);
      final cookie = await loginCookie('13800001234', '3721');
      final r = await get('/api/v1/members', cookie: cookie);
      expect(r.statusCode, 401, reason: '会员 cookie 不能访问后台接口');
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
