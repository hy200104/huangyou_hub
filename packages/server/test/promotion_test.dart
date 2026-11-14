import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 首页充值活动：公开读、后台管、空态由前端兜底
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

  Future<Response> get(String path, {bool auth = false}) => Future.value(
      app(Request('GET', Uri.parse('http://x$path'),
          headers: {if (auth) 'cookie': cookie})));

  Map<String, dynamic> body(String s) => jsonDecode(s) as Map<String, dynamic>;

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final login = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, auth: false);
    cookie = login.headers['set-cookie']!.split(';').first;
  });

  tearDown(() => db.dispose());

  test('没有活动时返回空数组（前端据此显示默认提醒）', () async {
    final r = await get('/api/v1/promotions');
    expect(r.statusCode, 200);
    expect(body(await r.readAsString())['data'], isEmpty);
  });

  test('后台新增活动后，公开接口能看到', () async {
    final created = await post('/api/v1/admin/promotions', {
      'title': '充 2000 得 10 次，再送 1 次',
      'subtitle': '限时到本月底',
      'detail': '适用于所有影棚',
      'badge': '限时',
      'ctaLabel': '查看套餐',
      'ctaLink': '/member',
    });
    expect(created.statusCode, 200);

    final pub = body(await (await get('/api/v1/promotions')).readAsString())['data'] as List;
    expect(pub.length, 1);
    expect(pub[0]['title'], contains('充 2000'));
    expect(pub[0]['badge'], '限时');
  });

  test('标题必填', () async {
    final r = await post('/api/v1/admin/promotions', {'title': '  '});
    expect(r.statusCode, 400);
  });

  test('下架后公开接口不可见，后台仍可见', () async {
    final c = await post('/api/v1/admin/promotions', {'title': '活动A'});
    final id = body(await c.readAsString())['data']['id'] as String;
    await post('/api/v1/admin/promotions/$id/toggle', {});

    expect(body(await (await get('/api/v1/promotions')).readAsString())['data'], isEmpty);
    final adminList = body(await (await get('/api/v1/admin/promotions', auth: true)).readAsString())['data'] as List;
    expect(adminList.length, 1);
    expect(adminList[0]['active'], false);
  });

  test('编辑生效', () async {
    final c = await post('/api/v1/admin/promotions', {'title': '旧标题'});
    final id = body(await c.readAsString())['data']['id'] as String;
    await post('/api/v1/admin/promotions', {'id': id, 'title': '新标题', 'badge': '新客'});
    final pub = body(await (await get('/api/v1/promotions')).readAsString())['data'] as List;
    expect(pub[0]['title'], '新标题');
    expect(pub[0]['badge'], '新客');
  });

  test('排序按 sortNo', () async {
    await post('/api/v1/admin/promotions', {'title': 'B活动', 'sortNo': '9'});
    await post('/api/v1/admin/promotions', {'title': 'A活动', 'sortNo': '1'});
    final pub = body(await (await get('/api/v1/promotions')).readAsString())['data'] as List;
    expect(pub[0]['title'], 'A活动');
    expect(pub[1]['title'], 'B活动');
  });

  test('删除', () async {
    final c = await post('/api/v1/admin/promotions', {'title': '待删'});
    final id = body(await c.readAsString())['data']['id'] as String;
    await post('/api/v1/admin/promotions/$id/delete', {});
    expect(body(await (await get('/api/v1/promotions')).readAsString())['data'], isEmpty);
  });

  test('后台接口未登录 → 401，公开接口不需要登录', () async {
    expect((await get('/api/v1/admin/promotions')).statusCode, 401);
    expect((await post('/api/v1/admin/promotions', {'title': 'x'}, auth: false)).statusCode, 401);
    expect((await get('/api/v1/promotions')).statusCode, 200);
  });
}
