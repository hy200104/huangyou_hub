import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// HTTP 层测试：直接调用 handler，不起端口。
void main() {
  late Database db;
  late Handler app;
  final now = DateTime(2025, 3, 1, 10);

  setUp(() {
    db = openStudioDb(docsDir: '../../docs');
    app = buildApp(db: db, clock: () => now, authEnabled: false);
  });

  tearDown(() => db.dispose());

  Future<Response> get(String path) =>
      Future.value(app(Request('GET', Uri.parse('http://x$path'))));

  Future<Response> post(String path, Map<String, String> form) => Future.value(
        app(Request('POST', Uri.parse('http://x$path'),
            body: Uri(queryParameters: form).query,
            headers: {'content-type': 'application/x-www-form-urlencoded'})),
      );

  test('首页可访问，显示三张报表口径', () async {
    final r = await get('/');
    expect(r.statusCode, 200);
    final html = await r.readAsString();
    expect(html, contains('今日收款'));
    expect(html, contains('今日营业收入'));
    expect(html, contains('储值负债'));
  });

  test('建档 → 充值 → 会员卡显示 10 次', () async {
    final create = await post('/members', {'name': '张三', 'phone': '13800000001'});
    expect(create.statusCode, 303);
    final memberId = create.headers['location']!.split('/').last;

    final recharge = await post('/member/$memberId/recharge', {
      'planId': 'plan-normal',
      'channel': 'wechat',
      'months': '12',
    });
    expect(recharge.statusCode, 303);

    final page = await get('/member/$memberId');
    final html = await page.readAsString();
    expect(html, contains('10 次'));
    expect(html, contains('2026-03-01'), reason: '到期日应为一年后');
    expect(html, contains('2,000.00'));
  });

  test('未做 URL 编码的中文表单也能解析（curl/脚本场景）', () async {
    final r = await post('/members', {'name': '王小明', 'phone': '13900002222'});
    expect(r.statusCode, 303);
    expect(db.select("SELECT COUNT(*) AS c FROM member WHERE name='王小明'").first['c'], 1);
  });

  test('手机号重复建档会被拒绝', () async {
    await post('/members', {'name': '张三', 'phone': '13800000001'});
    final dup = await post('/members', {'name': '李四', 'phone': '13800000001'});
    expect(dup.statusCode, 303);
    expect(dup.headers['location'], contains('err='));
  });

  test('完整链路：预约 → 收定金 → 核销 → 日结数字对得上', () async {
    // 建档 + 充值
    final m = await post('/members', {'name': '张三', 'phone': '13800000001'});
    final memberId = m.headers['location']!.split('/').last;
    await post('/member/$memberId/recharge', {'planId': 'plan-normal', 'channel': 'wechat'});

    // 预约
    final b = await post('/bookings', {
      'date': '2025-03-05',
      'start': '14:00',
      'hours': '2',
      'studioId': 'studio-a',
      'mode': 'deposit_balance',
      'deposit': '50',
      'customerName': '张三',
      'memberId': memberId,
    });
    expect(b.statusCode, 303);
    final bookingId = db.select('SELECT id FROM booking').first['id'] as String;

    // 收定金
    final d = await post('/booking/$bookingId/deposit', {'amount': '50', 'channel': 'wechat'});
    expect(d.statusCode, 303);

    // 核销页可打开
    final settlePage = await get('/booking/$bookingId/settle');
    expect(settlePage.statusCode, 200);
    expect(await settlePage.readAsString(), contains('核销'));

    // 核销：抵扣定金 50 + 现金 100（影棚每档 150）
    final s = await post('/settle', {
      'bookingId': bookingId,
      'depositApplied': '50',
      'times': '0',
      'cash': '100',
      'channel': 'cash',
    });
    expect(s.statusCode, 303);
    expect(s.headers['location'], contains('ok='));

    // 会员卡次卡未动（现金核销不扣次数）
    final card = await get('/member/$memberId');
    expect(await card.readAsString(), contains('10 次'));

    // 日结：现金流 2000（充值）+ 50（定金）+ 100（尾款）= 2,150；营业收入 150
    final close = await get('/day-close?date=2025-03-01');
    final html = await close.readAsString();
    expect(html, contains('2,150.00'));
    expect(html, contains('150.00'));
  });

  test('核销金额对不上时给中文错误提示，不落库', () async {
    final m = await post('/members', {'name': '张三', 'phone': '13800000001'});
    final memberId = m.headers['location']!.split('/').last;
    await post('/bookings', {
      'date': '2025-03-05',
      'start': '14:00',
      'hours': '2',
      'studioId': 'studio-a',
      'mode': 'full',
      'deposit': '0',
      'customerName': '张三',
      'memberId': memberId,
    });
    final bookingId = db.select('SELECT id FROM booking').first['id'] as String;

    final s = await post('/settle', {
      'bookingId': bookingId,
      'depositApplied': '0',
      'times': '0',
      'cash': '149',
      'channel': 'cash',
    });
    expect(s.statusCode, 303);
    expect(s.headers['location'], contains('err='));
    expect(Uri.decodeComponent(s.headers['location']!), contains('还差 1.00 元'));
    expect(db.select('SELECT COUNT(*) AS c FROM settlement').first['c'], 0);
  });
}
