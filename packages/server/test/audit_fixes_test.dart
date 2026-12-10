import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 审计报告里每条修复的回归测试
void main() {
  late Database db;
  late Handler app;
  late String ck;

  Map<String, dynamic> B(String s) => jsonDecode(s) as Map<String, dynamic>;
  Future<Response> post(String p, [Map<String, String> f = const {}, bool auth = true]) =>
      Future.value(app(Request('POST', Uri.parse('http://x$p'),
          body: Uri(queryParameters: f).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': ck,
          })));
  Future<Response> get(String p) =>
      Future.value(app(Request('GET', Uri.parse('http://x$p'), headers: {'cookie': ck})));

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final l = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, false);
    ck = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  void seedMember(int times) {
    db.execute("INSERT INTO member (id, store_id, name, phone, note, status, created_at, updated_at) "
        "VALUES ('m1','store-1','甲','13800000001','','normal','2025-03-01 10:00:00','2025-03-01 10:00:00')");
    db.execute("INSERT INTO member_card (member_id, times_balance, lifetime_recharge_cents, updated_at) VALUES ('m1',?,0,'2025-03-01 10:00:00')", [times]);
    db.execute("INSERT INTO times_batch (id, member_id, total_times, remaining_times, held_times, "
        "unit_value_cents, expiry_date, status, created_at) "
        "VALUES ('b1','m1',? ,?,0,10000,'2026-03-01','active','2025-03-01 10:00:00')", [times, times]);
  }

  test('P0-1 核销默认扣「本单冻结的档数」，不是 1 次', () async {
    seedMember(5);
    final r = await post('/api/v1/bookings', {
      'studioId': 'studio-a', 'date': '2025-06-03', 'start': '10:00', 'hours': '4',
      'customerName': '甲', 'phone': '13800000001', 'mode': 'full',
      'deposit': '0', 'payMethod': 'times_card',
    });
    final id = B(await r.readAsString())['data']['id'];
    expect(db.select("SELECT times_held FROM booking WHERE id=?", [id]).first['times_held'], 2);

    // 不传 timesNeeded：应该扣 2 次
    final s = await post('/api/v1/bookings/$id/settle', {'method': 'times'});
    expect(s.statusCode, 200, reason: await s.readAsString());
    final batch = db.select("SELECT remaining_times, held_times FROM times_batch WHERE id='b1'").first;
    expect(batch['remaining_times'], 3, reason: '5 - 2 次');
    expect(batch['held_times'], 0);
  });

  test('P1-2 已关闭的展会不能下单', () async {
    db.execute("INSERT INTO show_event (id, store_id, name, event_date, open, price_per_shot_cents, created_at) "
        "VALUES ('ce','store-1','闭展','2026-01-01',0,2000,'2025-03-01 10:00:00')");
    db.execute("INSERT INTO show_slot (id, event_id, time_range, total, left_count, sort_no) VALUES ('cs','ce','10:00',5,5,1)");
    final r = await post('/api/v1/track2/event-orders', {
        'series': '角色',
      'slotId': 'cs', 'customerName': '甲', 'phone': '13800000001', 'cosName': 'C', 'expectedShots': '1',
    }, false);
    expect(r.statusCode, 409);
    expect(B(await r.readAsString())['error']['code'], 'event_closed');
  });

  test('P1-3 正片：过去日期被拒', () async {
    final r = await post('/api/v1/track2/photo-orders', {
      'customerName': '甲', 'phone': '13800000001', 'wechat': '1',
      'theme': '主题', 'date': '2020-01-01', 'period': 'afternoon',
    }, false);
    expect(r.statusCode, 400);
    expect(B(await r.readAsString())['error']['code'], 'bad_date');
  });

  test('P1-3 正片：空主题被拒', () async {
    final future = DateTime.now().add(const Duration(days: 10)).toIso8601String().substring(0, 10);
    final r = await post('/api/v1/track2/photo-orders', {
      'customerName': '甲', 'phone': '13800000001', 'wechat': '1',
      'theme': '', 'date': future, 'period': 'afternoon',
    }, false);
    expect(r.statusCode, 400);
    expect(B(await r.readAsString())['error']['code'], 'bad_theme');
  });

  test('P1-4 同号短时间大量下单会被限流', () async {
    var last = 200;
    for (var i = 0; i < 40; i++) {
      final r = await post('/api/v1/track2/photo-orders', {
        'customerName': '甲', 'phone': '13900000009', 'wechat': '1', 'theme': 't',
        'date': DateTime.now().add(const Duration(days: 10)).toIso8601String().substring(0, 10),
        'period': 'afternoon',
      }, false);
      last = r.statusCode;
      if (last == 429) break;
    }
    expect(last, 429, reason: '连开 40 单必须被限流拦住');
  });

  test('P1-5 已取消订单收到付款：不记收款，记为异常', () async {
    db.execute("INSERT INTO app_config (key, value, updated_at) VALUES ('pay_enabled','1','2025-03-01 10:00:00') "
        "ON CONFLICT(key) DO UPDATE SET value='1'");
    db.execute("INSERT INTO app_config (key, value, updated_at) VALUES ('pay_mock_enabled','1','2025-03-01 10:00:00') "
        "ON CONFLICT(key) DO UPDATE SET value='1'");
    db.execute("INSERT INTO show_event (id, store_id, name, event_date, open, price_per_shot_cents, created_at) "
        "VALUES ('ae','store-1','展','2026-01-01',1,2000,'2025-03-01 10:00:00')");
    db.execute("INSERT INTO show_slot (id, event_id, time_range, total, left_count, sort_no) VALUES ('as','ae','10:00',5,5,1)");
    final r = await post('/api/v1/track2/event-orders', {
        'series': '角色',
      'slotId': 'as', 'customerName': '甲', 'phone': '13800000002', 'cosName': 'C', 'expectedShots': '1',
    }, false);
    final id = B(await r.readAsString())['data']['id'];
    final intent = B(await (await post('/api/v1/pay/intent',
        {'orderKind': 'event', 'orderId': id, 'channel': 'mock'}, false)).readAsString())['data'];
    // 先把订单取消（未收款，可以取消）
    await post('/api/v1/track2/event-orders/$id/status', {'status': 'cancelled'});
    // 再付款
    await get('/api/v1/pay/mock/${intent['outTradeNo']}');
    expect(db.select('SELECT COUNT(*) AS c FROM track2_payment').first['c'], 0,
        reason: '取消的订单不能记收款');
    expect(db.select("SELECT anomaly FROM pay_intent WHERE out_trade_no=?",
        [intent['outTradeNo']]).first['anomaly'], 'paid_after_cancel');
  });

  test('P1-6 登录失败记审计，连续 5 次锁定', () async {
    // 生产环境是白名单模式：账号 + 密码
    db.execute("UPDATE staff SET login_name='1262617579' WHERE id='staff-owner'");
    // 先走一次首次登录把密码设好
    await post('/api/v1/login',
        {'loginName': '1262617579', 'password': 'goodpass1', 'password2': 'goodpass1'}, false);
    for (var i = 0; i < 5; i++) {
      await post('/api/v1/login', {'loginName': '1262617579', 'password': 'wrongpass$i'}, false);
    }
    final fails = db.select("SELECT COUNT(*) AS c FROM audit_log WHERE action='auth.login_failed'")
        .first['c'] as int;
    expect(fails, greaterThanOrEqualTo(5));

    final r = await post('/api/v1/login', {'loginName': '1262617579', 'password': '11111'}, false);
    expect(r.statusCode, 429, reason: '连续失败后应被锁定');
    expect(B(await r.readAsString())['error']['code'], 'locked');
  });

  test('P3-10 时长必须是 2 小时的整数倍', () async {
    final r = await post('/api/v1/bookings', {
      'studioId': 'studio-a', 'date': '2025-06-05', 'start': '10:00', 'hours': '3',
      'customerName': '甲', 'phone': '13800000003', 'mode': 'full', 'deposit': '0',
    }, false);
    expect(r.statusCode, 400);
    expect(B(await r.readAsString())['error']['code'], 'bad_hours');
  });

  test('P3-15 单据号带随机后缀，不再连续可枚举', () async {
    final r = await post('/api/v1/bookings', {
      'studioId': 'studio-a', 'date': '2025-06-06', 'start': '10:00', 'hours': '2',
      'customerName': '甲', 'phone': '13800000004', 'mode': 'full', 'deposit': '0',
    }, false);
    final no = B(await r.readAsString())['data']['orderNo'] as String;
    expect(no, matches(RegExp(r'^B\d{8}-\d{4}-[A-Z0-9]{4}$')));
  });

  test('P3-16 公开下单会记审计并带订单号', () async {
    await post('/api/v1/bookings', {
      'studioId': 'studio-a', 'date': '2025-06-07', 'start': '10:00', 'hours': '2',
      'customerName': '甲', 'phone': '13800000005', 'mode': 'full', 'deposit': '0',
    }, false);
    final row = db.select("SELECT * FROM audit_log WHERE action='booking.create'").first;
    expect(row['entity_id'], isNotEmpty);
  });
}
