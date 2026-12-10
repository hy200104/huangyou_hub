import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 多天场照：后台列表的时段汇总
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

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    db.execute(
      "INSERT INTO show_event (id, store_id, name, event_date, end_date, open, "
      "price_per_shot_cents, created_at) VALUES ('ev','store-1','展','2027-01-01','2027-01-03',1,2000,"
      "'2025-03-01 10:00:00')",
    );
    for (final r in [('a', '2027-01-01', '9:30'), ('b', '2027-01-02', '14:00')]) {
      db.execute(
        'INSERT INTO show_slot (id, event_id, slot_date, time_range, total, left_count, sort_no) '
        'VALUES (?,?,?,?,2,2,1)',
        [r.$1, 'ev', r.$2, r.$3],
      );
    }
    final l = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'});
    ck = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  test('后台订单列表给出多天时段汇总', () async {
    await post('/api/v1/track2/event-orders', {
      'customerName': '甲', 'phone': '13800000001', 'cosName': 'CN', 'series': 'x',
      'items': jsonEncode([
        {'slotId': 'a', 'shots': 1},
        {'slotId': 'b', 'shots': 2},
      ]),
    });
    final r = await get('/api/v1/track2/event-orders', auth: true);
    final d = B(await r.readAsString())['data'];
    final row = (d['items'] as List).first as Map;
    expect(row['lineCount'], 2);
    expect(row['slotSummary'], '01-01 9:30 · x（1 张） / 01-02 14:00 · x（2 张）');
    expect(row['expectedShots'], 3);
  });

  test('后台 events/all 的时段带日期', () async {
    final r = await get('/api/v1/track2/events/all', auth: true);
    final ev = (B(await r.readAsString())['data'] as List).first as Map;
    final slots = ev['slots'] as List;
    expect(slots.map((s) => s['date']).toSet(), {'2027-01-01', '2027-01-02'});
  });
}
