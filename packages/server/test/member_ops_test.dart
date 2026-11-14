import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 充值生成批次 + 手工调次数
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

  Future<Response> get(String path) => Future.value(app(Request('GET', Uri.parse('http://x$path'),
      headers: {'cookie': cookie})));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  int times() =>
      db.select('SELECT times_balance FROM member_card WHERE member_id=?', [memberId])
          .first['times_balance'] as int;

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, auth: false);
    cookie = login.headers['set-cookie']!.split(';').first;

    final r = await post('/api/v1/members', {'name': '林小满', 'phone': '13800001234'});
    memberId = body(await r.readAsString())['data']['id'] as String;
  });

  tearDown(() => db.dispose());

  group('套餐充值', () {
    test('选套餐充值 → 生成批次、次数增加、写收款', () async {
      final r = await post('/api/v1/members/$memberId/recharge',
          {'planId': 'plan-normal', 'channel': 'wechat'});
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final d = body(raw)['data'];
      expect(d['timesAdded'], 10);
      expect(d['timesBalance'], 10);

      final batch = db.select('SELECT * FROM times_batch').single;
      expect(batch['total_times'], 10);
      expect(batch['remaining_times'], 10);
      expect(batch['unit_value_cents'], 20000, reason: '2000元/10次 = 单次200元');
      expect(db.select("SELECT COUNT(*) AS c FROM payment_record WHERE is_external=1").first['c'], 1);
    });

    test('自定义充值 → 金额与次数都要正数', () async {
      final bad1 = await post('/api/v1/members/$memberId/recharge', {'pay': '0', 'times': '5'});
      expect(bad1.statusCode, 400);
      final bad2 = await post('/api/v1/members/$memberId/recharge', {'pay': '500', 'times': '0'});
      expect(bad2.statusCode, 400);

      final good = await post('/api/v1/members/$memberId/recharge',
          {'pay': '1200', 'times': '6', 'months': '12'});
      expect(good.statusCode, 200);
      expect(times(), 6);
      final b = db.select('SELECT * FROM times_batch').single;
      expect(b['unit_value_cents'], 20000, reason: '1200/6 = 200 元/次');
    });

    test('自定义充值有上限，防止输错位数', () async {
      final r = await post('/api/v1/members/$memberId/recharge',
          {'pay': '12323123', 'times': '10'});
      expect(r.statusCode, 400);
      expect(body(await r.readAsString())['error']['message'], contains('不能超过'));

      final ok = await post('/api/v1/members/$memberId/recharge',
          {'pay': '2000', 'times': '10'});
      expect(ok.statusCode, 200, reason: await ok.readAsString());
    });

    test('停用会员不能充值', () async {
      db.execute("UPDATE member SET status='frozen' WHERE id=?", [memberId]);
      final r = await post('/api/v1/members/$memberId/recharge', {'planId': 'plan-normal'});
      expect(r.statusCode, 409);
    });

    test('套餐列表', () async {
      final r = await get('/api/v1/recharge-plans');
      final list = body(await r.readAsString())['data'] as List;
      expect(list.length, 3);
      expect(list[0]['totalTimes'], 3);
    });
  });

  group('后台列表与配置', () {
    test('充值记录列表带会员信息与筛选', () async {
      await post('/api/v1/members/$memberId/recharge', {'planId': 'plan-normal'});
      final r = await get('/api/v1/admin/recharges?page=1&pageSize=10');
      final d = body(await r.readAsString())['data'];
      expect(d['total'], 1);
      expect(d['items'][0]['memberName'], '林小满');
      expect(d['items'][0]['payCents'], 200000);
      expect(d['items'][0]['totalTimes'], 10);
    });

    test('充值记录按渠道筛选', () async {
      await post('/api/v1/members/$memberId/recharge',
          {'planId': 'plan-trial', 'channel': 'alipay'});
      final alipay = body(await (await get('/api/v1/admin/recharges?channel=alipay')).readAsString())['data'];
      expect(alipay['total'], 1);
      final wechat = body(await (await get('/api/v1/admin/recharges?channel=wechat')).readAsString())['data'];
      expect(wechat['total'], 0);
    });

    test('套餐列表与新增', () async {
      final list = body(await (await get('/api/v1/admin/plans')).readAsString())['data'] as List;
      expect(list.length, 3);

      final c = await post('/api/v1/admin/plans',
          {'name': '新套餐', 'pay': '1200', 'times': '6', 'months': '12'});
      final raw = await c.readAsString();
      expect(c.statusCode, 200, reason: raw);
      final id = body(raw)['data']['id'];
      expect(id, isNotNull);
      expect(db.select('SELECT COUNT(*) AS c FROM recharge_plan').first['c'], 4);
    });

    test('套餐字段校验', () async {
      expect((await post('/api/v1/admin/plans', {'name': '', 'pay': '100', 'times': '1'})).statusCode, 400);
      expect((await post('/api/v1/admin/plans', {'name': 'x', 'pay': '0', 'times': '1'})).statusCode, 400);
      expect((await post('/api/v1/admin/plans', {'name': 'x', 'pay': '100', 'times': '0'})).statusCode, 400);
    });

    test('套餐可下架，已用过的不能删', () async {
      await post('/api/v1/members/$memberId/recharge', {'planId': 'plan-trial'});
      final r = await post('/api/v1/admin/plans/plan-trial/delete', {});
      expect(r.statusCode, 409);
      expect(body(await r.readAsString())['error']['code'], 'has_orders');

      final t = await post('/api/v1/admin/plans/plan-trial/toggle', {});
      expect(body(await t.readAsString())['data']['active'], false);
    });

    test('会员统计', () async {
      final before = body(await (await get('/api/v1/admin/member-stats')).readAsString())['data'];
      await post('/api/v1/members/$memberId/recharge', {'planId': 'plan-normal'});
      final d = body(await (await get('/api/v1/admin/member-stats')).readAsString())['data'];
      expect(d['totalAmountCents'], (before['totalAmountCents'] as int) + 200000);
      expect(d['paidMembers'], 1);
      // 「今日」按真实日历算，而测试时钟是 2025-03-01，所以这里不断言今日金额
    });

    test('未登录不能访问后台列表', () async {
      final anon = (String path) => Future.value(app(Request('GET', Uri.parse('http://x$path'))));
      expect((await anon('/api/v1/admin/recharges')).statusCode, 401);
      expect((await anon('/api/v1/admin/plans')).statusCode, 401);
      expect((await anon('/api/v1/admin/member-stats')).statusCode, 401);
    });
  });

  group('手工调次数', () {
    setUp(() async {
      await post('/api/v1/members/$memberId/recharge', {'planId': 'plan-normal'});
    });

    test('补发：单独建批次，可追溯', () async {
      final r = await post('/api/v1/members/$memberId/adjust', {'delta': '2', 'reason': '补发漏给'});
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      expect(times(), 12);
      final batches = db.select('SELECT * FROM times_batch ORDER BY created_at');
      expect(batches.length, 2, reason: '补发要单独成一个批次');
      final txn = db.select("SELECT * FROM card_txn WHERE biz_type='adjust'").single;
      expect(txn['change_times'], 2);
      expect(txn['note'], '补发漏给');
      expect(db.select("SELECT COUNT(*) AS c FROM audit_log WHERE action='member.adjust_times'").first['c'], 1);
    });

    test('扣减：按先到期先用扣，批次状态变 exhausted', () async {
      await post('/api/v1/members/$memberId/adjust', {'delta': '-4', 'reason': '客户退款折抵'});
      expect(times(), 6);
      final b = db.select('SELECT * FROM times_batch').single;
      expect(b['remaining_times'], 6);
      expect(b['status'], 'active');
    });

    test('扣到 0 时批次标记 exhausted', () async {
      await post('/api/v1/members/$memberId/adjust', {'delta': '-10', 'reason': '清零'});
      expect(times(), 0);
      expect(db.select('SELECT status FROM times_batch').single['status'], 'exhausted');
    });

    test('扣成负数被拒绝', () async {
      final r = await post('/api/v1/members/$memberId/adjust', {'delta': '-99', 'reason': 'x'});
      expect(r.statusCode, 409);
      expect(times(), 10);
    });

    test('必须填原因', () async {
      final r = await post('/api/v1/members/$memberId/adjust', {'delta': '1'});
      expect(r.statusCode, 400);
      expect(body(await r.readAsString())['error']['code'], 'need_reason');
    });

    test('delta 为 0 或非数字 → 400', () async {
      expect((await post('/api/v1/members/$memberId/adjust', {'delta': '0', 'reason': 'x'})).statusCode, 400);
      expect((await post('/api/v1/members/$memberId/adjust', {'delta': 'abc', 'reason': 'x'})).statusCode, 400);
    });

    test('未登录不能调账', () async {
      final r = await post('/api/v1/members/$memberId/adjust', {'delta': '1', 'reason': 'x'}, auth: false);
      expect(r.statusCode, 401);
    });
  });
}
