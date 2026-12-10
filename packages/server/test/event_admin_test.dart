import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 展会与名额的增删改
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

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    seedShow(db);
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, auth: false);
    cookie = login.headers['set-cookie']!.split(';').first;
  });

  tearDown(() => db.dispose());

  group('展会时间段', () {
    test('可以设置开始与结束日期', () async {
      final r = await post('/api/v1/admin/events', {
        'name': '三天漫展', 'date': '2025-09-20', 'endDate': '2025-09-22',
        'pricePerShot': '20',
      });
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final id = body(raw)['data']['id'] as String;
      final row = db.select('SELECT * FROM show_event WHERE id=?', [id]).single;
      expect(row['event_date'], '2025-09-20');
      expect(row['end_date'], '2025-09-22');
    });

    test('不填结束日期时等于开始日期', () async {
      final r = await post('/api/v1/admin/events',
          {'name': '单日展', 'date': '2025-10-01', 'pricePerShot': '20'});
      final id = body(await r.readAsString())['data']['id'] as String;
      final row = db.select('SELECT * FROM show_event WHERE id=?', [id]).single;
      expect(row['end_date'], '2025-10-01');
    });

    test('结束早于开始 → 400', () async {
      final r = await post('/api/v1/admin/events', {
        'name': '倒序', 'date': '2025-09-20', 'endDate': '2025-09-10', 'pricePerShot': '20',
      });
      expect(r.statusCode, 400);
      expect(body(await r.readAsString())['error']['message'], contains('结束日期不能早于'));
    });

    test('编辑可以改时间段', () async {
      final c = await post('/api/v1/admin/events',
          {'name': '改期', 'date': '2025-09-20', 'endDate': '2025-09-21', 'pricePerShot': '20'});
      final id = body(await c.readAsString())['data']['id'] as String;
      await post('/api/v1/admin/events', {
        'id': id, 'name': '改期', 'date': '2025-10-05', 'endDate': '2025-10-07',
        'pricePerShot': '20',
      });
      final row = db.select('SELECT * FROM show_event WHERE id=?', [id]).single;
      expect(row['event_date'], '2025-10-05');
      expect(row['end_date'], '2025-10-07');
    });

    test('公开接口返回端到端日期', () async {
      await post('/api/v1/admin/events',
          {'name': '区间展', 'date': '2025-09-20', 'endDate': '2025-09-23', 'pricePerShot': '20'});
      final d = body(await (await Future.value(app(Request('GET',
          Uri.parse('http://x/api/v1/track2/events'))))).readAsString())['data'] as List;
      final ev = d.firstWhere((x) => x['name'] == '区间展');
      expect(ev['date'], '2025-09-20');
      expect(ev['endDate'], '2025-09-23');
    });
  });

  group('每张单价', () {
    test('单价保存后，下单金额 = 单价 × 张数', () async {
      final c = await post('/api/v1/admin/events',
          {'name': '计价展会', 'date': '2025-09-20', 'pricePerShot': '35'});
      final id = body(await c.readAsString())['data']['id'] as String;
      final slot = db.select(
        'SELECT id FROM show_slot WHERE event_id=? ORDER BY sort_no LIMIT 1', [id],
      ).first['id'] as String;

      final r = await post('/api/v1/track2/event-orders', {
        'slotId': slot, 'customerName': 'QQ123', 'phone': '13700003333',
        'cosName': '禾禾', 'series': '雷电将军', 'expectedShots': '4',
      }, auth: false);
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      expect(body(raw)['data']['amountCents'], 14000, reason: '35 元 × 4 张');
    });

    test('单价必填且大于 0', () async {
      expect((await post('/api/v1/admin/events', {'name': 'x', 'date': '2025-09-20'})).statusCode, 400);
      expect((await post('/api/v1/admin/events',
          {'name': 'x', 'date': '2025-09-20', 'pricePerShot': '0'})).statusCode, 400);
    });

    test('改单价只影响新订单', () async {
      final c = await post('/api/v1/admin/events',
          {'name': '改价展会', 'date': '2025-09-20', 'pricePerShot': '20'});
      final id = body(await c.readAsString())['data']['id'] as String;
      final slotId = db.select(
        'SELECT id FROM show_slot WHERE event_id=? ORDER BY sort_no LIMIT 1', [id],
      ).first['id'] as String;

      await post('/api/v1/track2/event-orders',
          {'slotId': slotId, 'customerName': 'A', 'phone': '13700003333',
           'series': '角色', 'expectedShots': '2'},
          auth: false);
      // 两单可能同秒创建，按客户名取，别靠时间排序
      final first = db.select(
        "SELECT amount_cents FROM event_order WHERE customer_name='A'",
      ).first['amount_cents'];
      expect(first, 4000, reason: '20 元 × 2 张');

      await post('/api/v1/admin/events',
          {'id': id, 'name': '改价展会', 'date': '2025-09-20', 'pricePerShot': '50'});
      db.execute('UPDATE show_slot SET left_count=1 WHERE id=?', [slotId]);
      final r2 = await post('/api/v1/track2/event-orders',
          {'slotId': slotId, 'customerName': 'B', 'phone': '13700004444',
           'series': '角色', 'expectedShots': '2'},
          auth: false);
      expect(r2.statusCode, 200, reason: '第二单失败：${await r2.readAsString()}');
      final second = db.select(
        "SELECT amount_cents FROM event_order WHERE customer_name='B'",
      ).first['amount_cents'];
      expect(second, 10000, reason: '50 元 × 2 张');
      expect(first, 4000, reason: '老订单不受影响');
    });

    test('公开接口带单价，用户端可显示', () async {
      await post('/api/v1/admin/events',
          {'name': '展示单价', 'date': '2025-09-20', 'pricePerShot': '28'});
      final d = body(await (await Future.value(app(Request('GET',
          Uri.parse('http://x/api/v1/track2/events'))))).readAsString())['data'] as List;
      final ev = d.firstWhere((x) => x['name'] == '展示单价');
      expect(ev['pricePerShotCents'], 2800);
    });
  });

  group('展会', () {
    test('新增时字段真的写进去了（不是默认值）', () async {
      final r = await post('/api/v1/admin/events', {
        'name': '秋季漫展', 'date': '2025-09-20', 'venue': '武汉客厅 A馆', 'city': '武汉',
        'pricePerShot': '30',
      });
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final id = body(raw)['data']['id'] as String;

      final row = db.select('SELECT * FROM show_event WHERE id=?', [id]).single;
      expect(row['name'], '秋季漫展');
      expect(row['event_date'], '2025-09-20');
      expect(row['venue'], '武汉客厅 A馆');
      expect(row['city'], '武汉');
      expect(row['price_per_shot_cents'], 3000, reason: '30 元/张');
    });

    test('名称与日期必填', () async {
      expect((await post('/api/v1/admin/events', {'name': '', 'date': '2025-09-20'})).statusCode, 400);
      expect((await post('/api/v1/admin/events', {'name': 'x', 'date': '9月'})).statusCode, 400);
    });

    test('编辑后数据变化', () async {
      final c = await post('/api/v1/admin/events',
          {'name': '旧名', 'date': '2025-09-20', 'venue': '旧场馆', 'city': '武汉', 'pricePerShot': '30'});
      final id = body(await c.readAsString())['data']['id'] as String;
      await post('/api/v1/admin/events',
          {'id': id, 'name': '新名', 'date': '2025-10-01', 'venue': '新场馆', 'city': '长沙', 'pricePerShot': '45'});

      final row = db.select('SELECT * FROM show_event WHERE id=?', [id]).single;
      expect(row['name'], '新名');
      expect(row['event_date'], '2025-10-01');
      expect(row['venue'], '新场馆');
      expect(row['city'], '长沙');
    });

    test('开关预约', () async {
      final c = await post('/api/v1/admin/events', {'name': 'X', 'date': '2025-09-20', 'pricePerShot': '25'});
      final id = body(await c.readAsString())['data']['id'] as String;
      final r = await post('/api/v1/admin/events/$id/toggle', {});
      expect(body(await r.readAsString())['data']['open'], false);
      expect(db.select('SELECT open FROM show_event WHERE id=?', [id]).first['open'], 0);
    });

    test('有订单的展会不能删', () async {
      await post('/api/v1/track2/event-orders', {
        'series': '角色',
        'slotId': 'ev1s1', 'customerName': '苏禾', 'phone': '13700003333',
      }, auth: false);
      final r = await post('/api/v1/admin/events/ev1/delete', {});
      expect(r.statusCode, 409);
      expect(body(await r.readAsString())['error']['message'], contains('不能删除'));
      expect(db.select("SELECT COUNT(*) AS c FROM show_event WHERE id='ev1'").first['c'], 1);
    });

    test('没有订单的展会可以删，连带时段', () async {
      final c = await post('/api/v1/admin/events', {'name': '临时展会', 'date': '2025-09-20', 'pricePerShot': '25'});
      final id = body(await c.readAsString())['data']['id'] as String;
      await post('/api/v1/admin/events/$id/slots', {'time': '10:00-12:00', 'total': '5'});
      await post('/api/v1/admin/events/$id/delete', {});
      expect(db.select('SELECT COUNT(*) AS c FROM show_event WHERE id=?', [id]).first['c'], 0);
      expect(db.select('SELECT COUNT(*) AS c FROM show_slot WHERE event_id=?', [id]).first['c'], 0);
    });
  });

  group('默认时段', () {
    test('新建展会自动生成 17 个时段，每个名额 1', () async {
      final r = await post('/api/v1/admin/events', {'name': '默认时段展会', 'date': '2025-09-20', 'pricePerShot': '30'});
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final d = body(raw)['data'];
      expect(d['slotCount'], 17);

      final slots = db.select(
        'SELECT * FROM show_slot WHERE event_id=? ORDER BY sort_no', [d['id']],
      );
      expect(slots.length, 17);
      expect(slots.first['time_range'], '9:30');
      expect(slots.last['time_range'], '16:35');
      for (final s in slots) {
        expect(s['total'], 1, reason: '每个时段只接 1 组');
        expect(s['left_count'], 1);
      }
    });

    test('可以要求不生成默认时段', () async {
      final r = await post('/api/v1/admin/events',
          {'name': '空展会', 'date': '2025-09-20', 'withDefaultSlots': '0', 'pricePerShot': '30'});
      final d = body(await r.readAsString())['data'];
      expect(d['slotCount'], 0);
      expect(db.select('SELECT COUNT(*) AS c FROM show_slot WHERE event_id=?', [d['id']]).first['c'], 0);
    });

    test('单个时间也能加时段（不必写区间）', () async {
      final c = await post('/api/v1/admin/events',
          {'name': '单点时段', 'date': '2025-09-20', 'withDefaultSlots': '0', 'pricePerShot': '30'});
      final ev = body(await c.readAsString())['data']['id'] as String;
      final r = await post('/api/v1/admin/events/$ev/slots', {'time': '17:00', 'total': '1'});
      expect(r.statusCode, 200, reason: await r.readAsString());
    });

    test('名额卖光后用户端显示已满', () async {
      final c = await post('/api/v1/admin/events',
          {'name': '满额展会', 'date': '2025-09-20', 'pricePerShot': '30'});
      final ev = body(await c.readAsString())['data']['id'] as String;
      final slot = db.select(
        'SELECT id FROM show_slot WHERE event_id=? ORDER BY sort_no LIMIT 1', [ev],
      ).first['id'] as String;

      await post('/api/v1/track2/event-orders', {
        'series': '角色',
        'slotId': slot, 'customerName': '苏禾', 'phone': '13700003333',
      }, auth: false);

      final left = db.select('SELECT left_count FROM show_slot WHERE id=?', [slot]).first['left_count'];
      expect(left, 0);

      // 第二个订单应被拒绝
      final r = await post('/api/v1/track2/event-orders', {
        'series': '角色',
        'slotId': slot, 'customerName': '第二个', 'phone': '13700004444',
      }, auth: false);
      expect(r.statusCode, 409);
    });
  });

  group('时段', () {
    Future<String> newEvent() async {
      final c = await post('/api/v1/admin/events', {'name': '时段测试', 'date': '2025-09-20', 'pricePerShot': '25'});
      return body(await c.readAsString())['data']['id'] as String;
    }

    test('新增时段带时间和名额', () async {
      final ev = await newEvent();
      final r = await post('/api/v1/admin/events/$ev/slots', {'time': '14:00-16:00', 'total': '12'});
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final id = body(raw)['data']['id'] as String;
      final s = db.select('SELECT * FROM show_slot WHERE id=?', [id]).single;
      expect(s['time_range'], '14:00-16:00');
      expect(s['total'], 12);
      expect(s['left_count'], 12);
    });

    test('时段格式与名额校验', () async {
      final ev = await newEvent();
      expect((await post('/api/v1/admin/events/$ev/slots', {'time': '下午', 'total': '5'})).statusCode, 400);
      expect((await post('/api/v1/admin/events/$ev/slots', {'time': '10:00-12:00', 'total': '0'})).statusCode, 400);
    });

    test('改总名额时剩余自动重算', () async {
      final ev = await newEvent();
      final c = await post('/api/v1/admin/events/$ev/slots', {'time': '10:00-12:00', 'total': '10'});
      final slotId = body(await c.readAsString())['data']['id'] as String;

      // 卖出去 2 个
      db.execute('UPDATE show_slot SET left_count=8 WHERE id=?', [slotId]);

      final r = await post('/api/v1/admin/slots/$slotId', {'total': '15'});
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final s = db.select('SELECT * FROM show_slot WHERE id=?', [slotId]).single;
      expect(s['total'], 15);
      expect(s['left_count'], 13, reason: '卖出 2 个，剩 13');
    });

    test('总名额不能改到比已卖出还小', () async {
      final ev = await newEvent();
      final c = await post('/api/v1/admin/events/$ev/slots', {'time': '10:00-12:00', 'total': '10'});
      final slotId = body(await c.readAsString())['data']['id'] as String;
      db.execute('UPDATE show_slot SET left_count=3 WHERE id=?', [slotId]); // 卖了 7 个

      final r = await post('/api/v1/admin/slots/$slotId', {'total': '5'});
      expect(r.statusCode, 409);
      expect(body(await r.readAsString())['error']['message'], contains('不能小于 7'));
    });

    test('有订单的时段不能删', () async {
      await post('/api/v1/track2/event-orders', {
        'series': '角色',
        'slotId': 'ev1s1', 'customerName': '苏禾', 'phone': '13700003333',
      }, auth: false);
      final r = await post('/api/v1/admin/slots/ev1s1/delete', {});
      expect(r.statusCode, 409);
      expect(db.select("SELECT COUNT(*) AS c FROM show_slot WHERE id='ev1s1'").first['c'], 1);
    });

    test('没有订单的时段可以删', () async {
      final ev = await newEvent();
      final c = await post('/api/v1/admin/events/$ev/slots', {'time': '10:00-12:00', 'total': '5'});
      final slotId = body(await c.readAsString())['data']['id'] as String;
      expect((await post('/api/v1/admin/slots/$slotId/delete', {})).statusCode, 200);
      expect(db.select('SELECT COUNT(*) AS c FROM show_slot WHERE id=?', [slotId]).first['c'], 0);
    });
  });

  test('未登录一律 401', () async {
    expect((await post('/api/v1/admin/events', {'name': 'x', 'date': '2025-09-20', 'pricePerShot': '30'}, auth: false)).statusCode, 401);
    expect((await post('/api/v1/admin/slots/ev1s1', {'total': '5'}, auth: false)).statusCode, 401);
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
