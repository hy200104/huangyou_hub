import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 后台待办事项：三条业务线分开汇总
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
  Future<Response> get(String p, {bool auth = true}) => Future.value(app(Request(
      'GET', Uri.parse('http://x$p'), headers: {if (auth) 'cookie': ck})));

  Future<Map<String, dynamic>> board() async =>
      B(await (await get('/api/v1/admin/todos')).readAsString())['data'] as Map<String, dynamic>;

  Map<String, dynamic> group(Map<String, dynamic> d, String kind) =>
      (d['groups'] as List).firstWhere((g) => g['kind'] == kind) as Map<String, dynamic>;

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final l = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, false);
    ck = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  test('未登录看不到待办', () async {
    final r = await get('/api/v1/admin/todos', auth: false);
    expect(r.statusCode, 401);
  });

  test('空库：五组都在，数量都是 0', () async {
    final d = await board();
    expect(d['total'], 0);
    expect((d['groups'] as List).length, 5);
    for (final k in ['studio', 'photo', 'event', 'recharge', 'anomaly']) {
      expect(d['counts'][k], 0, reason: k);
    }
  });

  test('棚子预约：还没核销的进待办，核销后消失', () async {
    final r = await post('/api/v1/bookings', {
      'studioId': 'studio-a', 'date': '2025-06-10', 'start': '14:00', 'hours': '2',
      'customerName': '张三', 'phone': '13800000001', 'mode': 'full', 'deposit': '0',
    }, false);
    final id = B(await r.readAsString())['data']['id'];

    var d = await board();
    expect(d['counts']['studio'], 1);
    final items = group(d, 'studio')['items'] as List;
    expect(items.first['customerName'], '张三');
    expect(items.first['unpaidCents'], 15000);

    await post('/api/v1/bookings/$id/settle', {'method': 'cash', 'channel': 'cash'});
    d = await board();
    expect(d['counts']['studio'], 0, reason: '核销后不再是待办');
  });

  test('正片与场照分开两组，互不合并', () async {
    final future = DateTime.now().add(const Duration(days: 10)).toIso8601String().substring(0, 10);
    await post('/api/v1/track2/photo-orders', {
      'customerName': '李四', 'phone': '13800000002', 'wechat': '1',
      'theme': '秋日', 'date': future, 'period': 'afternoon',
    }, false);

    db.execute("INSERT INTO show_event (id, store_id, name, event_date, open, price_per_shot_cents, created_at) "
        "VALUES ('te','store-1','测试展','2026-08-01',1,2000,'2025-03-01 10:00:00')");
    db.execute("INSERT INTO show_slot (id, event_id, time_range, total, left_count, sort_no) VALUES ('ts','te','10:00-11:00',5,5,1)");
    await post('/api/v1/track2/event-orders', {
        'series': '角色',
      'slotId': 'ts', 'customerName': '王五', 'phone': '13800000003',
      'cosName': 'C', 'expectedShots': '2',
    }, false);

    final d = await board();
    expect(d['counts']['photo'], 1);
    expect(d['counts']['event'], 1);
    expect((group(d, 'photo')['items'] as List).first['customerName'], '李四');
    expect((group(d, 'event')['items'] as List).first['customerName'], '王五');
  });

  test('会员充值待确认进待办，确认后消失', () async {
    db.execute("INSERT INTO recharge_plan (id, store_id, name, pay_cents, total_times, "
        "expiry_months, active, sort_no, created_at) VALUES ('tp','store-1','体验',30000,3,12,1,1,"
        "'2025-03-01 10:00:00')");
    final r = await post('/api/v1/public/recharge-order', {
      'planId': 'tp', 'phone': '13800000004', 'contactName': '赵六',
    }, false);
    expect(r.statusCode, 200, reason: await r.readAsString());

    var d = await board();
    expect(d['counts']['recharge'], 1);

    final rid = db.select("SELECT id FROM recharge_order WHERE status='pending'").first['id'];
    await post('/api/v1/admin/recharge-orders/$rid/confirm', {'channel': 'wechat'});
    d = await board();
    expect(d['counts']['recharge'], 0, reason: '确认到账后不再是待办');
  });

  test('互勉场照单也进待办，且标记不收费', () async {
    db.execute("INSERT INTO show_event (id, store_id, name, event_date, open, price_per_shot_cents, created_at) "
        "VALUES ('me','store-1','互勉展','2026-09-01',1,0,'2025-03-01 10:00:00')");
    db.execute("INSERT INTO show_slot (id, event_id, time_range, total, left_count, sort_no) VALUES ('ms','me','10:00',5,5,1)");
    final r = await post('/api/v1/track2/event-orders', {
        'series': '角色',
      'slotId': 'ms', 'customerName': '孙七', 'phone': '13800000005',
      'cosName': 'C', 'expectedShots': '3', 'mutual': '1',
    }, false);
    expect(r.statusCode, 200, reason: await r.readAsString());

    final d = await board();
    final it = (group(d, 'event')['items'] as List).first;
    expect(it['isMutual'], true);
    expect(it['amountCents'], 0);
    expect(it['note'], contains('互勉'));
  });

  test('顾客声明已付款的订单会被标出来', () async {
    final future = DateTime.now().add(const Duration(days: 10)).toIso8601String().substring(0, 10);
    final r = await post('/api/v1/track2/photo-orders', {
      'customerName': '周八', 'phone': '13800000006', 'wechat': '1',
      'theme': '夜景', 'date': future, 'period': 'evening',
    }, false);
    final id = B(await r.readAsString())['data']['id'];
    await post('/api/v1/track2/photo-orders/$id/notify-paid', {'phone': '13800000006'}, false);

    final d = await board();
    final it = (group(d, 'photo')['items'] as List).first;
    expect(it['paidNotifiedAt'], isNotEmpty);
    expect(it['note'], contains('核对'));
  });

  test('待退款：付款成功但订单已取消的会进第五组', () async {
    db.execute("INSERT INTO app_config (key, value, updated_at) VALUES ('pay_enabled','1','2025-03-01 10:00:00') "
        "ON CONFLICT(key) DO UPDATE SET value='1'");
    db.execute("INSERT INTO app_config (key, value, updated_at) VALUES ('pay_mock_enabled','1','2025-03-01 10:00:00') "
        "ON CONFLICT(key) DO UPDATE SET value='1'");
    db.execute("INSERT INTO show_event (id, store_id, name, event_date, open, price_per_shot_cents, created_at) "
        "VALUES ('ae2','store-1','展2','2026-10-01',1,2000,'2025-03-01 10:00:00')");
    db.execute("INSERT INTO show_slot (id, event_id, time_range, total, left_count, sort_no) VALUES ('as2','ae2','10:00',5,5,1)");
    final r = await post('/api/v1/track2/event-orders', {
        'series': '角色',
      'slotId': 'as2', 'customerName': '钱九', 'phone': '13800000007', 'cosName': 'C', 'expectedShots': '1',
    }, false);
    final id = B(await r.readAsString())['data']['id'];
    final intent = B(await (await post('/api/v1/pay/intent',
        {'orderKind': 'event', 'orderId': id, 'channel': 'mock'}, false)).readAsString())['data'];

    await post('/api/v1/track2/event-orders/$id/status', {'status': 'cancelled'});
    await get('/api/v1/pay/mock/${intent['outTradeNo']}', auth: false);

    final d = await board();
    expect(d['counts']['anomaly'], 1);
    expect((group(d, 'anomaly')['items'] as List).first['note'], contains('退款'));
  });

  test('待办总数等于各组之和', () async {
    await post('/api/v1/bookings', {
      'studioId': 'studio-a', 'date': '2025-06-11', 'start': '10:00', 'hours': '2',
      'customerName': '甲', 'phone': '13800000008', 'mode': 'full', 'deposit': '0',
    }, false);
    final d = await board();
    final sum = (d['counts'] as Map).values.fold<int>(0, (a, b) => a + (b as int));
    expect(d['total'], sum);
  });
}
