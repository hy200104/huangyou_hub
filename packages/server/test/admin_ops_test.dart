import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 删除类操作：有账目关联必须拒绝，宁可让店员去停用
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


  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  Future<String> newMember(String phone) async {
    final r = await post('/api/v1/members', {'name': '测试$phone', 'phone': phone});
    return body(await r.readAsString())['data']['id'] as String;
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, auth: false);
    cookie = login.headers['set-cookie']!.split(';').first;
  });

  tearDown(() => db.dispose());

  group('删除会员', () {
    test('没有任何记录的会员可以删', () async {
      final id = await newMember('13800001111');
      final r = await post('/api/v1/members/$id/delete', {});
      expect(r.statusCode, 200, reason: await r.readAsString());
      expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 0);
      expect(db.select("SELECT COUNT(*) AS c FROM audit_log WHERE action='member.delete'").first['c'], 1);
    });

    test('有充值记录的会员不能删 → 409 并提示改用停用', () async {
      final id = await newMember('13800002222');
      await post('/api/v1/members/$id/recharge', {'planId': 'plan-normal'});
      final r = await post('/api/v1/members/$id/delete', {});
      expect(r.statusCode, 409);
      final msg = body(await r.readAsString())['error']['message'] as String;
      expect(msg, contains('充值记录'));
      expect(msg, contains('停用'));
      expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 1, reason: '不能删掉');
    });

    test('调过次数的会员也不能删', () async {
      final id = await newMember('13800003333');
      await post('/api/v1/members/$id/adjust', {'delta': '2', 'reason': '补发'});
      final r = await post('/api/v1/members/$id/delete', {});
      expect(r.statusCode, 409);
    });

    test('删会员会把客户登记退回待处理', () async {
      await post('/intake', {'name': '王小二', 'phone': '13900001111', 'consent': '1'});
      final id = await newMember('13900001111');
      db.execute("UPDATE customer_intake SET member_id=?, status='converted' WHERE phone='13900001111'", [id]);
      await post('/api/v1/members/$id/delete', {});
      final row = db.select("SELECT status, member_id FROM customer_intake WHERE phone='13900001111'").single;
      expect(row['status'], 'pending');
      expect(row['member_id'], isNull);
    });

    test('未登录不能删', () async {
      final id = await newMember('13800004444');
      final r = await post('/api/v1/members/$id/delete', {}, auth: false);
      expect(r.statusCode, 401);
    });
  });

  group('停用 / 启用（次数保留）', () {
    test('停用后剩余次数一点不少', () async {
      final id = await newMember('13800005555');
      await post('/api/v1/members/$id/recharge', {'planId': 'plan-normal'});
      final before = db.select('SELECT times_balance FROM member_card WHERE member_id=?', [id]).first['times_balance'];

      final r = await post('/api/v1/members/$id/status', {'status': 'frozen'});
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final d = body(raw)['data'];
      expect(d['status'], 'frozen');
      expect(d['timesBalance'], before, reason: '停用不能动次数');

      final after = db.select('SELECT times_balance FROM member_card WHERE member_id=?', [id]).first['times_balance'];
      expect(after, before);
      // 批次也还在
      expect(db.select('SELECT COUNT(*) AS c FROM times_batch WHERE member_id=?', [id]).first['c'], 1);
    });

    test('停用后不能自助登录', () async {
      final id = await newMember('13800006666');
      await post('/api/v1/members/$id/pin', {'pin': '1234'});
      await post('/api/v1/members/$id/status', {'status': 'frozen'});
      final r = await post('/api/v1/member/login', {'phone': '13800006666', 'pin': '1234'}, auth: false);
      expect(r.statusCode, 403);
    });

    test('停用会踢掉已登录设备', () async {
      final id = await newMember('13800007777');
      await post('/api/v1/members/$id/pin', {'pin': '1234'});
      final login = await post('/api/v1/member/login', {'phone': '13800007777', 'pin': '1234'}, auth: false);
      final mc = login.headers['set-cookie']!.split(';').first;
      await post('/api/v1/members/$id/status', {'status': 'frozen'});
      final me = await Future.value(app(Request('GET', Uri.parse('http://x/api/v1/member/me'),
          headers: {'cookie': mc})));
      expect(me.statusCode, 401);
    });

    test('启用后次数和登录都恢复', () async {
      final id = await newMember('13800008888');
      await post('/api/v1/members/$id/pin', {'pin': '1234'});
      await post('/api/v1/members/$id/recharge', {'planId': 'plan-trial'});
      await post('/api/v1/members/$id/status', {'status': 'frozen'});
      await post('/api/v1/members/$id/status', {'status': 'normal'});

      final r = await post('/api/v1/member/login', {'phone': '13800008888', 'pin': '1234'}, auth: false);
      expect(r.statusCode, 200);
      expect(db.select('SELECT times_balance FROM member_card WHERE member_id=?', [id]).first['times_balance'], 3);
    });

    test('写审计日志', () async {
      final id = await newMember('13800009999');
      await post('/api/v1/members/$id/status', {'status': 'frozen'});
      await post('/api/v1/members/$id/status', {'status': 'normal'});
      expect(db.select("SELECT COUNT(*) AS c FROM audit_log WHERE action='member.freeze'").first['c'], 1);
      expect(db.select("SELECT COUNT(*) AS c FROM audit_log WHERE action='member.unfreeze'").first['c'], 1);
    });

    test('非法状态被拒', () async {
      final id = await newMember('13800001010');
      final r = await post('/api/v1/members/$id/status', {'status': 'deleted'});
      expect(r.statusCode, 400);
    });

    test('停用的会员不能充值', () async {
      final id = await newMember('13800001020');
      await post('/api/v1/members/$id/status', {'status': 'frozen'});
      final r = await post('/api/v1/members/$id/recharge', {'planId': 'plan-normal'});
      expect(r.statusCode, 409);
    });
  });

