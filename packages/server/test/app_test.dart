import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 端到端：建档 → 充值 → 下单 → 收定金 → 核销 → 日结核对
void main() {
  late Database db;
  late Handler app;
  late String cookie;

  Future<Response> post(String path, Map<String, String> form, {bool auth = true}) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: form).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': cookie,
          })));

  Future<Response> postRaw(String path, String body) => Future.value(app(
      Request('POST', Uri.parse('http://x$path'),
          body: body,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            'cookie': cookie,
          })));

  Future<Response> get(String path) => Future.value(
      app(Request('GET', Uri.parse('http://x$path'), headers: {'cookie': cookie})));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await Future.value(app(Request('POST', Uri.parse('http://x/login'),
        body: Uri(queryParameters: {'password': 'shop2025', 'password2': 'shop2025'}).query,
        headers: {'content-type': 'application/x-www-form-urlencoded'})));
    cookie = login.headers['set-cookie']!.split(';').first;
  });

  tearDown(() => db.dispose());

  test('没有前端产物时首页给出提示而不是 404', () async {
    final r = await get('/');
    expect(r.statusCode, 200);
    expect(await r.readAsString(), contains('前端未部署'));
  });

  test('建档 → 充值 → 会员卡显示 10 次', () async {
    final c = await post('/api/v1/members', {'name': '张三', 'phone': '13800000001'});
    final id = body(await c.readAsString())['data']['id'] as String;

    await post('/api/v1/members/$id/recharge',
        {'planId': 'plan-normal', 'channel': 'wechat'});

    final d = body(await (await get('/api/v1/members/$id')).readAsString())['data'];
    expect(d['batches'].length, 1);
    expect(d['batches'][0]['remainingTimes'], 10);
    expect(d['batches'][0]['unitValueCents'], 20000);
  });

  test('未做 URL 编码的中文表单也能解析（curl / 脚本场景）', () async {
    final r = await postRaw('/api/v1/members', 'name=李四&phone=13900002222');
    expect(r.statusCode, 200, reason: await r.readAsString());
    final row = db.select("SELECT name FROM member WHERE phone='13900002222'").first;
    expect(row['name'], '李四');
  });

  test('手机号重复建档会被拒绝', () async {
    final a = await post('/api/v1/members', {'name': '张三', 'phone': '13800000001'});
    expect(a.statusCode, 200);
    final b = await post('/api/v1/members', {'name': '李四', 'phone': '13800000001'});
    expect(b.statusCode, 409);
  });

  test('完整链路：下单 → 收定金 → 现金核销 → 日结数字对得上', () async {
    // 1) 在线支付下单（影棚每档 150，2 小时 = 1 档）
    final c = await post('/api/v1/bookings', {
      'studioId': 'studio-a', 'date': '2025-03-05', 'start': '14:00', 'hours': '2',
      'customerName': '张三', 'phone': '13800000001',
      'mode': 'deposit_balance', 'deposit': '50', 'payMethod': 'online',
    });
    final created = body(await c.readAsString())['data'];
    final id = created['id'] as String;
    expect(created['amountCents'], 15000);

    // 2) 收定金 50
    final dep = await post('/api/v1/bookings/$id/deposit',
        {'amountCents': '5000', 'channel': 'wechat'});
    expect(dep.statusCode, 200);

    // 3) 现金核销：定金抵扣 50 + 收尾款 100
    final s = await post('/api/v1/bookings/$id/settle',
        {'method': 'cash', 'cash': '100', 'channel': 'cash'});
    final sd = body(await s.readAsString())['data'];
    expect(sd['revenueCents'], 15000, reason: '营业额 = 定金 + 尾款');
    expect(sd['depositAppliedCents'], 5000);
    expect(sd['cashAmountCents'], 10000);

    // 4) 日结：现金流入 50 + 100 = 150，营业额 150
    final d = body(await (await get('/api/v1/admin/dayclose?date=2025-03-01')).readAsString())['data'];
    expect(d['cashInCents'], 15000);
    expect(d['revenueCents'], 15000);
    expect(d['settleCount'], 1);

    // 5) 预约状态变成已服务
    expect(db.select('SELECT status FROM booking WHERE id=?', [id]).first['status'], 'served');
  });

  test('核销必须选方式；次数不够会被拦下且不落库', () async {
    final c = await post('/api/v1/bookings', {
      'studioId': 'studio-a', 'date': '2025-03-05', 'start': '09:00', 'hours': '2',
      'customerName': '张三', 'phone': '13800000001',
      'mode': 'full', 'deposit': '0', 'payMethod': 'online',
    });
    final id = body(await c.readAsString())['data']['id'] as String;

    // 不传 method
    final noMethod = await post('/api/v1/bookings/$id/settle', {'cash': '150'});
    expect(noMethod.statusCode, 400);
    expect(body(await noMethod.readAsString())['error']['code'], 'bad_method');

    // 走次卡：下单即自动成为会员，但没有次数
    final times = await post('/api/v1/bookings/$id/settle',
        {'method': 'times', 'timesNeeded': '1'});
    expect(times.statusCode, 409);
    expect(body(await times.readAsString())['error']['code'], 'not_enough_times');

    // 全程没有生成结算
    expect(db.select('SELECT COUNT(*) AS c FROM settlement').first['c'], 0);
  });
}
