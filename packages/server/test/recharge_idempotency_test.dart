import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 1) 管理后台「确认充值」防双击：同一 requestId 只落一单
/// 2) 场照注册会员昵称用 CN，不用 QQ
void main() {
  late Database db;
  late Handler app;
  late String ck;

  Future<Response> post(String p, [Map<String, String> f = const {}, bool auth = false]) =>
      Future.value(app(Request('POST', Uri.parse('http://x$p'),
          body: Uri(queryParameters: f).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': ck,
          })));

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    await post('/login', {'password': 'shop2025', 'password2': 'shop2025'});
    final l = await post('/api/v1/login', {'password': 'shop2025'});
    ck = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  test('同一 requestId 连点两次只产生一张充值单、一个批次', () async {
    await post('/api/v1/members', {'name': '测试会员', 'phone': '13800000001'}, true);
    final mid = db.select('SELECT id FROM member WHERE phone=?', ['13800000001']).first['id'] as String;
    final body = {
      'pay': '300', 'times': '3', 'months': '12', 'channel': 'wechat',
      'requestId': 'req-123',
    };
    final r1 = await post('/api/v1/members/$mid/recharge', body, true);
    final r2 = await post('/api/v1/members/$mid/recharge', body, true);
    expect(r1.statusCode, 200, reason: await r1.readAsString());
    expect(r2.statusCode, 200, reason: await r2.readAsString());

    final orders = db.select('SELECT * FROM recharge_order WHERE member_id=?', [mid]);
    expect(orders.length, 1, reason: '双击只能产生一张充值单');
    final batches = db.select('SELECT * FROM times_batch WHERE member_id=?', [mid]);
    expect(batches.length, 1, reason: '双击只能产生一个次数批次');
    final card = db.select('SELECT times_balance FROM member_card WHERE member_id=?', [mid]).first;
    expect(card['times_balance'], 3, reason: '次数只加一次');
  });

  test('不同 requestId 是两笔正常充值', () async {
    await post('/api/v1/members', {'name': '测试会员2', 'phone': '13800000002'}, true);
    final mid = db.select('SELECT id FROM member WHERE phone=?', ['13800000002']).first['id'] as String;
    await post('/api/v1/members/$mid/recharge',
        {'pay': '100', 'times': '1', 'channel': 'wechat', 'requestId': 'a'}, true);
    await post('/api/v1/members/$mid/recharge',
        {'pay': '100', 'times': '1', 'channel': 'wechat', 'requestId': 'b'}, true);
    expect(db.select('SELECT COUNT(*) AS c FROM recharge_order WHERE member_id=?', [mid]).first['c'], 2);
  });

  test('场照下单的会员昵称 = CN，不是 QQ', () async {
    db.execute(
      "INSERT INTO show_event (id, store_id, name, event_date, open, price_per_shot_cents, created_at) "
      "VALUES ('ev','store-1','展','2027-03-01',1,2000,'2025-03-01 10:00:00')",
    );
    db.execute(
      'INSERT INTO show_slot (id, event_id, slot_date, time_range, total, left_count, sort_no) '
      "VALUES ('s1','ev','2027-03-01','9:30',2,2,1)",
    );
    final r = await post('/api/v1/track2/event-orders', {
      'customerName': '123456789',
      'phone': '13800000003',
      'cosName': '雷电将军',
      'items': jsonEncode([
        {'slotId': 's1', 'series': '雷电将军', 'shots': 2},
      ]),
    });
    expect(r.statusCode, 200, reason: await r.readAsString());
    final m = db.select('SELECT name FROM member WHERE phone=?', ['13800000003']).first;
    expect(m['name'], '雷电将军', reason: '会员昵称应取 CN');
  });
}
