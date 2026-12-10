import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 轨道二（正片 / 场照）与轨道一（影棚次卡）必须互不影响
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

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    seedShow(db);
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await post('/login',
        {'password': 'shop2025', 'password2': 'shop2025'}, auth: false);
    cookie = login.headers['set-cookie']!.split(';').first;
  });

  tearDown(() => db.dispose());

  group('展会（公开）', () {
    test('展会列表带时段剩余名额', () async {
      final r = await get('/api/v1/track2/events', auth: false);
      final d = body(await r.readAsString())['data'] as List;
      expect(d.length, 1);
      expect((d[0]['slots'] as List).length, 1);
      expect(d[0]['slots'][0]['left'], 8);
    });
  });

  group('正片下单', () {
    test('下单成功并写入独立收款流水（单价 × 小时）', () async {
      final r = await post('/api/v1/track2/photo-orders', {
        'customerName': '林小满', 'phone': '13800001234',
        'theme': '秋日胶片', 'scene': 'outdoor', 'date': '2026-12-17', 'period': 'afternoon',
        'wechat': 'linxm', 'costume': '风衣',
      });
      expect(r.statusCode, 200);
      final d = body(await r.readAsString())['data'];
      expect(d['amountCents'], 16000, reason: '¥80/小时 × 2 小时');
      expect(d['orderNo'], startsWith('PH'));

      // 下单只是待确认，还没收钱
      expect(db.select('SELECT COUNT(*) AS c FROM track2_payment').first['c'], 0,
          reason: '下单不收钱，等店家确认后再入账');

      // 店家确认收款
      final c = await post('/api/v1/track2/photo-orders/${d['id']}/collect', {'channel': 'wechat'});
      expect(c.statusCode, 200, reason: await c.readAsString());

      final pay = db.select('SELECT * FROM track2_payment').single;
      expect(pay['order_kind'], 'photo');
      expect(pay['amount_cents'], 16000);
      expect(pay['channel'], 'wechat');
    });

    test('同一单不能重复收款', () async {
      final r = await post('/api/v1/track2/photo-orders', {
        'theme': '测试主题', 'date': '2026-12-17', 'period': 'afternoon', 'customerName': '林小满', 'phone': '13800001234', 'wechat': '123456789',
      });
      final id = body(await r.readAsString())['data']['id'] as String;
      final first = await post('/api/v1/track2/photo-orders/$id/collect', {'channel': 'cash'});
      expect(first.statusCode, 200);
      final again = await post('/api/v1/track2/photo-orders/$id/collect', {'channel': 'cash'});
      expect(again.statusCode, 409, reason: '重复收款必须拒绝');
      expect(db.select('SELECT COUNT(*) AS c FROM track2_payment').first['c'], 1);
    });

    test('收款后订单带上 paidAt，列表里能看出已收', () async {
      final r = await post('/api/v1/track2/photo-orders', {
        'theme': '测试主题', 'date': '2026-12-17', 'period': 'afternoon', 'customerName': '林小满', 'phone': '13800001234', 'wechat': '123456789',
      });
      final id = body(await r.readAsString())['data']['id'] as String;
      await post('/api/v1/track2/photo-orders/$id/collect', {'channel': 'alipay'});
      final list = body(await (await get('/api/v1/track2/photo-orders')).readAsString())['data'];
      final row = (list['items'] as List).firstWhere((x) => x['id'] == id);
      expect(row['paidAt'], isNotEmpty);
      expect(row['payChannel'], 'alipay');
    });

    test('手机号不合法 → 400', () async {
      final r = await post('/api/v1/track2/photo-orders', {
        'theme': '测试主题', 'date': '2026-12-17', 'period': 'afternoon', 'customerName': 'x', 'wechat': '123456789', 'phone': '123',
      });
      expect(r.statusCode, 400);
      expect(db.select('SELECT COUNT(*) AS c FROM photo_order').first['c'], 0);
    });
  });

  group('场照下单与名额', () {
    test('下单扣名额，取消后退回', () async {
      final before = db.select("SELECT left_count FROM show_slot WHERE id='ev1s1'").first['left_count'] as int;
      final r = await post('/api/v1/track2/event-orders', {
        'slotId': 'ev1s1', 'customerName': '苏禾', 'phone': '13700003333',
        'cosName': '禾禾', 'series': '原神', 'expectedShots': '20',
      });
      expect(r.statusCode, 200);
      final d = body(await r.readAsString())['data'];
      expect((d['voucherCode'] as String).length, 5);
      // 计价改为「展会单价 × 张数」：默认单价 20 元/张 × 20 张
      expect(d['amountCents'], 2000 * 20);

      expect(db.select("SELECT left_count FROM show_slot WHERE id='ev1s1'").first['left_count'],
          before - 1);

      final cancel = await post('/api/v1/track2/event-orders/${d['id']}/status', {'status': 'cancelled'});
      expect(cancel.statusCode, 200);
      expect(db.select("SELECT left_count FROM show_slot WHERE id='ev1s1'").first['left_count'],
          before, reason: '取消必须把名额还回去');
    });

    test('名额为 0 时拒单', () async {
      db.execute("UPDATE show_slot SET left_count=0 WHERE id='ev1s1'");
      final r = await post('/api/v1/track2/event-orders', {
        'series': '角色',
        'slotId': 'ev1s1', 'customerName': '苏禾', 'phone': '13700003333',
      });
      expect(r.statusCode, 409);
      expect(db.select('SELECT COUNT(*) AS c FROM event_order').first['c'], 0);
    });

    test('后台可调整名额', () async {
      final r = await post('/api/v1/track2/events/ev1/slots/ev1s1', {'left': '3'});
      expect(r.statusCode, 200);
      expect(db.select("SELECT left_count FROM show_slot WHERE id='ev1s1'").first['left_count'], 3);
    });
  });

  group('两套账互不干扰', () {
    test('轨道二收款不进影棚日结', () async {
      // 影棚侧充值一次
      await post('/api/v1/members', {'name': '林小满', 'phone': '13800001234'});
      final mid = db.select('SELECT id FROM member').first['id'] as String;
      await post('/api/v1/members/$mid/recharge', {'planId': 'plan-normal', 'channel': 'wechat'});

      // 轨道二下单 + 确认收款
      final pr = await post('/api/v1/track2/photo-orders', {
        'theme': '测试主题', 'date': '2026-12-17', 'period': 'afternoon', 'customerName': '林小满', 'wechat': '123456789', 'phone': '13800001234',
      });
      final pid = body(await pr.readAsString())['data']['id'];
      await post('/api/v1/track2/photo-orders/$pid/collect', {'channel': 'wechat'});

      final studioCash = db.select(
        "SELECT COUNT(*) AS c FROM payment_record WHERE biz_type='recharge'",
      ).first['c'] as int;
      final track2Count = db.select('SELECT COUNT(*) AS c FROM track2_payment').first['c'] as int;
      expect(studioCash, 1, reason: '影棚只有充值这一笔');
      expect(track2Count, 1, reason: '轨道二只有正片这一笔');

      // 影棚日结接口不应包含轨道二金额
      final dc = body(await (await get('/api/v1/dayclose?date=2025-03-01')).readAsString())['data'];
      expect(dc['cashCents'], 200000, reason: '只算影棚充值 2000 元');
    });
  });

  group('独立统计', () {
    test('轨道二概览只统计自己的单据', () async {
      await post('/api/v1/track2/photo-orders', {
        'theme': '测试主题', 'date': '2026-12-17', 'period': 'afternoon', 'customerName': '林小满', 'wechat': '123456789', 'phone': '13800001234',
      });
      await post('/api/v1/track2/event-orders', {
        'series': '角色',
        'slotId': 'ev1s1', 'customerName': '苏禾', 'phone': '13700003333',
      });
      final d = body(await (await get('/api/v1/track2/overview')).readAsString())['data'];
      expect(d['photoOrders'], 1);
      expect(d['eventOrders'], 1);
      expect(d['ledger'], 'track2_payment');
    });
  });
}

/// 测试用的展会 + 时段（迁移里已经不放示例数据了，各测试自己建）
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
