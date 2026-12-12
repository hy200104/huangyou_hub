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

  test('确认到账复用原单：只留一条记录，次数只发一次', () async {
    db.execute(
      "INSERT INTO recharge_plan (id, store_id, name, pay_cents, total_times, expiry_months, "
      "active, sort_no, created_at) VALUES ('pl1','store-1','大杯',30000,3,12,1,1,'2025-03-01 10:00:00')",
    );
    // 顾客自助下单（pending）
    final create = await post('/api/v1/public/recharge-order',
        {'planId': 'pl1', 'phone': '13800000009', 'name': '朝阳'});
    expect(create.statusCode, 200, reason: await create.readAsString());
    final orderId = db.select("SELECT id FROM recharge_order WHERE phone='13800000009'").first['id'] as String;
    expect(db.select('SELECT COUNT(*) AS c FROM recharge_order').first['c'], 1);

    // 后台确认到账
    final r = await post('/api/v1/admin/recharge-orders/$orderId/confirm', {'channel': 'wechat'}, true);
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);

    expect(db.select('SELECT COUNT(*) AS c FROM recharge_order').first['c'], 1,
        reason: '确认后仍应只有顾客那一单');
    expect(db.select("SELECT status FROM recharge_order WHERE id='$orderId'").first['status'], 'paid');
    expect(db.select('SELECT COUNT(*) AS c FROM times_batch').first['c'], 1);
    expect(db.select('SELECT COUNT(*) AS c FROM payment_record').first['c'], 1);
    final mid = db.select("SELECT id FROM member WHERE phone='13800000009'").first['id'] as String;
    expect(db.select('SELECT times_balance FROM member_card WHERE member_id=?', [mid]).first['times_balance'], 3);
  });

  test('重复确认到账被拒，且不重复发次数', () async {
    db.execute(
      "INSERT INTO recharge_plan (id, store_id, name, pay_cents, total_times, expiry_months, "
      "active, sort_no, created_at) VALUES ('pl2','store-1','大杯',30000,3,12,1,1,'2025-03-01 10:00:00')",
    );
    await post('/api/v1/public/recharge-order', {'planId': 'pl2', 'phone': '13800000010'});
    final oid = db.select("SELECT id FROM recharge_order WHERE phone='13800000010'").first['id'] as String;
    final r1 = await post('/api/v1/admin/recharge-orders/$oid/confirm', {'channel': 'wechat'}, true);
    expect(r1.statusCode, 200, reason: await r1.readAsString());
    final r2 = await post('/api/v1/admin/recharge-orders/$oid/confirm', {'channel': 'wechat'}, true);
    expect(r2.statusCode, 409, reason: '第二次应被拒');
    expect(db.select('SELECT COUNT(*) AS c FROM times_batch').first['c'], 1);
    expect(db.select('SELECT COUNT(*) AS c FROM payment_record').first['c'], 1);
    final mid = db.select("SELECT id FROM member WHERE phone='13800000010'").first['id'] as String;
    expect(db.select('SELECT times_balance FROM member_card WHERE member_id=?', [mid]).first['times_balance'], 3);
  });

  test('并发双击确认到账：只发一次次数', () async {
    db.execute(
      "INSERT INTO recharge_plan (id, store_id, name, pay_cents, total_times, expiry_months, "
      "active, sort_no, created_at) VALUES ('pl3','store-1','大杯',30000,3,12,1,1,'2025-03-01 10:00:00')",
    );
    await post('/api/v1/public/recharge-order', {'planId': 'pl3', 'phone': '13800000011'});
    final oid = db.select("SELECT id FROM recharge_order WHERE phone='13800000011'").first['id'] as String;
    final rs = await Future.wait([
      post('/api/v1/admin/recharge-orders/$oid/confirm', {'channel': 'wechat'}, true),
      post('/api/v1/admin/recharge-orders/$oid/confirm', {'channel': 'wechat'}, true),
    ]);
    final codes = rs.map((r) => r.statusCode).toList()..sort();
    expect(codes, [200, 409], reason: '必须一成一败，不能都成功');
    expect(db.select('SELECT COUNT(*) AS c FROM times_batch').first['c'], 1);
    final mid = db.select("SELECT id FROM member WHERE phone='13800000011'").first['id'] as String;
    expect(db.select('SELECT times_balance FROM member_card WHERE member_id=?', [mid]).first['times_balance'], 3);
  });

  test('停用会员不能确认到账', () async {
    db.execute(
      "INSERT INTO recharge_plan (id, store_id, name, pay_cents, total_times, expiry_months, "
      "active, sort_no, created_at) VALUES ('pl4','store-1','大杯',30000,3,12,1,1,'2025-03-01 10:00:00')",
    );
    await post('/api/v1/members', {'name': '停用会员', 'phone': '13800000012'}, true);
    final mid = db.select("SELECT id FROM member WHERE phone='13800000012'").first['id'] as String;
    // 先下单（此时会员正常），再停用，验证确认环节拦住
    await post('/api/v1/public/recharge-order', {'planId': 'pl4', 'phone': '13800000012'});
    db.execute("UPDATE member SET status='frozen' WHERE id='$mid'");
    final oid = db.select("SELECT id FROM recharge_order WHERE phone='13800000012'").first['id'] as String;
    final r = await post('/api/v1/admin/recharge-orders/$oid/confirm', {'channel': 'wechat'}, true);
    expect(r.statusCode, 409);
    expect(db.select('SELECT COUNT(*) AS c FROM times_batch').first['c'], 0);
  });

  test('作废的单不能再确认', () async {
    db.execute(
      "INSERT INTO recharge_plan (id, store_id, name, pay_cents, total_times, expiry_months, "
      "active, sort_no, created_at) VALUES ('pl5','store-1','大杯',30000,3,12,1,1,'2025-03-01 10:00:00')",
    );
    await post('/api/v1/public/recharge-order', {'planId': 'pl5', 'phone': '13800000013'});
    final oid = db.select("SELECT id FROM recharge_order WHERE phone='13800000013'").first['id'] as String;
    await post('/api/v1/admin/recharge-orders/$oid/cancel', {'reason': '顾客没付'}, true);
    final r = await post('/api/v1/admin/recharge-orders/$oid/confirm', {'channel': 'wechat'}, true);
    expect(r.statusCode, 409);
    expect(db.select('SELECT COUNT(*) AS c FROM times_batch').first['c'], 0);
  });
}
