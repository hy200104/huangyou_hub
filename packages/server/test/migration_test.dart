import 'package:sqlite3/sqlite3.dart';
import 'package:studio_server/studio_server.dart';
import 'package:test/test.dart';

/// 迁移只跑一次：不能把用户删掉的业务数据又插回来
void main() {
  late Database db;

  setUp(() => db = openStudioDb(docsDir: '../../docs'));
  tearDown(() => db.dispose());

  test('迁移有台账，文件只执行一次', () {
    final names = db
        .select('SELECT name FROM schema_migration ORDER BY name')
        .map((r) => r['name'])
        .toList();
    expect(names, isNotEmpty);
    expect(names, contains('002_track2.sql'));
  });

  test('迁移文件里没有任何示例业务数据', () {
    // 展会/摄影师/套餐之类的示例数据一旦写进迁移，
    // 用户删掉后重启服务又会被插回来
    final events = db.select('SELECT COUNT(*) AS c FROM show_event').first['c'];
    expect(events, 0, reason: '新库不该自带展会');
    final slots = db.select('SELECT COUNT(*) AS c FROM show_slot').first['c'];
    expect(slots, 0, reason: '新库不该自带时段');
  });

  test('退役表被删掉后，再次打开数据库不会崩', () {
    // 老库里 photographer 表会被迁移创建，然后被退役步骤删掉；
    // 迁移加了台账后不再重跑，启动时补列逻辑必须容忍表不存在
    expect(db.select("SELECT name FROM sqlite_master WHERE type='table' AND name='photographer'").isEmpty, true);
    db.dispose();
    db = openStudioDb(docsDir: '../../docs');   // 不应抛异常
    expect(db.select('SELECT COUNT(*) AS c FROM studio').first['c'], greaterThan(0));
  });

  test('用户删掉展会，重开数据库不会复活', () {
    db.execute(
      "INSERT INTO show_event (id, store_id, name, event_date, open, created_at) "
      "VALUES ('my-ev','store-1','我的展会','2026-08-01',1,'2025-01-01 00:00:00')",
    );
    db.execute("DELETE FROM show_event WHERE id='my-ev'");

    // 重新打开（模拟重启服务）：迁移不会再跑，展会保持删除状态
    db.dispose();
    db = openStudioDb(docsDir: '../../docs');
    expect(db.select("SELECT COUNT(*) AS c FROM show_event WHERE id='my-ev'").first['c'], 0);
  });
}

// 追加：迁移不再重跑后，退役表缺失不能把服务启动搞崩
