import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 正片/场照：弹专用收款码 + 顾客声明已付款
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

  String seedPhotoOrder() {
    db.execute(
      "INSERT INTO photo_order (id, order_no, store_id, service_name, customer_name, phone, wechat, "
      "theme, scene, shoot_date, period, amount_cents, hours, status, created_at, updated_at) "
      "VALUES ('pp1','PH1','store-1','正片拍摄','张三','13800000001','qq1','秋日',"
      "'outdoor','2026-05-01','afternoon',16000,2,'pending','2025-03-01 10:00:00','2025-03-01 10:00:00')",
    );
    return 'pp1';
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final l = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, false);
    cookie = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  test('公开配置里有正片/场照专用收款码字段，且和会员充值分开', () async {
    cfg('pay_qr_wechat', 'pay/pay-wechat-1.png');
    cfg('pay_qr_photo_wechat', 'pay/pay-photo-wechat-2.png');
    final c = body(await (await get('/api/v1/public/config', auth: false)).readAsString())['data'];
    expect(c['payQrWechat'], '/uploads/pay/pay-wechat-1.png');
    expect(c['photoQrWechat'], '/uploads/pay/pay-photo-wechat-2.png');
    expect(c['payQrWechat'], isNot(c['photoQrWechat']), reason: '两张码必须是不同的');
  });

  test('顾客声明已付款：手机号对得上才接受', () async {
    final id = seedPhotoOrder();
    final bad = await post('/api/v1/track2/photo-orders/$id/notify-paid',
        {'phone': '13900000000'}, false);
    expect(bad.statusCode, 403);

    final ok = await post('/api/v1/track2/photo-orders/$id/notify-paid',
        {'phone': '13800000001'}, false);
    expect(ok.statusCode, 200, reason: await ok.readAsString());
    expect(db.select("SELECT paid_notified_at FROM photo_order WHERE id=?", [id]).first['paid_notified_at'],
        isNotNull);
    // 只是「声明」，钱还没确认
    expect(db.select("SELECT paid_at FROM photo_order WHERE id=?", [id]).first['paid_at'], isNull);
  });

  test('顾客声明后，后台列表能看到「顾客已付」但仍是未收款', () async {
    final id = seedPhotoOrder();
    await post('/api/v1/track2/photo-orders/$id/notify-paid', {'phone': '13800000001'}, false);
    final items = body(await (await get('/api/v1/track2/photo-orders')).readAsString())['data']['items'] as List;
    final row = items.firstWhere((x) => x['id'] == id);
    expect(row['paidNotifiedAt'], isNotEmpty);
    expect(row['paidAt'], isEmpty);
  });

  test('店家确认收款后，顾客再点声明会告诉他已确认', () async {
    final id = seedPhotoOrder();
    await post('/api/v1/track2/photo-orders/$id/collect', {'channel': 'wechat'});
    final r = await post('/api/v1/track2/photo-orders/$id/notify-paid',
        {'phone': '13800000001'}, false);
    final d = body(await r.readAsString())['data'];
    expect(d['alreadyConfirmed'], true);
  });

  test('已取消的订单不能声明付款', () async {
    final id = seedPhotoOrder();
    db.execute("UPDATE photo_order SET status='cancelled' WHERE id=?", [id]);
    final r = await post('/api/v1/track2/photo-orders/$id/notify-paid',
        {'phone': '13800000001'}, false);
    expect(r.statusCode, 409);
  });

  test('场照也能声明付款', () async {
    db.execute("DELETE FROM show_slot WHERE event_id='pp-ev'");
    db.execute("DELETE FROM show_event WHERE id='pp-ev'");
    db.execute(
      "INSERT INTO show_event (id, store_id, name, event_date, open, price_per_shot_cents, created_at) "
      "VALUES ('pp-ev','store-1','测试展','2026-06-01',1,5000,'2025-03-01 10:00:00')",
    );
    db.execute(
      "INSERT INTO show_slot (id, event_id, time_range, total, left_count, sort_no) "
      "VALUES ('pp-sl','pp-ev','10:00-11:00',5,5,1)",
    );
    db.execute(
      "INSERT INTO event_order (id, order_no, voucher_code, store_id, event_id, slot_id, customer_name, "
      "phone, expected_shots, amount_cents, status, created_at, updated_at) "
      "VALUES ('pp-eo','EV1','VC1','store-1','pp-ev','pp-sl','李四','13900000002',1,5000,'pending',"
      "'2025-03-01 10:00:00','2025-03-01 10:00:00')",
    );
    final r = await post('/api/v1/track2/event-orders/pp-eo/notify-paid',
        {'phone': '13900000002'}, false);
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect(db.select("SELECT paid_notified_at FROM event_order WHERE id='pp-eo'").first['paid_notified_at'],
        isNotNull);
  });
}
