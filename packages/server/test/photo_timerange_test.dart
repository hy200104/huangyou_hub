import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 正片：自定义具体时段（14:00-17:00）+ 角色 + 棚拍
void main() {
  late Database db;
  late Handler app;
  late String ck;

  Map<String, dynamic> B(String s) => jsonDecode(s) as Map<String, dynamic>;
  Future<Response> post(String p, [Map<String, String> f = const {}, bool auth = true]) =>
      Future.value(app(Request('POST', Uri.parse('http://x$p'),
          body: Uri(queryParameters: f).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': ck,
          })));
  Future<Response> get(String p) =>
      Future.value(app(Request('GET', Uri.parse('http://x$p'), headers: {'cookie': ck})));

  String future([int d = 10]) =>
      DateTime.now().add(Duration(days: d)).toIso8601String().substring(0, 10);

  Future<Map<String, dynamic>> create(Map<String, String> extra) async {
    final r = await post('/api/v1/track2/photo-orders', {
      'customerName': '甲', 'phone': '13800000001', 'wechat': '12345',
      'theme': '明日香', 'date': future(), 'startTime': '14:00', 'endTime': '17:00',
      ...extra,
    }, false);
    return B(await r.readAsString());
  }

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    final l = await post('/login', {'password': 'shop2025', 'password2': 'shop2025'}, false);
    ck = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  test('按时段计价：14:00-17:00 = 3 小时 × ¥80 = ¥240', () async {
    final d = await create({});
    expect(d['ok'], true, reason: '$d');
    expect(d['data']['hours'], 3);
    expect(d['data']['amountCents'], 24000);
    expect(d['data']['startTime'], '14:00');
    expect(d['data']['endTime'], '17:00');
  });

  test('支持半小时：14:00-15:30 = 1.5 小时', () async {
    final d = await create({'startTime': '14:00', 'endTime': '15:30'});
    expect(d['ok'], true, reason: '$d');
    expect(d['data']['hours'], 1.5);
    expect(d['data']['amountCents'], 12000);
  });

  test('结束时间早于开始时间被拒', () async {
    final d = await create({'startTime': '17:00', 'endTime': '14:00'});
    expect(d['ok'], false);
    expect(d['error']['code'], 'bad_time');
  });

  test('时长不足 30 分钟被拒', () async {
    final d = await create({'startTime': '14:00', 'endTime': '14:15'});
    expect(d['ok'], false);
    expect(d['error']['code'], 'bad_time');
  });

  test('时长超过 12 小时被拒', () async {
    final d = await create({'startTime': '09:00', 'endTime': '22:00'});
    expect(d['ok'], false);
    expect(d['error']['code'], 'bad_time');
  });

  test('时段归类仍按开始时间推导（老报表兼容）', () async {
    expect((await create({'startTime': '09:00', 'endTime': '11:00'}))['data']['period'], 'morning');
    expect((await create({'startTime': '14:00', 'endTime': '16:00'}))['data']['period'], 'afternoon');
    expect((await create({'startTime': '18:30', 'endTime': '20:30'}))['data']['period'], 'evening');
  });

  test('数据落库并能在列表里看到时段', () async {
    await create({'startTime': '10:00', 'endTime': '12:30'});
    final d = B(await (await get('/api/v1/track2/photo-orders')).readAsString())['data'];
    final it = (d['items'] as List).first;
    expect(it['startTime'], '10:00');
    expect(it['endTime'], '12:30');
    expect(it['hours'], 2.5, reason: '10:00-12:30 是 2.5 小时');
    expect(it['theme'], '明日香', reason: '角色存在 theme 字段');
  });

  test('角色为空被拒', () async {
    final d = await create({'theme': ''});
    expect(d['ok'], false);
    expect(d['error']['code'], 'bad_theme');
  });

  test('棚拍（scene=indoor）能正常下单', () async {
    final d = await create({'scene': 'indoor'});
    expect(d['ok'], true, reason: '$d');
    final row = db.select("SELECT scene FROM photo_order ORDER BY created_at DESC LIMIT 1").first;
    expect(row['scene'], 'indoor');
  });

  test('老接口兼容：只传 hours 也能下单', () async {
    final r = await post('/api/v1/track2/photo-orders', {
      'customerName': '乙', 'phone': '13800000002', 'wechat': '9', 'theme': '刻晴',
      'date': future(), 'hours': '2',
    }, false);
    final d = B(await r.readAsString());
    expect(d['ok'], true, reason: '$d');
    expect(d['data']['amountCents'], 16000);
  });
}
