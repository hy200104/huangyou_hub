import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

void main() {
  late Database db;
  late Handler app;
  late String cookie;

  Future<Response> post(String p, [Map<String, String> f = const {}, bool auth = true]) =>
      Future.value(app(Request('POST', Uri.parse('http://x$p'),
          body: Uri(queryParameters: f).query,
          headers: {'content-type': 'application/x-www-form-urlencoded', if (auth) 'cookie': cookie})));

  Future<Response> get(String p) =>
      Future.value(app(Request('GET', Uri.parse('http://x$p'), headers: {'cookie': cookie})));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final l = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, false);
    cookie = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  test('一键备份：生成文件、校验通过、行数一致', () async {
    db.execute("INSERT INTO member (id, store_id, name, phone, note, status, created_at, updated_at) "
        "VALUES ('m1','store-1','张三','13800000001','','normal','2025-03-01 10:00:00','2025-03-01 10:00:00')");

    final r = await post('/api/v1/admin/backup');
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    final d = body(raw)['data'];
    final v = d['validation'] as Map<String, dynamic>;

    expect(v['integrityOk'], true, reason: '备份文件必须能通过完整性检查');
    expect(v['matchLive'], true, reason: '备份行数必须和线上一致');
    expect(v['rows']['member'], greaterThan(0));
    expect(d['file'], contains('studio-'));
    expect(d['sizeBytes'], greaterThan(0));
  });

  test('备份后能查到上次备份时间', () async {
    await post('/api/v1/admin/backup');
    final d = body(await (await get('/api/v1/admin/backup')).readAsString())['data'];
    expect(d['lastBackupAt'], isNotNull);
    expect(d['count'], greaterThan(0));
    expect((d['recent'] as List).isNotEmpty, true);
  });

  test('备份动作写进审计日志', () async {
    await post('/api/v1/admin/backup');
    final d = body(await (await get('/api/v1/admin/audit')).readAsString())['data'];
    final actions = (d['items'] as List).map((x) => x['action']).toList();
    expect(actions, contains('backup.create'));
  });

  test('未登录不能备份', () async {
    final r = await post('/api/v1/admin/backup', const {}, false);
    expect(r.statusCode, 401);
  });

  test('其他写操作也自动进审计', () async {
    await post('/api/v1/admin/config', {'photoPriceCents': '8000'});
    await post('/api/v1/members', {'name': '李四', 'phone': '13900000002'});
    final d = body(await (await get('/api/v1/admin/audit')).readAsString())['data'];
    final actions = (d['items'] as List).map((x) => x['action']).toList();
    expect(actions, contains('config.update'));
    expect(actions, contains('member.create'));

    // 新建会员的审计应该带上真实 id，而不是 '-'
    final row = db.select("SELECT entity_id FROM audit_log WHERE action='member.create'").first;
    expect(row['entity_id'], isNot('-'));
    expect((row['entity_id'] as String).length, greaterThan(8));
  });
}
