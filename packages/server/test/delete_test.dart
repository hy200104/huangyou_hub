import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 删除的保护逻辑：有账的单据一律不许删。
void main() {
  late Database db;
  late Handler app;
  late String cookie;

  Future<Response> get(String path, {String? c}) => Future.value(
      app(Request('GET', Uri.parse('http://x$path'),
          headers: {'cookie': c ?? cookie})));

  Future<Response> post(String path, Map<String, String> form, {String? c}) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: form).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            'cookie': c ?? (path == '/login' ? '' : cookie),
          })));

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));

    final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'});
    cookie = login.headers['set-cookie']!.split(';').first;
  });

  tearDown(() => db.dispose());

  String newMember(String name, String phone) {
    db.execute(
      "INSERT INTO member (id, store_id, name, phone, created_at, updated_at) "
      "VALUES (?, 'store-1', ?, ?, '2025-03-01', '2025-03-01')",
      ['m-$phone', name, phone],
    );
    db.execute(
      "INSERT INTO member_card (member_id, times_balance, updated_at) "
      "VALUES (?, 0, '2025-03-01')", ['m-$phone']);
    return 'm-$phone';
  }

  group('会员删除', () {
    test('干净的会员可以删除', () async {
      final id = newMember('张小美', '13800000001');
      final r = await post('/member/$id/delete', {});
      expect(r.statusCode, 303);
      expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 0);
      expect(db.select('SELECT COUNT(*) AS c FROM member_card').first['c'], 0);
    });

    test('有充值记录 → 拒绝删除，并说明原因', () async {
      final id = newMember('张小美', '13800000002');
      await post('/member/$id/recharge', {'planId': 'plan-normal', 'channel': 'wechat'});

      final r = await post('/member/$id/delete', {});
      expect(r.statusCode, 303);
      final loc = Uri.decodeComponent(r.headers['location']!);
      expect(loc, contains('不能删除'));
      expect(loc, contains('充值记录'));
      expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 1);
    });

    test('有预约记录 → 也拒绝', () async {
      final id = newMember('张小美', '13800000003');
      await post('/bookings', {
        'date': '2025-03-05', 'start': '14:00', 'hours': '2',
        'studioId': 'studio-a',
        'mode': 'deposit_balance', 'deposit': '200',
        'customerName': '张小美', 'memberId': id,
      });
      final r = await post('/member/$id/delete', {});
      expect(Uri.decodeComponent(r.headers['location']!), contains('预约记录'));
    });

    test('从客户登记转来的会员可以删除，登记退回待处理', () async {
      // 复现线上那次失败：会员只有 member_card + customer_intake 两处引用
      await post('/intake', {'name': '吕彦霖', 'phone': '15555555555', 'consent': '1'});
      final intakeId =
          db.select('SELECT id FROM customer_intake').single['id'] as String;
      final conv = await post('/intake/$intakeId/convert', {});
      final memberId =
          conv.headers['location']!.split('?').first.split('/').last;

      expect(db.select('SELECT COUNT(*) AS c FROM customer_intake WHERE status=?',
          ['converted']).first['c'], 1);

      final r = await post('/member/$memberId/delete', {});
      expect(r.statusCode, 303);
      expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 0,
          reason: '会员应被删除');
      expect(db.select('SELECT COUNT(*) AS c FROM member_card').first['c'], 0);

      final intake = db.select('SELECT * FROM customer_intake').single;
      expect(intake['status'], 'pending', reason: '登记应退回待处理');
      expect(intake['member_id'], isNull);
      expect(intake['handled_at'], isNull);

      final loc = Uri.decodeComponent(r.headers['location']!);
      expect(loc, contains('已删除'));
      expect(loc, contains('退回待处理'));
    });

    test('失败时绝不把 SQL 异常原文抛给店员', () async {
      final id = newMember('张小美', '13800000005');
      await post('/member/$id/recharge', {'planId': 'plan-normal', 'channel': 'wechat'});
      final r = await post('/member/$id/delete', {});
      final loc = Uri.decodeComponent(r.headers['location']!);
      expect(loc, isNot(contains('SqliteException')));
      expect(loc, isNot(contains('FOREIGN KEY')));
      expect(loc, contains('注销'));
    });

    test('注销会员：保留档案，状态改 closed', () async {
      final id = newMember('张小美', '13800000004');
      await post('/member/$id/recharge', {'planId': 'plan-normal', 'channel': 'wechat'});
      await post('/member/$id/close', {});

      final row = db.select('SELECT status FROM member WHERE id=?', [id]).single;
      expect(row['status'], 'closed');
      expect(db.select('SELECT COUNT(*) AS c FROM recharge_order').first['c'], 1,
          reason: '历史流水必须保留');
    });
  });

  group('预约删除', () {
    test('未收款的预约可以删除', () async {
      await post('/bookings', {
        'date': '2025-03-05', 'start': '14:00', 'hours': '2',
        'studioId': 'studio-a',
        'mode': 'deposit_balance', 'deposit': '200', 'customerName': '张三',
      });
      final id = db.select('SELECT id FROM booking').single['id'] as String;

      final r = await post('/booking/$id/delete', {});
      expect(r.statusCode, 303);
      expect(db.select('SELECT COUNT(*) AS c FROM booking').first['c'], 0);
    });

    test('已收定金的预约 → 拒绝删除', () async {
      await post('/bookings', {
        'date': '2025-03-05', 'start': '14:00', 'hours': '2',
        'studioId': 'studio-a',
        'mode': 'deposit_balance', 'deposit': '200', 'customerName': '张三',
      });
      final id = db.select('SELECT id FROM booking').single['id'] as String;
      await post('/booking/$id/deposit', {'amount': '200', 'channel': 'wechat'});

      final r = await post('/booking/$id/delete', {});
      expect(Uri.decodeComponent(r.headers['location']!), contains('不能删除'));
      expect(db.select('SELECT COUNT(*) AS c FROM booking').first['c'], 1);
    });

    test('已收定金的预约也不能直接取消，必须先进退款流程', () async {
      await post('/bookings', {
        'date': '2025-03-05', 'start': '14:00', 'hours': '2',
        'studioId': 'studio-a',
        'mode': 'deposit_balance', 'deposit': '200', 'customerName': '张三',
      });
      final id = db.select('SELECT id FROM booking').single['id'] as String;
      await post('/booking/$id/deposit', {'amount': '200', 'channel': 'wechat'});

      final r = await post('/booking/$id/cancel', {'reason': '客人有事'});
      expect(Uri.decodeComponent(r.headers['location']!), contains('请先退定金或没收'));
    });

    test('未收款的预约可以直接取消', () async {
      await post('/bookings', {
        'date': '2025-03-05', 'start': '14:00', 'hours': '2',
        'studioId': 'studio-a',
        'mode': 'full', 'deposit': '0', 'customerName': '张三',
      });
      final id = db.select('SELECT id FROM booking').single['id'] as String;
      await post('/booking/$id/cancel', {'reason': '改期'});

      final row = db.select('SELECT status FROM booking WHERE id=?', [id]).single;
      expect(row['status'], 'cancelled');
    });
  });

  group('客户登记删除', () {
    test('待处理的登记可以删除', () async {
      await post('/intake', {
        'name': '张小美', 'phone': '13800001234', 'consent': '1',
      });
      final id = db.select('SELECT id FROM customer_intake').single['id'] as String;

      final r = await post('/intake/$id/delete', {});
      expect(r.statusCode, 303);
      expect(db.select('SELECT COUNT(*) AS c FROM customer_intake').first['c'], 0);
    });

    test('已转成会员的登记不能删除（防止丢失来源追溯）', () async {
      await post('/intake', {
        'name': '张小美', 'phone': '13800001234', 'consent': '1',
      });
      final id = db.select('SELECT id FROM customer_intake').single['id'] as String;
      await post('/intake/$id/convert', {});

      final r = await post('/intake/$id/delete', {});
      expect(Uri.decodeComponent(r.headers['location']!), contains('不能删除'));
      expect(db.select('SELECT COUNT(*) AS c FROM customer_intake').first['c'], 1);
    });
  });

  group('审计日志', () {
    int auditCount(String action) => db
        .select("SELECT COUNT(*) AS c FROM audit_log WHERE action=?", [action])
        .first['c'] as int;

    test('删除会员会写 audit_log', () async {
      final id = newMember('张小美', '13800000011');
      await post('/member/$id/delete', {});
      expect(auditCount('member.delete'), 1);
      final row = db.select("SELECT * FROM audit_log WHERE action='member.delete'").single;
      expect(row['before_json'], contains('张小美'));
    });

    test('注销会员会写 audit_log', () async {
      final id = newMember('张小美', '13800000012');
      await post('/member/$id/close', {});
      expect(auditCount('member.close'), 1);
    });

    test('取消预约会写 audit_log', () async {
      await post('/bookings', {
        'date': '2025-03-05', 'start': '14:00', 'hours': '2',
        'studioId': 'studio-a',
        'mode': 'full', 'deposit': '0', 'customerName': '张三',
      });
      final id = db.select('SELECT id FROM booking').single['id'] as String;
      await post('/booking/$id/cancel', {'reason': '改期'});
      expect(auditCount('booking.cancel'), 1);
    });

    test('删除预约会写 audit_log', () async {
      await post('/bookings', {
        'date': '2025-03-06', 'start': '10:00', 'hours': '1',
        'studioId': 'studio-a',
        'mode': 'full', 'deposit': '0', 'customerName': '李四',
      });
      final id = db.select('SELECT id FROM booking').single['id'] as String;
      await post('/booking/$id/delete', {});
      expect(auditCount('booking.delete'), 1);
    });

    test('删除客户登记会写 audit_log', () async {
      await post('/intake', {'name': '王小二', 'phone': '13800009999', 'consent': '1'});
      final id = db.select('SELECT id FROM customer_intake').single['id'] as String;
      await post('/intake/$id/delete', {});
      expect(auditCount('intake.delete'), 1);
    });
  });

  group('店名', () {
    test('页面标题显示 尘光映画摄影工作室', () async {
      final html = await (await get('/')).readAsString();
      expect(html, contains('尘光映画摄影工作室'));
    });

    test('客户登记页页脚也是店名', () async {
      final html = await (await get('/intake')).readAsString();
      expect(html, contains('尘光映画摄影工作室'));
    });
  });
}
