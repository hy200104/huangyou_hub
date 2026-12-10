import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 场照多天多时段：一次下单可含多天，各天时段独立
void main() {
  late Database db;
  late Handler app;
  late String ck;

  Map<String, dynamic> B(String s) => jsonDecode(s) as Map<String, dynamic>;
  Future<Response> post(String p, [Map<String, String> f = const {}, bool auth = false]) =>
      Future.value(app(Request('POST', Uri.parse('http://x$p'),
          body: Uri(queryParameters: f).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': ck,
          })));
  Future<Response> get(String p, {bool auth = false}) => Future.value(app(Request(
      'GET', Uri.parse('http://x$p'), headers: {if (auth) 'cookie': ck})));

  void seed() {
    db.execute(
      "INSERT INTO show_event (id, store_id, name, event_date, end_date, open, "
      "price_per_shot_cents, created_at) VALUES ('me','store-1','三天展','2027-02-01','2027-02-03',1,2000,"
      "'2025-03-01 10:00:00')",
    );
    for (final r in [('s1', '2027-02-01', '9:30'), ('s2', '2027-02-01', '10:20'),
                     ('s3', '2027-02-02', '14:00'), ('s4', '2027-02-03', '16:00')]) {
      db.execute(
        'INSERT INTO show_slot (id, event_id, slot_date, time_range, total, left_count, sort_no) '
        'VALUES (?,?,?,?,2,2,1)',
        [r.$1, 'me', r.$2, r.$3],
      );
    }
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    seed();
    final l = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'});
    ck = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  test('顾客端能拿到每天的时段和日期', () async {
    final r = await get('/api/v1/track2/events');
    final d = B(await r.readAsString())['data'] as List;
    final ev = d.first as Map;
    expect(ev['endDate'], '2027-02-03');
    final slots = ev['slots'] as List;
    expect(slots.length, 4);
    expect(slots.map((s) => s['date']).toSet(),
        {'2027-02-01', '2027-02-02', '2027-02-03'});
  });

  test('一次下单包含多天多个时段', () async {
    final r = await post('/api/v1/track2/event-orders', {
      'customerName': '甲', 'phone': '13800000001', 'cosName': 'CN', 'series': 'x',
      'remark': '',
      'items': jsonEncode([
        {'slotId': 's1', 'shots': 2},
        {'slotId': 's3', 'shots': 1},
      ]),
    });
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    final d = B(raw)['data'] as Map<String, dynamic>;
    expect(d['shots'], 3);
    expect(d['amountCents'], 6000);
    final lines = d['lines'] as List;
    expect(lines.length, 2);
    expect(lines.map((l) => l['date']).toList(), ['2027-02-01', '2027-02-02']);

    // 明细落库
    expect(db.select('SELECT COUNT(*) AS c FROM event_order_item').first['c'], 2);
    // 名额各扣 1
    expect(db.select("SELECT left_count FROM show_slot WHERE id='s1'").first['left_count'], 1);
    expect(db.select("SELECT left_count FROM show_slot WHERE id='s3'").first['left_count'], 1);
    // 未选的时段不受影响
    expect(db.select("SELECT left_count FROM show_slot WHERE id='s2'").first['left_count'], 2);
  });

  test('同一时段不能重复选', () async {
    final r = await post('/api/v1/track2/event-orders', {
      'customerName': '甲', 'phone': '13800000002', 'cosName': 'CN', 'series': 'x',
      'items': jsonEncode([
        {'slotId': 's1', 'shots': 1},
        {'slotId': 's1', 'shots': 1},
      ]),
    });
    expect(r.statusCode, 400);
    expect(B(await r.readAsString())['error']['code'], 'dup_slot');
  });

  test('跨展会混合选择被拒', () async {
    db.execute(
      "INSERT INTO show_event (id, store_id, name, event_date, open, price_per_shot_cents, created_at) "
      "VALUES ('oe','store-1','另一个','2027-03-01',1,2000,'2025-03-01 10:00:00')",
    );
    db.execute(
      'INSERT INTO show_slot (id, event_id, slot_date, time_range, total, left_count, sort_no) '
      "VALUES ('o1','oe','2027-03-01','9:00',2,2,1)",
    );
    final r = await post('/api/v1/track2/event-orders', {
      'customerName': '甲', 'phone': '13800000003', 'cosName': 'CN', 'series': 'x',
      'items': jsonEncode([
        {'slotId': 's1', 'shots': 1},
        {'slotId': 'o1', 'shots': 1},
      ]),
    });
    expect(r.statusCode, 400);
    expect(B(await r.readAsString())['error']['code'], 'cross_event');
  });

  test('取消订单把每个时段的名额都还回去', () async {
    final r = await post('/api/v1/track2/event-orders', {
      'customerName': '甲', 'phone': '13800000004', 'cosName': 'CN', 'series': 'x',
      'items': jsonEncode([
        {'slotId': 's1', 'shots': 1},
        {'slotId': 's4', 'shots': 1},
      ]),
    });
    final rawCreate = await r.readAsString();
    expect(r.statusCode, 200, reason: rawCreate);
    final id = B(rawCreate)['data']['id'] as String;
    await post('/api/v1/track2/event-orders/$id/status', {'status': 'cancelled'}, true);
    expect(db.select("SELECT left_count FROM show_slot WHERE id='s1'").first['left_count'], 2);
    expect(db.select("SELECT left_count FROM show_slot WHERE id='s4'").first['left_count'], 2);
  });

  test('后台可按时段所在日期新增，并可一键套用到其他天', () async {
    final add = await post('/api/v1/admin/events/me/slots',
        {'time': '18:00', 'total': '3', 'date': '2027-02-02'}, true);
    expect(add.statusCode, 200, reason: await add.readAsString());

    final copy = await post('/api/v1/admin/events/me/slots/copy', {'from': '2027-02-02'}, true);
    expect(copy.statusCode, 200, reason: await copy.readAsString());
    // 18:00 应补到另外两天；已有的同名时段不重复
    final rows = db.select(
      "SELECT slot_date FROM show_slot WHERE event_id='me' AND time_range='18:00' ORDER BY slot_date",
    );
    expect(rows.map((r) => r['slot_date']).toList(),
        ['2027-02-01', '2027-02-02', '2027-02-03']);
    // 源日期本身不重复添加（14:00 本来就在 02-02，套用后不应变成两份）
    expect(db.select(
      "SELECT COUNT(*) AS c FROM show_slot WHERE event_id='me' "
      "AND slot_date='2027-02-02' AND time_range='14:00'",
    ).first['c'], 1, reason: '已有时段不重复添加');
  });

test('新建展会自带的默认时段落在首日，不会混进其他天', () async {
    final r = await post('/api/v1/admin/events',
        {'name': '默认时段展会', 'date': '2027-03-01', 'endDate': '2027-03-03',
         'pricePerShot': '20'},
        true);
    final rawCreate = await r.readAsString();
    expect(r.statusCode, 200, reason: rawCreate);
    final id = B(rawCreate)['data']['id'] as String;
    final rows = db.select(
      'SELECT slot_date, COUNT(*) AS c FROM show_slot WHERE event_id=? GROUP BY slot_date', [id],
    );
    expect(rows.length, 1, reason: '默认时段只应属于首日');
    expect(rows.first['slot_date'], '2027-03-01');
    expect(rows.first['c'], greaterThan(0));
  });
}
