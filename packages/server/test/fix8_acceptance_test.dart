import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 8 项修复的验收测试（需求 2/3/4/6/7/8；需求 1 见 human_gate_test）
void main() {
  late Database db;
  late Handler app;
  late String ck;

  Map<String, dynamic> B(String s) => jsonDecode(s) as Map<String, dynamic>;
  Future<Response> post(String p, Map<String, String> f,
          {bool auth = false, String? ua}) =>
      Future.value(app(Request('POST', Uri.parse('http://x$p'),
          body: Uri(queryParameters: f).query,
          headers: {
            'content-type': 'application/x-www-form-urlencoded',
            if (auth) 'cookie': ck,
            if (ua != null) 'user-agent': ua,
          })));
  Future<Response> get(String p, {bool auth = false}) => Future.value(app(Request(
      'GET', Uri.parse('http://x$p'), headers: {if (auth) 'cookie': ck})));

  setUp(() async {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => DateTime(2025, 3, 1, 10));
    db.execute(
      "INSERT INTO show_event (id, store_id, name, event_date, end_date, open, "
      "price_per_shot_cents, created_at) VALUES ('ev','store-1','展','2027-01-01','2027-01-02',1,2000,"
      "'2025-03-01 10:00:00')",
    );
    for (final r in [('s1', '2027-01-01', '9:30'), ('s2', '2027-01-02', '14:00')]) {
      db.execute(
        'INSERT INTO show_slot (id, event_id, slot_date, time_range, total, left_count, sort_no) '
        'VALUES (?,?,?,?,5,5,1)',
        [r.$1, 'ev', r.$2, r.$3],
      );
    }
    // 首次初始化设密码，再挂白名单账号，走 /api/v1/login（会写登录审计）
    await post('/login', {'password': 'shop2025', 'password2': 'shop2025'});
    db.execute("UPDATE staff SET login_name='t-admin' WHERE role='owner'");
    final l = await post('/api/v1/login',
        {'loginName': 't-admin', 'password': 'shop2025'});
    ck = l.headers['set-cookie']!.split(';').first;
  });
  tearDown(() => db.dispose());

  String itemsJson(List<Map<String, dynamic>> v) => jsonEncode(v);

  test('需求2/3：多天各自角色必填，缺一天即拒绝', () async {
    final r = await post('/api/v1/track2/event-orders', {
      'customerName': '甲', 'phone': '13800000001', 'cosName': 'CN',
      'items': itemsJson([
        {'slotId': 's1', 'series': '雷神', 'shots': 2},
        {'slotId': 's2', 'shots': 2},
      ]),
    });
    expect(r.statusCode, 400);
    expect(B(await r.readAsString())['error']['code'], 'bad_series');

    final r2 = await post('/api/v1/track2/event-orders', {
      'customerName': '甲', 'phone': '13800000001', 'cosName': 'CN',
      'items': itemsJson([
        {'slotId': 's1', 'series': '   ', 'shots': 2},
      ]),
    });
    expect(r2.statusCode, 400, reason: '纯空格也算未填写');
  });

  test('需求2：每天的角色分别落库，后台可见', () async {
    final r = await post('/api/v1/track2/event-orders', {
      'customerName': '甲', 'phone': '13800000002', 'cosName': 'CN',
      'items': itemsJson([
        {'slotId': 's1', 'series': '雷神', 'shots': 2},
        {'slotId': 's2', 'series': '钟离', 'shots': 3},
      ]),
    });
    expect(r.statusCode, 200, reason: await r.readAsString());
    final rows = db.select(
      'SELECT slot_date, series FROM event_order_item ORDER BY slot_date',
    );
    expect(rows.map((x) => x['series']).toList(), ['雷神', '钟离']);

    final list = B(await (await get('/api/v1/track2/event-orders', auth: true)).readAsString());
    final sum = (list['data']['items'] as List).first['slotSummary'] as String;
    expect(sum.contains('雷神'), true);
    expect(sum.contains('钟离'), true);
  });

  test('需求4：张数默认 4，且必须是 1-99 的整数', () async {
    // 未传张数 → 默认 4
    final ok = await post('/api/v1/track2/event-orders', {
      'customerName': '乙', 'phone': '13800000003', 'cosName': 'CN',
      'items': itemsJson([{'slotId': 's1', 'series': '雷神'}]),
    });
    final okRaw = await ok.readAsString();
    expect(ok.statusCode, 200, reason: okRaw);
    expect(B(okRaw)['data']['shots'], 4, reason: '未填张数时默认 4');

    for (final bad in ['0', '100', '-1', '4.5', 'abc']) {
      final r = await post('/api/v1/track2/event-orders', {
        'customerName': '乙', 'phone': '13800000004', 'cosName': 'CN',
        'items': itemsJson([{'slotId': 's1', 'series': '雷神', 'shots': bad}]),
      });
      expect(r.statusCode, 400, reason: '张数 $bad 应被拒绝');
      expect(B(await r.readAsString())['error']['code'], 'bad_shots');
    }
  });

  test('需求6：登录日志记录设备名/系统/机型，解析不出为「未知」', () async {
    await post('/api/v1/login', {'loginName': 't-admin', 'password': 'shop2025'},
        ua: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_2 like Mac OS X) '
            'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.2 Mobile/15E148 Safari/604.1');
    await post('/api/v1/login', {'loginName': 't-admin', 'password': 'wrong-pass'},
        ua: 'curl/8.4.0');

    final rows = db.select(
      "SELECT device_name, os_name, device_model FROM audit_log "
      "WHERE action='auth.login' ORDER BY created_at DESC LIMIT 2",
    );
    final ios = rows.firstWhere((r) => '${r['os_name']}'.startsWith('iOS'));
    expect(ios['device_name'], isNotEmpty);
    expect(ios['device_model'], 'iPhone');
    expect(rows.every((r) => '${r['device_name']}'.isNotEmpty), true);

    final list = B(await (await get('/api/v1/admin/audit', auth: true)).readAsString());
    final first = (list['data']['items'] as List).first as Map;
    expect(first['deviceName'], isNotEmpty);
    expect(first['osName'], isNotEmpty);
    expect(first['deviceModel'], isNotEmpty);
  });

  test('需求7：操作日志对象/详情为中文，不含 JSON 或英文字段名', () async {
    await post('/api/v1/track2/event-orders', {
      'customerName': '丙', 'phone': '13800000005', 'cosName': 'CN',
      'items': itemsJson([{'slotId': 's1', 'series': '雷神', 'shots': 1}]),
    });
    final list = B(await (await get('/api/v1/admin/audit', auth: true)).readAsString());
    final items = (list['data']['items'] as List).cast<Map>();
    expect(items, isNotEmpty);
    for (final r in items) {
      final obj = '${r['objectLabel']}';
      final det = '${r['detailText']}';
      expect(obj.contains('{'), false, reason: '对象不得是 JSON：$obj');
      expect(det.contains('{'), false, reason: '详情不得是 JSON：$det');
      expect(RegExp(r'[a-z]+_[a-z]+').hasMatch(det), false,
          reason: '详情不得出现数据库字段名：$det');
      expect(RegExp(r'[\u4e00-\u9fa5]').hasMatch(obj), true);
      expect(RegExp(r'[\u4e00-\u9fa5]').hasMatch(det), true);
    }
  });

  test('需求8：会员注册通道按入口写入并在后台显示', () async {
    // 场照下单 → track2
    await post('/api/v1/track2/event-orders', {
      'customerName': '丁', 'phone': '13800000006', 'cosName': 'CN',
      'items': itemsJson([{'slotId': 's1', 'series': '雷神', 'shots': 1}]),
    });
    final m1 = db.select("SELECT source FROM member WHERE phone='13800000006'").first;
    expect(m1['source'], 'track2');

    final list = B(await (await get('/api/v1/members', auth: true)).readAsString());
    final row = (list['data']['items'] as List)
        .cast<Map>()
        .firstWhere((r) => r['phone'] == '13800000006');
    expect(row['sourceLabel'], '场照/正片');

    // 未知来源的旧会员显示「未知」
    db.execute(
      "INSERT INTO member (id, store_id, name, phone, note, status, pin_hash, pin_plain, "
      "created_at, updated_at) VALUES ('m-old','store-1','老会员','13900000000','',"
      "'normal','x','1234','2025-01-01 10:00:00','2025-01-01 10:00:00')",
    );
    final list2 = B(await (await get('/api/v1/members', auth: true)).readAsString());
    final old = (list2['data']['items'] as List)
        .cast<Map>()
        .firstWhere((r) => r['phone'] == '13900000000');
    expect(old['sourceLabel'], '未知');
  });
}
