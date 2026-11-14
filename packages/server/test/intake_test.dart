import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

void main() {
  late Database db;
  late Handler app;

  setUp(() {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
  });

  tearDown(() => db.dispose());

  Future<Response> get(String path, {String? cookie}) => Future.value(
      app(Request('GET', Uri.parse('http://x$path'),
          headers: cookie == null ? {} : {'cookie': cookie})));

  Future<Response> post(String path, Map<String, String> form, {String? cookie}) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: form).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            'x-forwarded-for': '1.2.3.4',
            if (cookie != null) 'cookie': cookie,
          })));

  Map<String, String> validForm([Map<String, String> over = const {}]) => {
        'name': '张小美',
        'phone': '13800001234',
        'consent': '1',
        'wechat': 'meimei',
        'prefer_date': '2025-04-01',
        'note': '想拍黑白，带一只狗',
        ...over,
      };

  group('公开访问', () {
    test('客户不需要登录就能打开登记页', () async {
      final r = await get('/intake');
      expect(r.statusCode, 200);
      final html = await r.readAsString();
      expect(html, contains('到店登记'));
      expect(html, contains('手机号'));
      expect(html, contains('同意'));
    });

    test('登记页不含任何已有客户数据', () async {
      db.execute(
          "INSERT INTO member (id, store_id, name, phone, created_at, updated_at) "
          "VALUES ('m9','store-1','老客户','13900000009','2025-01-01','2025-01-01')");
      final html = await (await get('/intake')).readAsString();
      expect(html, isNot(contains('老客户')));
      expect(html, isNot(contains('13900000009')));
    });

    test('成功页也是公开的', () async {
      final r = await get('/intake/ok/A7K3');
      expect(r.statusCode, 200);
      expect(await r.readAsString(), contains('A7K3'));
    });
  });

  group('提交校验', () {
    test('正常提交 → 落库并跳到成功页', () async {
      final r = await post('/intake', validForm());
      expect(r.statusCode, 302);
      expect(r.headers['location'], startsWith('/intake/ok/'));

      final row = db.select('SELECT * FROM customer_intake').single;
      expect(row['name'], '张小美');
      expect(row['phone'], '13800001234');
      expect(row['status'], 'pending');
      expect(row['consent_at'], isNotNull);
      expect(row['consent_version'], 'v1');
      expect((row['code'] as String).length, 4);
    });

    test('手机号格式不对 → 400 且保留已填内容', () async {
      final r = await post('/intake', validForm({'phone': '12345'}));
      expect(r.statusCode, 400);
      final html = await r.readAsString();
      expect(html, contains('手机号格式不对'));
      expect(html, contains('张小美'), reason: '不能让客户重填全部内容');
      expect(db.select('SELECT COUNT(*) AS c FROM customer_intake').first['c'], 0);
    });

    test('没勾同意 → 拒绝（个保法要求）', () async {
      final r = await post('/intake', {...validForm()}..remove('consent'));
      expect(r.statusCode, 400);
      expect(await r.readAsString(), contains('同意'));
      expect(db.select('SELECT COUNT(*) AS c FROM customer_intake').first['c'], 0);
    });

    test('蜜罐字段被填 → 假装成功但不入库', () async {
      final r = await post('/intake', validForm({'website': 'http://spam'}));
      expect(r.statusCode, 200);
      expect(await r.readAsString(), contains('登记好了'));
      expect(db.select('SELECT COUNT(*) AS c FROM customer_intake').first['c'], 0,
          reason: '机器人提交不能写进库');
    });

    test('同一手机号 24 小时内重复提交被拦', () async {
      expect((await post('/intake', validForm())).statusCode, 302);
      expect((await post('/intake', validForm())).statusCode, 302);
      final third = await post('/intake', validForm());
      expect(third.statusCode, 400);
      expect(db.select('SELECT COUNT(*) AS c FROM customer_intake').first['c'], 2);
    });
  });

  group('二维码', () {
    test('公开可访问，返回 SVG', () async {
      final r = await get('/qr.svg');
      expect(r.statusCode, 200);
      expect(r.headers['content-type'], contains('image/svg+xml'));
      final svg = await r.readAsString();
      expect(svg, startsWith('<?xml'));
      expect(svg, contains('<path'));
      expect(svg, contains('viewBox'));
    });

    test('scale 越大，图越大', () async {
      final small = await (await get('/qr.svg?scale=4')).readAsString();
      final big = await (await get('/qr.svg?scale=12')).readAsString();
      final w1 = int.parse(RegExp(r'width="(\d+)"').firstMatch(small)!.group(1)!);
      final w2 = int.parse(RegExp(r'width="(\d+)"').firstMatch(big)!.group(1)!);
      expect(w2, greaterThan(w1));
      expect(w1 % 4, 0, reason: '尺寸 = (模块数+留白*2) × scale');
    });

    test('scale 会被限制在合理范围', () async {
      final r = await get('/qr.svg?scale=9999');
      expect(r.statusCode, 200);
      final svg = await r.readAsString();
      final w = int.parse(RegExp(r'width="(\d+)"').firstMatch(svg)!.group(1)!);
      expect(w, lessThanOrEqualTo((33 + 8) * 40));
    });

    test('后台页面里嵌了二维码图', () async {
      final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'});
      final cookie = login.headers['set-cookie']!.split(';').first;
      final html = await (await get('/intake-list', cookie: cookie)).readAsString();
      expect(html, contains('/qr.svg'));
      expect(html, contains('客户扫码登记'));
    });
  });

  group('前台处理', () {
    late String cookie;

    setUp(() async {
      final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'});
      cookie = login.headers['set-cookie']!.split(';').first;
    });

    test('登记列表需要登录', () async {
      final anon = await get('/intake-list');
      expect(anon.statusCode, 302);
      expect(anon.headers['location'], startsWith('/login'));
    });

    test('登录后能看到待处理登记', () async {
      await post('/intake', validForm());
      final r = await get('/intake-list', cookie: cookie);
      final html = await r.readAsString();
      expect(html, contains('张小美'));
      expect(html, contains('13800001234'));
      expect(html, contains('想拍黑白'));
    });

    test('一键转成会员，并回填 member_id', () async {
      await post('/intake', validForm());
      final id = db.select('SELECT id FROM customer_intake').single['id'] as String;

      final r = await post('/intake/$id/convert', {}, cookie: cookie);
      expect(r.statusCode, 303); // Response.seeOther
      expect(r.headers['location'], startsWith('/member/'));

      final row = db.select('SELECT * FROM customer_intake').single;
      expect(row['status'], 'converted');
      expect(row['member_id'], isNotNull);

      final member = db.select('SELECT * FROM member').single;
      expect(member['name'], '张小美');
      expect(member['phone'], '13800001234');
      expect(db.select('SELECT COUNT(*) AS c FROM member_card').first['c'], 1);
    });

    test('手机号已是会员时，只关联不再建档', () async {
      await post('/members', {'name': '老会员', 'phone': '13800001234'});
      await post('/intake', validForm());
      final id = db.select('SELECT id FROM customer_intake').single['id'] as String;

      await post('/intake/$id/convert', {}, cookie: cookie);

      expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 1,
          reason: '不能重复建档');
      expect(db.select('SELECT status FROM customer_intake').single['status'],
          'converted');
    });
  });
}
