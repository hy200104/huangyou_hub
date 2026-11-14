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
            if (cookie != null) 'cookie': cookie,
          })));

  test('未登录访问首页 → 跳到登录页', () async {
    final r = await get('/');
    expect(r.statusCode, 302);
    expect(r.headers['location'], '/login');
  });

  test('未登录直接 POST 记账接口 → 也跳登录（不落库）', () async {
    final r = await post('/members', {'name': '张三', 'phone': '13800000001'});
    expect(r.statusCode, 302);
    expect(r.headers['location'], contains('/login'));
    expect(db.select('SELECT COUNT(*) AS c FROM member').first['c'], 0);
  });

  test('首次访问要求设置密码，设置后拿到会话', () async {
    final setupPage = await get('/login');
    expect(await setupPage.readAsString(), contains('设置管理员密码'));

    final tooShort = await post('/login', {'password': '123'});
    expect(tooShort.statusCode, 400);

    final mismatch = await post('/login', {'password': 'abc123', 'password2': 'abc124'});
    expect(mismatch.statusCode, 400);

    final ok = await post('/login', {'password': 'abc123', 'password2': 'abc123'});
    expect(ok.statusCode, 302);
    expect(ok.headers['location'], '/admin');
    final setCookie = ok.headers['set-cookie']!;
    expect(setCookie, contains('HttpOnly'));
    expect(setCookie, contains('SameSite=Lax'));

    final token = setCookie.split(';').first; // studio_sid=xxx
    final home = await get('/', cookie: token);
    expect(home.statusCode, 200);
    expect(await home.readAsString(), contains('今日收款'));
  });

  test('密码错误 → 401，且不给会话', () async {
    await post('/login', {'password': 'abc123', 'password2': 'abc123'});
    final bad = await post('/login', {'password': 'wrong'});
    expect(bad.statusCode, 401);
    expect(bad.headers['set-cookie'], isNull);
  });

  test('退出后会话立即失效', () async {
    final login = await post('/login', {'password': 'abc123', 'password2': 'abc123'});
    final cookie = login.headers['set-cookie']!.split(';').first;

    await post('/logout', {}, cookie: cookie);

    final after = await get('/', cookie: cookie);
    expect(after.statusCode, 302, reason: '会话已销毁，应重新登录');
  });

  test('伪造的会话 token 无效', () async {
    final r = await get('/', cookie: 'studio_sid=fake-token');
    expect(r.statusCode, 302);
  });

  group('强制 HTTPS', () {
    Future<Response> req(String path, Map<String, String> headers) =>
        Future.value(app(Request('GET', Uri.parse('http://x$path'), headers: headers)));

    test('公网 http 请求 → 301 跳到 https', () async {
      final r = await req('/login', {
        'host': 'huangyou.win',
        'x-forwarded-proto': 'http',
      });
      expect(r.statusCode, 301);
      expect(r.headers['location'], 'https://huangyou.win/login');
    });

    test('带 query 时也保留参数', () async {
      final r = await req('/intake?x=1', {
        'host': 'huangyou.win',
        'x-forwarded-proto': 'http',
      });
      expect(r.headers['location'], 'https://huangyou.win/intake?x=1');
    });

    test('已经是 https 就不跳', () async {
      final r = await req('/login', {
        'host': 'huangyou.win',
        'x-forwarded-proto': 'https',
      });
      expect(r.statusCode, isNot(301));
    });

    test('localhost 不跳（本地开发要用）', () async {
      final r = await req('/login', {
        'host': 'localhost:8080',
        'x-forwarded-proto': 'http',
      });
      expect(r.statusCode, isNot(301));
    });
  });

  test('密码哈希不是明文，且能校验', () {
    final h = hashPassword('abc123');
    expect(h, startsWith(r'pbkdf2$120000$'));
    expect(h, isNot(contains('abc123')));
    expect(verifyPassword('abc123', h), isTrue);
    expect(verifyPassword('abc124', h), isFalse);

    final h2 = hashPassword('abc123');
    expect(h2, isNot(h), reason: '每次加盐不同');
  });
}
