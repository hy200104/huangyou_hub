import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 支付：下单出码 → 回调/轮询确认 → 自动入账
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
      'GET', Uri.parse('http://x$p'),
      headers: {if (auth) 'cookie': cookie})));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  void cfg(String k, String v) => db.execute(
        'INSERT INTO app_config (key, value, updated_at) VALUES (?,?,?) '
        'ON CONFLICT(key) DO UPDATE SET value=excluded.value',
        [k, v, '2025-01-01 00:00:00'],
      );

  String seedEventOrder() {
    db.execute("DELETE FROM show_slot WHERE event_id='pay-ev'");
    db.execute("DELETE FROM show_event WHERE id='pay-ev'");
    db.execute(
      "INSERT INTO show_event (id, store_id, name, event_date, open, price_per_shot_cents, created_at) "
      "VALUES ('pay-ev','store-1','支付测试展','2026-09-01',1,5000,'2025-01-01 00:00:00')",
    );
    db.execute(
      "INSERT INTO show_slot (id, event_id, time_range, total, left_count, sort_no) "
      "VALUES ('pay-sl','pay-ev','10:00-11:00',5,5,1)",
    );
    db.execute(
      "INSERT INTO event_order (id, order_no, voucher_code, store_id, event_id, slot_id, "
      "customer_name, phone, expected_shots, amount_cents, status, created_at, updated_at) "
      "VALUES ('pay-eo1','EV-PAY-1','VC1','store-1','pay-ev','pay-sl','张三','13800000001',2,10000,'pending',"
      "'2025-03-01 10:00:00','2025-03-01 10:00:00')",
    );
    return 'pay-eo1';
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    // 默认把总开关打开，测「关」的用例自己再关掉
    cfg('pay_enabled', '1');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final l = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, false);
    cookie = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  test('总开关关闭时，任何下单都被拒（默认状态）', () async {
    db.execute("UPDATE app_config SET value='0' WHERE key='pay_enabled'");
    final id = seedEventOrder();
    final r = await post('/api/v1/pay/intent',
        {'orderKind': 'event', 'orderId': id, 'channel': 'wechat'}, false);
    expect(r.statusCode, 409);
    expect(body(await r.readAsString())['error']['code'], 'pay_disabled');
  });

  test('总开关打开、但渠道没配置 → 拒绝而不是给空二维码', () async {
    final id = seedEventOrder();
    final r = await post('/api/v1/pay/intent',
        {'orderKind': 'event', 'orderId': id, 'channel': 'wechat'}, false);
    expect(r.statusCode, 409);
    expect(body(await r.readAsString())['error']['code'], 'channel_not_ready');
  });

  test('模拟通道：下单出码 → 扫码即入账', () async {
    cfg('pay_enabled', '1');
    cfg('pay_mock_enabled', '1');
    cfg('public_base_url', 'https://huangyou.win');
    final id = seedEventOrder();

    final r = await post('/api/v1/pay/intent',
        {'orderKind': 'event', 'orderId': id, 'channel': 'mock'}, false);
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    final d = body(raw)['data'];
    expect(d['amountCents'], 10000);
    expect(d['qrContent'], contains('/pay/mock/'));

    // 扫码（模拟用户付款）
    final outTradeNo = d['outTradeNo'] as String;
    final pay = await get('/api/v1/pay/mock/$outTradeNo', auth: false);
    expect(pay.statusCode, 200);

    // 入账：收款流水 + 订单 paid_at
    expect(db.select("SELECT COUNT(*) AS c FROM track2_payment").first['c'], 1);
    final order = db.select("SELECT paid_at, status FROM event_order WHERE id=?", [id]).first;
    expect(order['paid_at'], isNotNull);
    expect(order['status'], 'confirmed');

    // 轮询接口能看到 paid
    final q = body(await (await get('/api/v1/pay/intent/$outTradeNo', auth: false)).readAsString())['data'];
    expect(q['status'], 'paid');
  });

  test('重复回调不会重复入账（幂等）', () async {
    cfg('pay_enabled', '1');
    cfg('pay_mock_enabled', '1');
    final id = seedEventOrder();
    final r = await post('/api/v1/pay/intent',
        {'orderKind': 'event', 'orderId': id, 'channel': 'mock'}, false);
    final outTradeNo = body(await r.readAsString())['data']['outTradeNo'] as String;

    await get('/api/v1/pay/mock/$outTradeNo', auth: false);
    await get('/api/v1/pay/mock/$outTradeNo', auth: false);
    await get('/api/v1/pay/mock/$outTradeNo', auth: false);

    expect(db.select("SELECT COUNT(*) AS c FROM track2_payment").first['c'], 1,
        reason: '同一单只能入账一次');
  });

  test('互勉 0 元订单不需要付款', () async {
    cfg('pay_enabled', '1');
    cfg('pay_mock_enabled', '1');
    final id = seedEventOrder();
    db.execute("UPDATE event_order SET amount_cents=0, is_mutual=1 WHERE id=?", [id]);
    final r = await post('/api/v1/pay/intent',
        {'orderKind': 'event', 'orderId': id, 'channel': 'mock'}, false);
    expect(r.statusCode, 404);
  });

  test('后台能看到通道配置状态', () async {
    cfg('pay_enabled', '1');
    cfg('pay_mock_enabled', '1');
    final d = body(await (await get('/api/v1/admin/pay-config')).readAsString())['data'];
    expect(d['mockEnabled'], true);
    expect(d['wechat']['ready'], false);
    expect(d['alipay']['ready'], false);
    final chs = body(await (await get('/api/v1/pay/channels', auth: false)).readAsString())['data'];
    expect(chs['enabled'], true);
    final list = chs['channels'] as List;
    expect(list.firstWhere((x) => x['code'] == 'mock')['ready'], true);
  });

  test('支付配置写密钥后通道就绪', () async {
    await post('/api/v1/admin/pay-config', {
      'wechatMchId': '1900000001',
      'wechatAppId': 'wx1234567890abcdef',
      'wechatSerialNo': 'ABC123',
      'wechatApiV3Key': 'a' * 32,
      'wechatPrivateKey': '-----BEGIN PRIVATE KEY-----\nxx\n-----END PRIVATE KEY-----',
    });
    final d = body(await (await get('/api/v1/admin/pay-config')).readAsString())['data'];
    expect(d['wechat']['ready'], true, reason: '五个字段齐了就算就绪');
    expect(d['wechat']['apiV3KeySet'], true);
  });
}
