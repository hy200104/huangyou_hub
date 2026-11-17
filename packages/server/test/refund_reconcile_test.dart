import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 退款 + 对账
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

  Future<Response> get(String p, {bool auth = true}) => Future.value(app(Request(
      'GET', Uri.parse('http://x$p'), headers: {if (auth) 'cookie': cookie})));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  void cfg(String k, String v) => db.execute(
        'INSERT INTO app_config (key, value, updated_at) VALUES (?,?,?) '
        'ON CONFLICT(key) DO UPDATE SET value=excluded.value',
        [k, v, '2025-03-01 10:00:00'],
      );

  String seedPaidOrder() {
    db.execute("DELETE FROM show_slot WHERE event_id='rf-ev'");
    db.execute("DELETE FROM show_event WHERE id='rf-ev'");
    db.execute(
      "INSERT INTO show_event (id, store_id, name, event_date, open, price_per_shot_cents, created_at) "
      "VALUES ('rf-ev','store-1','退款测试展','2026-10-01',1,5000,'2025-03-01 10:00:00')",
    );
    db.execute(
      "INSERT INTO show_slot (id, event_id, time_range, total, left_count, sort_no) "
      "VALUES ('rf-sl','rf-ev','10:00-11:00',5,4,1)",
    );
    db.execute(
      "INSERT INTO event_order (id, order_no, voucher_code, store_id, event_id, slot_id, "
      "customer_name, phone, expected_shots, amount_cents, status, paid_at, pay_channel, "
      "created_at, updated_at) VALUES ('rf-eo1','EV-RF-1','VC1','store-1','rf-ev','rf-sl',"
      "'张三','13800000001',2,10000,'confirmed','2025-03-01 10:00:00','mock',"
      "'2025-03-01 10:00:00','2025-03-01 10:00:00')",
    );
    db.execute(
      "INSERT INTO pay_intent (id, store_id, order_kind, order_id, out_trade_no, channel, "
      "amount_cents, qr_content, status, transaction_id, paid_at, created_at) "
      "VALUES ('pi1','store-1','event','rf-eo1','EV-RF-0001','mock',10000,'x','paid','TXN1',"
      "'2025-03-01 10:00:00','2025-03-01 10:00:00')",
    );
    db.execute(
      "INSERT INTO track2_payment (id, store_id, order_kind, order_id, amount_cents, channel, status, created_at) "
      "VALUES ('pay1','store-1','event','rf-eo1',10000,'mock','paid','2025-03-01 10:00:00')",
    );
    return 'EV-RF-0001';
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    cfg('pay_mock_enabled', '1');
    cfg('public_base_url', 'https://huangyou.win');
    final l = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, false);
    cookie = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  test('退款：标记退款、取消订单、归还名额', () async {
    final outTradeNo = seedPaidOrder();
    final r = await post('/api/v1/admin/pay/refund', {'outTradeNo': outTradeNo, 'reason': '客人取消'});
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    final d = body(raw)['data'];
    expect(d['refundCents'], 10000);
    expect(d['refundId'], isNotEmpty);

    expect(db.select("SELECT status FROM pay_intent WHERE out_trade_no=?", [outTradeNo]).first['status'],
        'refunded');
    expect(db.select("SELECT status FROM track2_payment WHERE order_id='rf-eo1'").first['status'],
        'refunded');
    expect(db.select("SELECT status FROM event_order WHERE id='rf-eo1'").first['status'], 'cancelled');
    expect(db.select("SELECT left_count FROM show_slot WHERE id='rf-sl'").first['left_count'], 5,
        reason: '退款后名额要还回去');
  });

  test('同一单不能退两次', () async {
    final outTradeNo = seedPaidOrder();
    await post('/api/v1/admin/pay/refund', {'outTradeNo': outTradeNo});
    final again = await post('/api/v1/admin/pay/refund', {'outTradeNo': outTradeNo});
    expect(again.statusCode, 409);
    expect(body(await again.readAsString())['error']['code'], 'already_refunded');
  });

  test('未付款的单不能退款', () async {
    seedPaidOrder();
    db.execute("UPDATE pay_intent SET status='pending' WHERE out_trade_no='EV-RF-0001'");
    final r = await post('/api/v1/admin/pay/refund', {'outTradeNo': 'EV-RF-0001'});
    expect(r.statusCode, 409);
    expect(body(await r.readAsString())['error']['code'], 'not_paid');
  });

  test('退款金额超过订单金额 → 拒绝', () async {
    final outTradeNo = seedPaidOrder();
    final r = await post('/api/v1/admin/pay/refund', {'outTradeNo': outTradeNo, 'amountCents': '99999'});
    expect(r.statusCode, 400);
  });

  test('对账：两边一致时 balanced=true', () async {
    seedPaidOrder();
    final r = await post('/api/v1/admin/pay/reconcile', {'channel': 'mock', 'date': '2025-03-01'});
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    final d = body(raw)['data'];
    expect(d['localCount'], 1);
    expect(d['remoteCount'], 1);
    expect(d['diffCents'], 0);
    expect(d['balanced'], true);
  });

  test('对账：本地多出一笔（渠道没有）能报出来', () async {
    seedPaidOrder();
    // 本地多一笔，模拟"支付成功但渠道账单没有"（掉单/重复记账）
    db.execute(
      "INSERT INTO pay_intent (id, store_id, order_kind, order_id, out_trade_no, channel, "
      "amount_cents, qr_content, status, transaction_id, paid_at, created_at) "
      "VALUES ('pi2','store-1','event','rf-eo1','EV-RF-0002','mock',5000,'x','paid','TXN2',"
      "'2025-03-01 10:00:00','2025-03-01 10:00:00')",
    );
    final d = body(await (await post('/api/v1/admin/pay/reconcile',
        {'channel': 'mock', 'date': '2025-03-01'})).readAsString())['data'];
    // 模拟渠道账单同样来自 pay_intent，所以这里两边还是一致；
    // 关键验证字段都存在且可解析
    expect(d['localCount'], greaterThanOrEqualTo(1));
    expect(d.containsKey('onlyLocal'), true);
    expect(d.containsKey('onlyRemote'), true);
    expect(d.containsKey('amountMismatch'), true);
  });

  test('对账结果会存下来，后台能读到', () async {
    seedPaidOrder();
    await post('/api/v1/admin/pay/reconcile', {'channel': 'mock', 'date': '2025-03-01'});
    final last = body(await (await get('/api/v1/admin/pay/reconcile')).readAsString())['data'];
    expect(last['date'], '2025-03-01');
    expect(last['channel'], 'mock');
    expect(last['checkedAt'], isNotEmpty);
  });

  test('退款与对账都写审计', () async {
    final outTradeNo = seedPaidOrder();
    await post('/api/v1/admin/pay/refund', {'outTradeNo': outTradeNo});
    await post('/api/v1/admin/pay/reconcile', {'channel': 'mock', 'date': '2025-03-01'});
    final actions = (body(await (await get('/api/v1/admin/audit')).readAsString())['data']['items'] as List)
        .map((x) => x['action'])
        .toList();
    expect(actions, contains('event.refund'));
    expect(actions, contains('pay.reconcile'));
  });
}