;

  group('影棚管理', () {
    test('新建与编辑', () async {
      final c = await post('/api/v1/admin/studios', {'name': 'C 棚', 'capacity': '8'});
      final raw = await c.readAsString();
      expect(c.statusCode, 200, reason: raw);
      final id = body(raw)['data']['id'] as String;

      var row = db.select('SELECT * FROM studio WHERE id=?', [id]).single;
      expect(row['name'], 'C 棚');
      expect(row['capacity'], 8);
      expect(row['status'], 'active');

      await post('/api/v1/admin/studios', {'id': id, 'name': 'C 棚（改）', 'capacity': '10'});
      row = db.select('SELECT * FROM studio WHERE id=?', [id]).single;
      expect(row['name'], 'C 棚（改）');
      expect(row['capacity'], 10);
    });

    test('价格、面积、风格、简介都能保存', () async {
      final c = await post('/api/v1/admin/studios', {
        'name': '精装棚', 'capacity': '6',
        'pricePerHour': '450', 'areaSqm': '150',
        'styles': '白棚,极简', 'description': '带化妆间',
      });
      final raw = await c.readAsString();
      expect(c.statusCode, 200, reason: raw);
      final id = body(raw)['data']['id'] as String;

      final row = db.select('SELECT * FROM studio WHERE id=?', [id]).single;
      expect(row['price_per_hour_cents'], 45000);
      expect(row['area_sqm'], 150);
      expect(row['styles'], '白棚,极简');
      expect(row['description'], '带化妆间');

      await post('/api/v1/admin/studios', {
        'id': id, 'name': '精装棚（改）', 'capacity': '8',
        'pricePerHour': '520', 'areaSqm': '180', 'styles': '实景', 'description': '改过了',
      });
      final after = db.select('SELECT * FROM studio WHERE id=?', [id]).single;
      expect(after['price_per_hour_cents'], 52000);
      expect(after['area_sqm'], 180);
      expect(after['styles'], '实景');
      expect(after['description'], '改过了');
    });

    test('价格参与下单金额（按 2 小时一档）', () async {
      final c = await post('/api/v1/admin/studios', {
        'name': '计价棚', 'capacity': '4', 'pricePerHour': '500',
      });
      final id = body(await c.readAsString())['data']['id'] as String;

      final r = await post('/api/v1/bookings', {
        'studioId': id,
        'date': '2025-06-02', 'start': '09:00', 'hours': '4',
        'customerName': '张三', 'phone': '13800001234', 'mode': 'full',
      });
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      expect(body(raw)['data']['amountCents'], 100000, reason: '500 元/档 × 2 档（4 小时）');
    });

    test('名称必填、人数必须大于 0', () async {
      expect((await post('/api/v1/admin/studios', {'name': '  '})).statusCode, 400);
      expect((await post('/api/v1/admin/studios', {'name': 'x', 'capacity': '0'})).statusCode, 400);
    });

    test('上下架切换', () async {
      final c = await post('/api/v1/admin/studios', {'name': 'D 棚'});
      final id = body(await c.readAsString())['data']['id'] as String;
      final r = await post('/api/v1/admin/studios/$id/toggle', {});
      expect(body(await r.readAsString())['data']['status'], 'disabled');
      await post('/api/v1/admin/studios/$id/toggle', {});
      expect(db.select('SELECT status FROM studio WHERE id=?', [id]).first['status'], 'active');
    });

    test('有预约的影棚不能删', () async {
      final studioId = db.select('SELECT id FROM studio LIMIT 1').first['id'] as String;
      await post('/api/v1/bookings', {
        'studioId': studioId,
        'date': '2025-06-01', 'start': '14:00', 'hours': '2',
        'customerName': '张三', 'phone': '13800001234', 'mode': 'full',
      });
      final r = await post('/api/v1/admin/studios/$studioId/delete', {});
      expect(r.statusCode, 409);
      expect(body(await r.readAsString())['error']['code'], 'has_bookings');
    });

    test('没有预约的影棚可以删', () async {
      final c = await post('/api/v1/admin/studios', {'name': '临时棚'});
      final id = body(await c.readAsString())['data']['id'] as String;
      expect((await post('/api/v1/admin/studios/$id/delete', {})).statusCode, 200);
      expect(db.select('SELECT COUNT(*) AS c FROM studio WHERE id=?', [id]).first['c'], 0);
    });

    test('不填价格时默认 150 元/档', () async {
      final c = await post('/api/v1/admin/studios', {'name': '默认价棚'});
      final id = body(await c.readAsString())['data']['id'] as String;
      expect(db.select('SELECT price_per_hour_cents FROM studio WHERE id=?', [id]).first['price_per_hour_cents'], 15000);
    });

    test('未登录 401', () async {
      expect((await post('/api/v1/admin/studios', {'name': 'x'}, auth: false)).statusCode, 401);
    });
  });
}
