import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 次数冻结：下单预占 → 取消释放 → 核销转消耗
void main() {
  late Database db;
  late Handler app;
  late String cookie;
  late String memberId;

  Future<Response> post(String path, Map<String, String> form, {bool auth = true}) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: form).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': cookie,
          })));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  int avail() => db
      .select("SELECT COALESCE(SUM(remaining_times - held_times),0) AS t FROM times_batch "
          "WHERE member_id=? AND status='active'", [memberId])
      .first['t'] as int;

  int held() => db
      .select("SELECT COALESCE(SUM(held_times),0) AS t FROM times_batch WHERE member_id=?",
          [memberId])
      .first['t'] as int;

  Future<String> bookRaw({
    String date = '2025-06-01', String start = '09:00',
    String payMethod = 'times_card', String phone = '13800001234',
  }) async {
    final r = await post('/api/v1/bookings', {
      'studioId': 'studio-a', 'date': date, 'start': start, 'hours': '2',
      'customerName': '林小满', 'phone': phone, 'mode': 'full', 'payMethod': payMethod,
    }, auth: false);
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    return body(raw)['data']['id'] as String;
  }

  Future<String> book({String start = '09:00', String payMethod = 'times_card', String phone = '13800001234'}) async {
    final r = await post('/api/v1/bookings', {
      'studioId': 'studio-a', 'date': '2025-06-01', 'start': start, 'hours': '2',
      'customerName': '林小满', 'phone': phone, 'mode': 'full', 'payMethod': payMethod,
    }, auth: false);
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    return body(raw)['data']['id'] as String;
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    // 测试库没有白名单账号，用老板密码建会话
    final html = await app(Request('POST', Uri.parse('http://x/login'),
        body: Uri(queryParameters: {'password': 'shop2025', 'password2': 'shop2025'}).query,
        headers: {'content-type': 'application/x-www-form-urlencoded'}));
    cookie = html.headers['set-cookie']!.split(';').first;

    final c = await post('/api/v1/members', {'name': '林小满', 'phone': '13800001234'});
    memberId = body(await c.readAsString())['data']['id'] as String;
    await post('/api/v1/members/$memberId/recharge', {'planId': 'plan-normal'}); // 10 次
  });

  tearDown(() => db.dispose());

  test('下单冻结：可用次数减少，未消耗总数不变', () async {
    expect(avail(), 10);
    await book();
    expect(avail(), 9, reason: '可用少 1');
    expect(held(), 1, reason: '冻结 1 次');
    final total = db.select(
      'SELECT SUM(remaining_times) AS t FROM times_batch WHERE member_id=?', [memberId],
    ).first['t'] as int;
    expect(total, 10, reason: '下单不消耗，只冻结');
  });

  test('取消预约：冻结还回去', () async {
    final id = await book();
    expect(avail(), 9);
    await post('/api/v1/bookings/$id/cancel', {});
    expect(avail(), 10, reason: '取消后可用恢复');
    expect(held(), 0);
    final holds = db.select("SELECT status FROM times_hold WHERE booking_id=?", [id]);
    expect(holds.every((h) => h['status'] == 'released'), true);
  });

  test('核销：冻结转消耗，余额才真减', () async {
    final id = await book();
    final r = await post('/api/v1/bookings/$id/settle', {'method': 'times', 'timesNeeded': '1'});
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect(avail(), 9);
    expect(held(), 0, reason: '冻结已转消耗');
    final total = db.select(
      'SELECT SUM(remaining_times) AS t FROM times_batch WHERE member_id=?', [memberId],
    ).first['t'] as int;
    expect(total, 9, reason: '核销后才真扣');
  });

  test('次数不够时下单直接被拒（不再等到店才发现）', () async {
    // 10 次余额，连续下 10 单应成功
    for (var i = 0; i < 10; i++) {
      final day = (i % 20) + 1;
      await bookRaw(
        date: '2025-06-${day.toString().padLeft(2, '0')}',
        start: '${(9 + (i ~/ 20) * 2).toString().padLeft(2, '0')}:00',
      );
    }
    expect(avail(), 0, reason: '10 单占满 10 次');
    // 第 11 单必须被拒
    final r = await post('/api/v1/bookings', {
      'studioId': 'studio-b', 'date': '2025-12-01', 'start': '09:00', 'hours': '2',
      'customerName': '林小满', 'phone': '13800001234', 'mode': 'full', 'payMethod': 'times_card',
    }, auth: false);
    expect(r.statusCode, 409);
    expect(body(await r.readAsString())['error']['code'], 'not_enough_times');
  });

  test('在线支付不冻结次数', () async {
    await book(payMethod: 'online');
    expect(avail(), 10);
    expect(held(), 0);
  });
}
