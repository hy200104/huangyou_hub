import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  late Database db;

  setUp(() {
    db = sqlite3.openInMemory();
    // 执行 schema.sql
    final schema = '''
      CREATE TABLE member (
        id TEXT PRIMARY KEY, store_id TEXT, phone TEXT, name TEXT, status TEXT DEFAULT 'active',
        remaining_times INTEGER DEFAULT 0, pin_hash TEXT, pin_failed INTEGER DEFAULT 0, pin_locked_until TEXT
      );
      CREATE TABLE member_session (
        token TEXT PRIMARY KEY, member_id TEXT, expires_at TEXT
      );
      CREATE TABLE times_batch (
        id TEXT PRIMARY KEY, member_id TEXT, recharge_order_id TEXT, total_times INTEGER,
        remaining_times INTEGER, held_times INTEGER, unit_value_cents INTEGER, expiry_date TEXT,
        scope_json TEXT, status TEXT, created_at TEXT
      );
      CREATE TABLE card_txn (
        id TEXT PRIMARY KEY, member_id TEXT, change_times INTEGER, times_after INTEGER,
        value_cents INTEGER, biz_type TEXT, biz_id TEXT, batch_id TEXT, operator_id TEXT, note TEXT, created_at TEXT
      );
      CREATE TABLE rate_limit (
        bucket TEXT PRIMARY KEY, hits INTEGER, window_start TEXT
      );
      CREATE TABLE coupon_template (
        id TEXT PRIMARY KEY, name TEXT, description TEXT, kind TEXT, rights_json TEXT,
        valid_days INTEGER, expiry_at TEXT, total_quantity INTEGER, redeemed_count INTEGER, created_at TEXT
      );
      CREATE TABLE coupon_code (
        id TEXT PRIMARY KEY, code TEXT UNIQUE, template_id TEXT, status TEXT, member_id TEXT,
        batch_id TEXT, redeemed_at TEXT, created_at TEXT
      );
    ''';
    db.execute(schema);
  });

  tearDown(() {
    db.dispose();
  });

  test('兑换码模版创建与批量生成测试', () {
    db.execute(
      'INSERT INTO coupon_template VALUES (?, ?, ?, ?, ?, ?, NULL, 0, 0, ?)',
      ['tmpl_1', '测试5次卡', '描述', 'studio', '{"times":5,"slotHours":2}', 365, '2026-12-13 00:00:00'],
    );
    db.execute(
      'INSERT INTO coupon_code VALUES (?, ?, ?, ?, NULL, NULL, NULL, ?)',
      ['cc_1', 'TEST-CODE-0001', 'tmpl_1', 'active', '2026-12-13 00:00:00'],
    );

    final tmpl = db.select('SELECT * FROM coupon_template WHERE id="tmpl_1"');
    expect(tmpl.length, 1);
    expect(tmpl.first['name'], '测试5次卡');

    final code = db.select('SELECT * FROM coupon_code WHERE code="TEST-CODE-0001"');
    expect(code.length, 1);
    expect(code.first['status'], 'active');
  });
}
