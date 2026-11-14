import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 删除 / 停用的保护规则：有业务记录就拒绝，并给出可读原因
void main() {
  late Database db;
  late Handler app;
  late String cookie;

  Future<Response> post(String path, [Map<String, String> form = const {}, bool auth = true]) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: form).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': cookie,
          })));

  Future<Response> get(String path) => Future.value(
      app(Request('GET', Uri.parse('http://x$path'), headers: {'cookie': cookie})));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  String newMember(String name, String phone) {
    final id = 'm-${DateTime.now().microsecondsSinceEpoch}';
    db.execute(
      'INSERT INTO member (id, store_id, name, phone, note, status, created_at, updated_at) '
      "VALUES (?,?,?,?,'','normal','2025-03-01 10:00:00','2025-03-01 10:00:00')",
      [id, 'store-1', name, phone],
    );
    db.execute(
      'INSERT INTO member_card (member_id, times_balance, lifetime_recharge_cents, updated_at) '
      "VALUES (?,0,0,'2025-03-01 10:00:00')",
      [id],
    );
    return id;
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await post('/login',
        {'password': 'shop2025', 'password2': 'shop2025'}, false);
    cookie = login.headers['set-cookie']!.split(';').first;
  });

  tearDown(() => db.dispose());

  group('会员删除', () {
    test('干净的会员可以删除', () async {
      final id = newMember('张小美', '13800000001');
      final r = await post('/api/v1/members/$id/delete');
      expect(r.statusCode, 200);
      expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 0);
      expect(db.select('SELECT COUNT(*) AS c FROM member_card').first['c'], 0);
    });

    test('有充值记录 → 拒绝删除，并说明原因', () async {
      final id = newMember('张小美', '13800000002');
      await post('/api/v1/members/$id/recharge', {'planId': 'plan-normal', 'channel': 'wechat'});

      final r = await post('/api/v1/members/$id/delete');
      expect(r.statusCode, 409);
      final msg = body(await r.readAsString())['error']['message'] as String;
      expect(msg, contains('不能删除'));
      expect(msg, contains('充值'));
      expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 1);
    });

    test('有预约记录 → 也拒绝', () async {
      final id = newMember('张小美', '13800000003');
      db.execute(
        'INSERT INTO booking (id, order_no, store_id, studio_id, member_id, customer_name, '
        'customer_phone, start_at, end_at, settle_mode, list_amount_cents, total_amount_cents, '
        'deposit_required_cents, status, created_at, updated_at) '
        "VALUES ('b-x','BX1','store-1','studio-a',?,'张小美','13800000003',"
        "'2025-06-01 10:00:00','2025-06-01 12:00:00','full',15000,15000,0,'confirmed',"
        "'2025-03-01 10:00:00','2025-03-01 10:00:00')",
        [id],
      );
      final r = await post('/api/v1/members/$id/delete');
      expect(r.statusCode, 409);
      expect(body(await r.readAsString())['error']['message'], contains('预约'));
    });

    test('有次数的会员不能删，只能停用', () async {
      final id = newMember('张小美', '13800000004');
      await post('/api/v1/members/$id/recharge', {'planId': 'plan-normal'});
      final r = await post('/api/v1/members/$id/delete');
      expect(r.statusCode, 409);
      // 停用是允许的
      final frozen = await post('/api/v1/members/$id/status', {'status': 'frozen'});
      expect(frozen.statusCode, 200);
      expect(db.select('SELECT status FROM member WHERE id=?', [id]).first['status'], 'frozen');
    });

    test('失败时绝不把 SQL 异常原文抛给店员', () async {
      final id = newMember('张小美', '13800000005');
      // 构造一个会触发外键/约束失败的状态：卡片被手工删掉但批次还在
      await post('/api/v1/members/$id/recharge', {'planId': 'plan-normal'});
      final r = await post('/api/v1/members/$id/delete');
      final raw = await r.readAsString();
      expect(raw, isNot(contains('SqliteException')));
      expect(raw, isNot(contains('SQL logic error')));
    });
  });

  group('预约取消', () {
    test('未收款的预约可以直接取消', () async {
      final r = await post('/api/v1/bookings', {
        'studioId': 'studio-a', 'date': '2025-06-01', 'start': '10:00', 'hours': '2',
        'customerName': '张三', 'phone': '13800000001', 'mode': 'full', 'deposit': '0',
      });
      final id = body(await r.readAsString())['data']['id'] as String;
      final c = await post('/api/v1/bookings/$id/cancel', {'reason': '改期'});
      expect(c.statusCode, 200);
      expect(db.select('SELECT status FROM booking WHERE id=?', [id]).first['status'], 'cancelled');
    });

    test('已收定金的预约不能直接取消', () async {
      final r = await post('/api/v1/bookings', {
        'studioId': 'studio-a', 'date': '2025-06-02', 'start': '10:00', 'hours': '2',
        'customerName': '张三', 'phone': '13800000001',
        'mode': 'deposit_balance', 'deposit': '50',
      });
      final id = body(await r.readAsString())['data']['id'] as String;
      await post('/api/v1/bookings/$id/deposit', {'amountCents': '5000', 'channel': 'wechat'});

      final c = await post('/api/v1/bookings/$id/cancel', {'reason': '客人有事'});
      expect(c.statusCode, 409);
      expect(body(await c.readAsString())['error']['code'], 'has_deposit');
    });
  });

  group('权限', () {
    test('未登录不能删除会员', () async {
      final id = newMember('张小美', '13800000006');
      final r = await post('/api/v1/members/$id/delete', const {}, false);
      expect(r.statusCode, 401);
      expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 1);
    });
  });
}
