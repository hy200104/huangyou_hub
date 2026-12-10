import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 场照「互勉合作」：金额必须为 0，且不进收款账
void main() {
  late Database db;
  late Handler app;
  late String cookie;

  Future<Response> post(String p, [Map<String, String> f = const {}, bool auth = true]) =>
      Future.value(app(Request('POST', Uri.parse('http://x$p'),
          body: Uri(queryParameters: f).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': cookie,
          })));

  Future<Response> get(String p) =>
      Future.value(app(Request('GET', Uri.parse('http://x$p'), headers: {'cookie': cookie})));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  String seedSlot() {
    db.execute("DELETE FROM show_slot WHERE event_id='ev-test'");
    db.execute("DELETE FROM show_event WHERE id='ev-test'");
    db.execute(
      "INSERT INTO show_event (id, store_id, name, city, venue, event_date, open, "
      "price_per_shot_cents, created_at) "
      "VALUES ('ev-test','store-1','测试展','南阳','会展中心','2026-06-01',1,5000,'2025-03-01 10:00:00')",
    );
    db.execute(
      "INSERT INTO show_slot (id, event_id, time_range, total, left_count) "
      "VALUES ('sl-test','ev-test','14:00-15:00',10,10)",
    );
    return 'sl-test';
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final l = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, false);
    cookie = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  test('普通场照订单按 单价×张数 收费', () async {
    final slot = seedSlot();
    final r = await post('/api/v1/track2/event-orders', {
      'slotId': slot, 'customerName': '张三', 'phone': '13800000001',
      'cosName': 'CN', 'series': '原神', 'expectedShots': '3',
    });
    final d = body(await r.readAsString())['data'];
    expect(d['amountCents'], 15000, reason: '¥50 × 3 张');
    expect(d['isMutual'], false);
  });

  test('互勉订单金额为 0，且不写收款流水', () async {
    final slot = seedSlot();
    final r = await post('/api/v1/track2/event-orders', {
      'slotId': slot, 'customerName': '互勉君', 'phone': '13800000002',
      'cosName': 'CN2', 'series': '崩铁', 'expectedShots': '8', 'mutual': '1',
    });
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    final d = body(raw)['data'];
    expect(d['amountCents'], 0, reason: '互勉必须 0 元');
    expect(d['isMutual'], true);

    // 金额 0 不该产生收款流水
    expect(db.select('SELECT COUNT(*) AS c FROM track2_payment').first['c'], 0);
    // 但订单本身要落库，名额照常占用
    expect(db.select("SELECT amount_cents, is_mutual FROM event_order").first['amount_cents'], 0);
    expect(db.select('SELECT left_count FROM show_slot WHERE id=?', [slot]).first['left_count'], 9);
  });

  test('互勉时展会没设单价也能下单', () async {
    final slot = seedSlot();
    db.execute('UPDATE show_event SET price_per_shot_cents=0 WHERE id=?', ['ev-test']);
    final r = await post('/api/v1/track2/event-orders', {
      'slotId': slot, 'customerName': '互勉君', 'phone': '13800000003',
      'cosName': 'CN3', 'series': '角色', 'expectedShots': '5', 'mutual': '1',
    });
    expect(r.statusCode, 200, reason: await r.readAsString());
  });

  test('非互勉且展会无单价 → 拒绝', () async {
    final slot = seedSlot();
    db.execute('UPDATE show_event SET price_per_shot_cents=0 WHERE id=?', ['ev-test']);
    final r = await post('/api/v1/track2/event-orders', {
      'slotId': slot, 'customerName': '张三', 'phone': '13800000004',
      'cosName': 'CN', 'series': '角色', 'expectedShots': '5',
    });
    expect(r.statusCode, 409);
  });

  test('后台列表能看出哪单是互勉', () async {
    final slot = seedSlot();
    await post('/api/v1/track2/event-orders', {
      'slotId': slot, 'customerName': '互勉君', 'phone': '13800000005',
      'cosName': 'CN5', 'series': '角色', 'expectedShots': '4', 'mutual': '1',
    });
    final d = body(await (await get('/api/v1/track2/event-orders')).readAsString())['data'];
    expect((d['items'] as List).first['isMutual'], true);
    expect((d['items'] as List).first['amountCents'], 0);
  });
}
