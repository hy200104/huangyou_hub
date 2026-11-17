import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 记账口径：取消的订单不能算收入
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

  String seedSlotAndOrder() {
    db.execute(
      "INSERT INTO show_event (id, store_id, name, event_date, open, price_per_shot_cents, created_at) "
      "VALUES ('ac-ev','store-1','记账测试展','2026-01-01',1,2000,'2025-03-01 10:00:00')",
    );
    db.execute(
      "INSERT INTO show_slot (id, event_id, time_range, total, left_count, sort_no) "
      "VALUES ('ac-sl','ac-ev','10:00',5,5,1)",
    );
    db.execute(
      "INSERT INTO event_order (id, order_no, voucher_code, store_id, event_id, slot_id, "
      "customer_name, phone, expected_shots, amount_cents, status, created_at, updated_at) "
      "VALUES ('ac-eo','EV-AC','VC','store-1','ac-ev','ac-sl','甲','13800000001',2,4000,'pending',"
      "'2025-03-01 10:00:00','2025-03-01 10:00:00')",
    );
    return 'ac-eo';
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final l = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, false);
    cookie = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  test('已收款的订单不能直接取消（必须先退款）', () async {
    final id = seedSlotAndOrder();
    await post('/api/v1/track2/event-orders/$id/collect', {'channel': 'wechat'});
    final r = await post('/api/v1/track2/event-orders/$id/status', {'status': 'cancelled'});
    expect(r.statusCode, 409);
    expect(body(await r.readAsString())['error']['code'], 'has_payment');
    expect(db.select("SELECT status FROM event_order WHERE id=?", [id]).first['status'],
        isNot('cancelled'));
  });

  test('未收款的订单可以正常取消', () async {
    final id = seedSlotAndOrder();
    final r = await post('/api/v1/track2/event-orders/$id/status', {'status': 'cancelled'});
    expect(r.statusCode, 200);
    expect(db.select("SELECT status FROM event_order WHERE id=?", [id]).first['status'], 'cancelled');
  });

  test('收入统计排除已取消订单（历史脏数据也不会虚高）', () async {
    final id = seedSlotAndOrder();
    await post('/api/v1/track2/event-orders/$id/collect', {'channel': 'wechat'});
    var d = body(await (await get('/api/v1/track2/overview')).readAsString())['data'];
    expect(d['todayIncomeCents'], 4000, reason: '收款后应计入');

    // 绕过接口直接把订单改成取消，模拟历史脏数据
    db.execute("UPDATE event_order SET status='cancelled' WHERE id=?", [id]);
    d = body(await (await get('/api/v1/track2/overview')).readAsString())['data'];
    expect(d['todayIncomeCents'], 0, reason: '取消的订单不能算收入');
  });

  test('退款后收入也归零', () async {
    final id = seedSlotAndOrder();
    await post('/api/v1/track2/event-orders/$id/collect', {'channel': 'wechat'});
    final intents = db.select('SELECT out_trade_no FROM pay_intent').isEmpty
        ? 'EV-FAKE'
        : db.select('SELECT out_trade_no FROM pay_intent').first['out_trade_no'] as String;
    // 手工造一张支付单 + 让 mock 通道可退
    db.execute(
      'INSERT INTO app_config (key, value, updated_at) VALUES (?,?,?) '
      'ON CONFLICT(key) DO UPDATE SET value=excluded.value',
      ['pay_mock_enabled', '1', '2025-03-01 10:00:00'],
    );
    db.execute(
      "INSERT INTO pay_intent (id, store_id, order_kind, order_id, out_trade_no, channel, "
      "amount_cents, qr_content, status, paid_at, created_at) "
      "VALUES ('pi-ac','store-1','event',?,'$intents','mock',4000,'x','paid','2025-03-01 10:00:00',"
      "'2025-03-01 10:00:00')",
      [id],
    );
    final r = await post('/api/v1/admin/pay/refund', {'outTradeNo': intents});
    expect(r.statusCode, 200, reason: await r.readAsString());
    final d = body(await (await get('/api/v1/track2/overview')).readAsString())['data'];
    expect(d['todayIncomeCents'], 0);
  });

  test('今日单数不含已取消', () async {
    final id = seedSlotAndOrder();
    final today = DateTime.now().toIso8601String().substring(0, 10);
    db.execute("UPDATE event_order SET created_at=? WHERE id=?", ['$today 10:00:00', id]);
    var d = body(await (await get('/api/v1/track2/overview')).readAsString())['data'];
    expect(d['todayOrders'], 1);
    db.execute("UPDATE event_order SET status='cancelled' WHERE id=?", [id]);
    d = body(await (await get('/api/v1/track2/overview')).readAsString())['data'];
    expect(d['todayOrders'], 0);
  });

  test('已核销的影棚预约不能取消', () async {
    // 造一个已核销的单
    db.execute(
      "INSERT INTO booking (id, order_no, store_id, studio_id, customer_name, customer_phone, "
      "start_at, end_at, settle_mode, list_amount_cents, total_amount_cents, deposit_required_cents, "
      "status, created_at, updated_at) VALUES ('bk2','BK2','store-1','studio-a','乙','13800000002',"
      "'2025-03-01 14:00:00','2025-03-01 16:00:00','full',15000,15000,0,'served',"
      "'2025-03-01 10:00:00','2025-03-01 10:00:00')",
    );
    db.execute(
      "INSERT INTO settlement (id, order_no, store_id, booking_id, customer_name, customer_phone, "
      "settle_mode, list_amount_cents, discount_cents, total_amount_cents, deposit_applied_cents, "
      "cash_amount_cents, times_used, times_value_cents, paid_amount_cents, settled_at, status, created_at) "
      "VALUES ('st1','ST1','store-1','bk2','乙','13800000002','full',15000,0,15000,0,15000,0,0,15000,"
      "'2025-03-01 11:00:00','settled','2025-03-01 11:00:00')",
    );
    final r = await post('/api/v1/bookings/bk2/cancel');
    expect(r.statusCode, 409);
    expect(body(await r.readAsString())['error']['code'], 'already_settled');
    expect(db.select("SELECT status FROM booking WHERE id='bk2'").first['status'], 'served');
  });

  test('营业额只算没取消的预约（历史脏数据防护）', () async {
    db.execute(
      "INSERT INTO booking (id, order_no, store_id, studio_id, customer_name, customer_phone, "
      "start_at, end_at, settle_mode, list_amount_cents, total_amount_cents, deposit_required_cents, "
      "status, created_at, updated_at) VALUES ('bk3','BK3','store-1','studio-a','丙','13800000003',"
      "'2025-03-01 14:00:00','2025-03-01 16:00:00','full',15000,15000,0,'cancelled',"
      "'2025-03-01 10:00:00','2025-03-01 10:00:00')",
    );
    db.execute(
      "INSERT INTO settlement (id, order_no, store_id, booking_id, customer_name, customer_phone, "
      "settle_mode, list_amount_cents, discount_cents, total_amount_cents, deposit_applied_cents, "
      "cash_amount_cents, times_used, times_value_cents, paid_amount_cents, settled_at, status, created_at) "
      "VALUES ('st2','ST2','store-1','bk3','丙','13800000003','full',15000,0,15000,0,15000,0,0,15000,"
      "'2025-03-01 11:00:00','settled','2025-03-01 11:00:00')",
    );
    final d = body(await (await get('/api/v1/overview')).readAsString())['data'];
    expect(d['monthRevenueCents'], 0, reason: '预约已取消，核销金额不能算营业额');
  });

  test('看板今日预约数不含已取消的影棚预约', () async {
    db.execute(
      "INSERT INTO booking (id, order_no, store_id, studio_id, customer_name, customer_phone, "
      "start_at, end_at, settle_mode, list_amount_cents, total_amount_cents, deposit_required_cents, "
      "status, created_at, updated_at) VALUES ('bk1','BK1','store-1','studio-a','甲','13800000001',"
      "'2025-03-01 14:00:00','2025-03-01 16:00:00','full',15000,15000,0,'cancelled',"
      "'2025-03-01 10:00:00','2025-03-01 10:00:00')",
    );
    final d = body(await (await get('/api/v1/overview')).readAsString())['data'];
    expect(d['todayBookings'], 0, reason: '已取消的预约不算今日预约数');
  });
}
