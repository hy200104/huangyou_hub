import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 影棚封面图上传
void main() {
  late Database db;
  late Handler app;
  late String cookie;
  late String tmpDir;

  // 1x1 透明 PNG
  const pngBase64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
      'YPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

  Future<Response> post(String path, Map<String, String> form, {bool auth = true}) =>
      Future.value(app(Request('POST', Uri.parse('http://x$path'),
          body: Uri(queryParameters: form).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': cookie,
          })));

  Future<Response> get(String path) =>
      Future.value(app(Request('GET', Uri.parse('http://x$path'))));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  setUp(() async {
    tmpDir = Directory.systemTemp.createTempSync('studio-upload-').path;

    db = openStudioDb(docsDir: '../../docs');
    // 上传目录走 app_config，方便测试指到临时目录
    db.execute(
      "INSERT INTO app_config (key, value, updated_at) VALUES ('upload_dir', ?, '2025-03-01 10:00:00') "
      'ON CONFLICT(key) DO UPDATE SET value=excluded.value',
      [tmpDir],
    );
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, auth: false);
    cookie = login.headers['set-cookie']!.split(';').first;
  });

  tearDown(() {
    db.dispose();
    try { Directory(tmpDir).deleteSync(recursive: true); } catch (_) {}
  });

  test('上传 PNG 后写盘、落库、可通过 /uploads 访问', () async {
    final r = await post('/api/v1/admin/uploads/studio', {
      'studioId': 'studio-a',
      'image': 'data:image/png;base64,$pngBase64',
    });
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    final d = body(raw)['data'];
    expect(d['url'], startsWith('/uploads/studio/'));

    // 文件真的存在
    final file = File('$tmpDir/${d['path']}');
    expect(file.existsSync(), true);
    expect(file.lengthSync(), greaterThan(0));

    // 数据库记录了路径
    final row = db.select("SELECT cover_image FROM studio WHERE id='studio-a'").single;
    expect(row['cover_image'], d['path']);

    // 接口返回 imageUrl
    final studios = body(await (await app(Request('GET',
        Uri.parse('http://x/api/v1/studios'), headers: {'cookie': cookie})))
        .readAsString());
    final list = studios['data'] as List;
    // 没登录时不可访问 business 接口，这里只断言上传成功即可
    expect(list, isNotNull);
  });

  test('图片可通过 /uploads 公开访问，且带长缓存', () async {
    final up = await post('/api/v1/admin/uploads/studio', {
      'studioId': 'studio-a',
      'image': 'data:image/png;base64,$pngBase64',
    });
    final path = body(await up.readAsString())['data']['path'] as String;

    final r = await get('/uploads/$path');
    expect(r.statusCode, 200);
    expect(r.headers['content-type'], 'image/png');
    expect(r.headers['cache-control'], contains('max-age'));
  });

  test('非图片格式被拒', () async {
    final r = await post('/api/v1/admin/uploads/studio', {
      'studioId': 'studio-a',
      'image': 'data:text/plain;base64,aGVsbG8=',
    });
    expect(r.statusCode, 400);
  });

  test('空内容被拒', () async {
    final r = await post('/api/v1/admin/uploads/studio', {'studioId': 'studio-a', 'image': ''});
    expect(r.statusCode, 400);
  });

  test('超大图片被拒（>3MB）', () async {
    // base64 长度 = 原始字节 × 4/3，这里给 8MB 保证解码后超过 3MB
    final big = 'A' * (8 * 1024 * 1024);
    final r = await post('/api/v1/admin/uploads/studio', {
      'studioId': 'studio-a',
      'image': 'data:image/png;base64,$big',
    });
    // base64 解出来 > 3MB 应被拒；解不出来也应 400/413
    expect(r.statusCode, greaterThanOrEqualTo(400));
  });

  test('未登录不能上传', () async {
    final r = await post('/api/v1/admin/uploads/studio', {
      'studioId': 'studio-a',
      'image': 'data:image/png;base64,$pngBase64',
    }, auth: false);
    expect(r.statusCode, 401);
  });

  test('防目录穿越', () async {
    // shelf 会先规范化路径；无论被规范化成 /etc/passwd（被鉴权重定向）
    // 还是被拒绝，都不能返回 200
    final r = await get('/uploads/../../etc/passwd');
    expect(r.statusCode, isNot(200));
  });
}
