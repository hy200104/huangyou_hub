import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:studio_data_local/studio_data_local.dart';

import '../modules/pay/pay_module.dart' show ensurePayTables;

/// 打开数据库；空库自动建表 + 灌初始数据。
///
/// [docsDir] 指向仓库里的 docs/ 目录（含 schema.sql 与 seed.sql）。
/// 打包分发时把它放在可执行文件旁边即可。
Database openStudioDb({String? path, String? docsDir}) {
  final docs = docsDir ?? Platform.environment['STUDIO_DOCS_DIR'] ?? '../../docs';
  ensureSqliteLoaded();

  final db = (path == null) ? sqlite3.openInMemory() : sqlite3.open(path);
  db.execute('PRAGMA foreign_keys = ON');

  // 性能与并发：WAL 让「读」不挡「写」，忙等不再立刻报 database is locked
  if (path != null) {
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA synchronous = NORMAL');
    db.execute('PRAGMA cache_size = -8000'); // 8MB 页缓存
    db.execute('PRAGMA busy_timeout = 5000');
    db.execute('PRAGMA temp_store = MEMORY');
  }

  final hasStore = db
      .select("SELECT name FROM sqlite_master WHERE type='table' AND name='store'")
      .isNotEmpty;

  if (!hasStore) {
    final schemaFile = File('$docs/schema.sql');
    if (!schemaFile.existsSync()) {
      throw StateError('找不到 $docs/schema.sql，请设置 STUDIO_DOCS_DIR 环境变量');
    }
    db.execute(schemaFile.readAsStringSync());
  }

  final seeded = db.select('SELECT 1 FROM store LIMIT 1').isNotEmpty;
  if (!seeded) {
    final seedFile = File('$docs/seed.sql');
    if (seedFile.existsSync()) {
      db.execute(seedFile.readAsStringSync());
    }
  }

  // 迁移放在 seed 之后：迁移里的示例数据引用了 store(id)，
  // 顺序颠倒会因外键失败而被静默跳过（曾经踩过）。
  // 老库升级用。文件必须幂等（IF NOT EXISTS），每次启动都跑一遍。
  // 迁移台账：同一个文件只执行一次。
  // 之前每次启动都重跑，迁移里的示例数据（展会等）会把用户删掉的东西插回来。
  db.execute(
    'CREATE TABLE IF NOT EXISTS schema_migration ('
    'name TEXT PRIMARY KEY, applied_at TEXT NOT NULL)',
  );
  final migrationDir = Directory('$docs/migrations');
  if (migrationDir.existsSync()) {
    final files = migrationDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.sql'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      final name = f.uri.pathSegments.last;
      final done = db.select(
        'SELECT 1 FROM schema_migration WHERE name=?', [name],
      ).isNotEmpty;
      if (done) continue;
      try {
        db.execute(f.readAsStringSync());
        db.execute(
          'INSERT OR IGNORE INTO schema_migration (name, applied_at) VALUES (?,?)',
          [name, DateTime.now().toIso8601String()],
        );
      } catch (e) {
        stderr.writeln('[迁移失败] ${f.path}: $e');
      }
    }
  }


  // ALTER TABLE 在 SQLite 里没有 IF NOT EXISTS，用 PRAGMA 判断后再加，保证幂等。
  // 必须放在迁移之后：这些表是迁移建出来的。
  _ensureColumn(db, 'member', 'pin_hash', 'TEXT');
  _ensureColumn(db, 'member', 'pin_failed', 'INTEGER NOT NULL DEFAULT 0');
  _ensureColumn(db, 'member', 'pin_locked_until', 'TEXT');
  // 摄影套餐移除后，价格落在摄影师身上：先从历史套餐取最低价回填，
  // 再把 photo_package 表整体退役（含重建 photo_order 去掉外键）。
  // 场照按「每张单价 × 张数」计价，单价挂在展会上
  _ensureColumn(db, 'show_event', 'price_per_shot_cents', 'INTEGER NOT NULL DEFAULT 2000');
  // 影棚的展示信息（风格、面积、简介、封面配色）
  _ensureColumn(db, 'studio', 'styles', "TEXT NOT NULL DEFAULT ''");
  _ensureColumn(db, 'studio', 'area_sqm', 'INTEGER NOT NULL DEFAULT 100');
  _ensureColumn(db, 'studio', 'description', "TEXT NOT NULL DEFAULT ''");
  _ensureColumn(db, 'studio', 'cover_from', "TEXT NOT NULL DEFAULT '#2A2F3A'");
  _ensureColumn(db, 'studio', 'cover_to', "TEXT NOT NULL DEFAULT '#12151C'");
  // 封面图（磁盘相对路径，如 studio/studio-a-1712345.jpg）
  _ensureColumn(db, 'studio', 'cover_image', 'TEXT');
  // 影棚自己的每小时价（0 表示回落到服务项目的 per_hour 价）
  _ensureColumn(db, 'studio', 'price_per_hour_cents', 'INTEGER NOT NULL DEFAULT 0');

  // 展会可以跨天举办：event_date 是开始日，end_date 是结束日
  _ensureColumn(db, 'show_event', 'end_date', 'TEXT');
  db.execute('UPDATE show_event SET end_date = event_date WHERE end_date IS NULL');
  _retirePhotoPackages(db);
  _retirePhotographers(db);
  _retireServiceItems(db);
  // 充值单支持「待确认」：确认到账前还没有会员
  _ensureColumn(db, 'recharge_order', 'phone', 'TEXT');
  _ensureColumn(db, 'recharge_order', 'contact_name', 'TEXT');
  _ensureColumn(db, 'recharge_order', 'confirm_code', 'TEXT');
  _ensureColumn(db, 'recharge_order', 'paid_at', 'TEXT');
  _ensureColumn(db, 'recharge_order', 'confirmed_by', 'TEXT');
  _relaxRechargeMember(db);
  _ensureColumn(db, 'member', 'pin_plain', 'TEXT');
  // 后台白名单登录：账号 + 密码
  _ensureColumn(db, 'staff', 'login_name', 'TEXT');
  // 店员登录失败计数与锁定（连续 5 次错锁 15 分钟）
  _ensureColumn(db, 'staff', 'failed_count', 'INTEGER NOT NULL DEFAULT 0');
  _ensureColumn(db, 'staff', 'locked_until', 'TEXT');
  // 正片按小时计价
  _ensureColumn(db, 'photo_order', 'hours', 'INTEGER NOT NULL DEFAULT 2');
  _ensureColumn(db, 'event_order', 'is_mutual', 'INTEGER NOT NULL DEFAULT 0');
  // 正片/场照：下单只是「待确认」，店家确认收款后才写收款流水
  _ensureColumn(db, 'photo_order', 'paid_at', 'TEXT');
  _ensureColumn(db, 'photo_order', 'pay_channel', 'TEXT');
  _ensureColumn(db, 'event_order', 'paid_at', 'TEXT');
  _ensureColumn(db, 'event_order', 'pay_channel', 'TEXT');
  // 顾客点了「我已完成付款」的时间（顾客端只能声明，最终由店家确认收款）
  _ensureColumn(db, 'event_order', 'paid_notified_at', 'TEXT');
  _ensureColumn(db, 'photo_order', 'paid_notified_at', 'TEXT');
  // 正片改成自定义具体时段：14:00-17:00
  _ensureColumn(db, 'photo_order', 'start_time', 'TEXT');
  _ensureColumn(db, 'photo_order', 'end_time', 'TEXT');
  _relaxTrack2Channel(db);
  ensurePayTables(db);
  // 钱到了但单据不认（比如订单已取消）：记下来等退款
  _ensureColumn(db, 'pay_intent', 'anomaly', 'TEXT');
  // 影棚预约的支付方式：在线支付 / 会员卡
  _ensureColumn(db, 'booking', 'pay_method', "TEXT NOT NULL DEFAULT 'online'");
  _dropServiceItemFk(db);
  // 次数冻结（A 方案：下单预占、取消释放、核销转消耗）
  _ensureColumn(db, 'times_batch', 'held_times', 'INTEGER NOT NULL DEFAULT 0');
  _ensureColumn(db, 'booking', 'times_held', 'INTEGER NOT NULL DEFAULT 0');
  _ensureTimesHold(db);
  _ensureIndexes(db);

  return db;
}

/// 一次性退役摄影套餐：
///  1. 用历史套餐最低价回填 photographer.price_cents
///  2. 重建 photo_order，去掉 package_id / package_name 及指向 photo_package 的外键
///  3. DROP photo_package
///
/// 必须重建表：SQLite 不能单独删除外键，留着外键而父表不存在，
/// 以后插入订单会报 "no such table: main.photo_package"。
/// 以 photo_package 是否存在作为幂等开关，跑过一次就不会再跑。
void _retirePhotoPackages(Database db) {
  final exists = db
      .select("SELECT name FROM sqlite_master WHERE type='table' AND name='photo_package'");
  if (exists.isEmpty) return;

  // 摄影师已经退役过（photo_order 里没有 photographer_id），直接删套餐表即可
  final hasPhotographerCol = db
      .select("SELECT name FROM pragma_table_info('photo_order')")
      .any((c) => c['name'] == 'photographer_id');
  if (!hasPhotographerCol) {
    db.execute('DROP TABLE IF EXISTS photo_package');
    return;
  }

  db.execute('PRAGMA foreign_keys = OFF');
  db.execute('BEGIN IMMEDIATE');
  try {
    db.execute('''
      UPDATE photographer
         SET price_cents = COALESCE(
               (SELECT MIN(p.price_cents) FROM photo_package p
                 WHERE p.photographer_id = photographer.id), price_cents, 0)
       WHERE price_cents = 0
    ''');

    db.execute('''
      CREATE TABLE photo_order_new (
          id             TEXT PRIMARY KEY,
          order_no       TEXT NOT NULL UNIQUE,
          store_id       TEXT NOT NULL REFERENCES store(id),
          photographer_id TEXT NOT NULL REFERENCES photographer(id),
          customer_name  TEXT NOT NULL,
          phone          TEXT NOT NULL,
          wechat         TEXT,
          theme          TEXT,
          scene          TEXT CHECK (scene IN ('indoor','outdoor','both')),
          shoot_date     TEXT,
          period         TEXT CHECK (period IN ('morning','afternoon','evening')),
          costume        TEXT,
          reference_url  TEXT,
          amount_cents   INTEGER NOT NULL,
          status         TEXT NOT NULL DEFAULT 'pending'
                         CHECK (status IN ('pending','scheduled','completed','cancelled')),
          admin_remark   TEXT,
          created_at     TEXT NOT NULL,
          updated_at     TEXT NOT NULL
      )
    ''');
    db.execute('''
      INSERT INTO photo_order_new
        (id, order_no, store_id, photographer_id, customer_name, phone, wechat, theme,
         scene, shoot_date, period, costume, reference_url, amount_cents, status,
         admin_remark, created_at, updated_at)
      SELECT id, order_no, store_id, photographer_id, customer_name, phone, wechat, theme,
             scene, shoot_date, period, costume, reference_url, amount_cents, status,
             admin_remark, created_at, updated_at
        FROM photo_order
    ''');
    db.execute('DROP TABLE photo_order');
    db.execute('ALTER TABLE photo_order_new RENAME TO photo_order');
    db.execute('CREATE INDEX IF NOT EXISTS idx_photo_order ON photo_order(store_id, status, created_at)');
    db.execute('DROP TABLE IF EXISTS photo_package');
    db.execute('COMMIT');
  } catch (e) {
    db.execute('ROLLBACK');
    stderr.writeln('[退役摄影套餐失败] $e');
  } finally {
    db.execute('PRAGMA foreign_keys = ON');
  }
}

/// 一次性退役摄影师：正片预约改为选「服务项目」，不再挑摄影师。
///  1. 重建 photo_order，去掉 photographer_id 与 package 字段，改挂 service_item_id
///  2. DROP photographer
void _retirePhotographers(Database db) {
  final hasCol = db
      .select("SELECT name FROM pragma_table_info('photo_order')")
      .any((c) => c['name'] == 'photographer_id');
  final hasTable = db
      .select("SELECT name FROM sqlite_master WHERE type='table' AND name='photographer'")
      .isNotEmpty;
  if (!hasCol && !hasTable) return;

  db.execute('PRAGMA foreign_keys = OFF');
  db.execute('BEGIN IMMEDIATE');
  try {
    if (hasCol) {
      db.execute('''
        CREATE TABLE photo_order_new (
            id             TEXT PRIMARY KEY,
            order_no       TEXT NOT NULL UNIQUE,
            store_id       TEXT NOT NULL REFERENCES store(id),
            service_name   TEXT NOT NULL DEFAULT '',
            customer_name  TEXT NOT NULL,
            phone          TEXT NOT NULL,
            wechat         TEXT,
            theme          TEXT,
            scene          TEXT CHECK (scene IN ('indoor','outdoor','both')),
            shoot_date     TEXT,
            period         TEXT CHECK (period IN ('morning','afternoon','evening')),
            costume        TEXT,
            reference_url  TEXT,
            amount_cents   INTEGER NOT NULL,
            status         TEXT NOT NULL DEFAULT 'pending'
                           CHECK (status IN ('pending','scheduled','completed','cancelled')),
            admin_remark   TEXT,
            created_at     TEXT NOT NULL,
            updated_at     TEXT NOT NULL
        )
      ''');
      db.execute('''
        INSERT INTO photo_order_new
          (id, order_no, store_id, service_name, customer_name, phone,
           wechat, theme, scene, shoot_date, period, costume, reference_url,
           amount_cents, status, admin_remark, created_at, updated_at)
        SELECT id, order_no, store_id, '', customer_name, phone,
               wechat, theme, scene, shoot_date, period, costume, reference_url,
               amount_cents, status, admin_remark, created_at, updated_at
          FROM photo_order
      ''');
      db.execute('DROP TABLE photo_order');
      db.execute('ALTER TABLE photo_order_new RENAME TO photo_order');
      db.execute(
        'CREATE INDEX IF NOT EXISTS idx_photo_order ON photo_order(store_id, status, created_at)',
      );
    }
    db.execute('DROP TABLE IF EXISTS photographer');
    db.execute('COMMIT');
  } catch (e) {
    db.execute('ROLLBACK');
    stderr.writeln('[退役摄影师失败] $e');
  } finally {
    db.execute('PRAGMA foreign_keys = ON');
  }
}

/// 一次性退役服务项目：定价改由「影棚每档价 + 正片配置价」承担。
void _retireServiceItems(Database db) {
  final hasTable = db
      .select("SELECT name FROM sqlite_master WHERE type='table' AND name='service_item'")
      .isNotEmpty;
  if (!hasTable) return;

  db.execute('PRAGMA foreign_keys = OFF');
  db.execute('BEGIN IMMEDIATE');
  try {
    // 先把所有引用置空，避免悬空外键
    for (final t in ['booking', 'settlement_item', 'customer_intake']) {
      final cols = db.select("SELECT name FROM pragma_table_info('$t')");
      if (cols.any((c) => c['name'] == 'service_item_id')) {
        db.execute('UPDATE $t SET service_item_id = NULL');
      }
    }
    // photo_order 上的外键必须彻底去掉，否则插入会因父表缺失而失败
    final poCols = db.select("SELECT name FROM pragma_table_info('photo_order')");
    if (poCols.any((c) => c['name'] == 'service_item_id')) {
      db.execute('''
        CREATE TABLE photo_order_tmp (
            id             TEXT PRIMARY KEY,
            order_no       TEXT NOT NULL UNIQUE,
            store_id       TEXT NOT NULL REFERENCES store(id),
            service_name   TEXT NOT NULL DEFAULT '',
            customer_name  TEXT NOT NULL,
            phone          TEXT NOT NULL,
            wechat         TEXT,
            theme          TEXT,
            scene          TEXT CHECK (scene IN ('indoor','outdoor','both')),
            shoot_date     TEXT,
            period         TEXT CHECK (period IN ('morning','afternoon','evening')),
            costume        TEXT,
            reference_url  TEXT,
            amount_cents   INTEGER NOT NULL,
            status         TEXT NOT NULL DEFAULT 'pending'
                           CHECK (status IN ('pending','scheduled','completed','cancelled')),
            admin_remark   TEXT,
            created_at     TEXT NOT NULL,
            updated_at     TEXT NOT NULL
        )
      ''');
      db.execute('''
        INSERT INTO photo_order_tmp
        SELECT id, order_no, store_id, service_name, customer_name, phone, wechat, theme,
               scene, shoot_date, period, costume, reference_url, amount_cents, status,
               admin_remark, created_at, updated_at
          FROM photo_order
      ''');
      db.execute('DROP TABLE photo_order');
      db.execute('ALTER TABLE photo_order_tmp RENAME TO photo_order');
      db.execute(
        'CREATE INDEX IF NOT EXISTS idx_photo_order ON photo_order(store_id, status, created_at)',
      );
    }
    db.execute('DROP TABLE service_item');
    db.execute('COMMIT');
  } catch (e) {
    db.execute('ROLLBACK');
    stderr.writeln('[退役服务项目失败] $e');
  } finally {
    db.execute('PRAGMA foreign_keys = ON');
  }
}

/// 充值单要支持「先下单、确认到账才建会员」，member_id 必须可空。
/// SQLite 改不了列约束，只能重建表。
void _relaxRechargeMember(Database db) {
  final cols = db.select("SELECT name, \"notnull\" AS nn FROM pragma_table_info('recharge_order')");
  if (cols.isEmpty) return;
  final memberCol = cols.where((c) => c['name'] == 'member_id');
  if (memberCol.isEmpty || (memberCol.first['nn'] as int? ?? 0) == 0) return;

  db.execute('PRAGMA foreign_keys = OFF');
  db.execute('BEGIN IMMEDIATE');
  try {
    db.execute('''
      CREATE TABLE recharge_order_new (
          id               TEXT PRIMARY KEY,
          order_no         TEXT NOT NULL UNIQUE,
          store_id         TEXT NOT NULL REFERENCES store(id),
          member_id        TEXT REFERENCES member(id),
          plan_id          TEXT REFERENCES recharge_plan(id),
          pay_cents        INTEGER NOT NULL CHECK (pay_cents > 0),
          total_times      INTEGER NOT NULL CHECK (total_times > 0),
          unit_value_cents INTEGER NOT NULL,
          expiry_date      TEXT NOT NULL,
          pay_channel      TEXT NOT NULL CHECK (pay_channel IN
                             ('cash','wechat','alipay','pos','transfer')),
          status           TEXT NOT NULL DEFAULT 'paid'
                           CHECK (status IN ('pending','paid','revoked')),
          phone            TEXT,
          contact_name     TEXT,
          confirm_code     TEXT,
          paid_at          TEXT,
          confirmed_by     TEXT REFERENCES staff(id),
          operator_id      TEXT REFERENCES staff(id),
          remark           TEXT,
          created_at       TEXT NOT NULL,
          revoked_at       TEXT,
          revoked_by       TEXT REFERENCES staff(id),
          revoke_reason    TEXT
      )
    ''');
    db.execute('''
      INSERT INTO recharge_order_new
        (id, order_no, store_id, member_id, plan_id, pay_cents, total_times,
         unit_value_cents, expiry_date, pay_channel, status, phone, contact_name,
         confirm_code, paid_at, confirmed_by, operator_id, remark, created_at,
         revoked_at, revoked_by, revoke_reason)
      SELECT id, order_no, store_id, member_id, plan_id, pay_cents, total_times,
             unit_value_cents, expiry_date, pay_channel, status, phone, contact_name,
             confirm_code, paid_at, confirmed_by, operator_id, remark, created_at,
             revoked_at, revoked_by, revoke_reason
        FROM recharge_order
    ''');
    db.execute('DROP TABLE recharge_order');
    db.execute('ALTER TABLE recharge_order_new RENAME TO recharge_order');
    db.execute('CREATE INDEX IF NOT EXISTS idx_recharge_member ON recharge_order(member_id, created_at)');
    db.execute('COMMIT');
  } catch (e) {
    db.execute('ROLLBACK');
    stderr.writeln('[重建充值单失败] $e');
  } finally {
    db.execute('PRAGMA foreign_keys = ON');
  }
}

/// service_item 已退役，但旧库的 booking / settlement_item 上还留着外键，
/// 插入时会报 "no such table: main.service_item"。重建表去掉外键。
void _dropServiceItemFk(Database db) {
  bool hasCol(String table) => db
      .select("SELECT name FROM pragma_table_info('$table')")
      .any((c) => c['name'] == 'service_item_id');
  bool refsServiceItem(String table) => db
      .select("SELECT * FROM pragma_foreign_key_list('$table')")
      .any((f) => f['table'] == 'service_item');

  final fixBooking = hasCol('booking') && refsServiceItem('booking');
  final fixSettleItem = hasCol('settlement_item') && refsServiceItem('settlement_item');
  if (!fixBooking && !fixSettleItem) return;

  String stripFk(String sql) => sql.replaceAll(
        RegExp(r'\s*REFERENCES\s+service_item\s*\(\s*id\s*\)', caseSensitive: false),
        '',
      );

  // 视图引用了 booking，改表结构时 SQLite 会校验视图，所以先存后删再重建
  final views = db.select(
    "SELECT name, sql FROM sqlite_master WHERE type='view' AND sql IS NOT NULL",
  ).map((v) => MapEntry(v['name'] as String, v['sql'] as String)).toList();

  db.execute('PRAGMA foreign_keys = OFF');
  db.execute('BEGIN IMMEDIATE');
  try {
    for (final v in views) {
      db.execute('DROP VIEW IF EXISTS ${v.key}');
    }

    void rebuild(String table) {
      final row = db
          .select("SELECT sql FROM sqlite_master WHERE type='table' AND name=?", [table])
          .first['sql'] as String;
      final cols = db
          .select("SELECT name FROM pragma_table_info('$table')")
          .map((c) => c['name'] as String)
          .join(', ');
      final tmp = '${table}_rb';
      // 换名建表，避免 RENAME 触发视图/引用重写
      db.execute(stripFk(row).replaceFirst(
        RegExp('CREATE TABLE\\s+' + RegExp.escape(table), caseSensitive: false),
        'CREATE TABLE $tmp',
      ));
      db.execute('INSERT INTO $tmp ($cols) SELECT $cols FROM $table');
      db.execute('DROP TABLE $table');
      db.execute('ALTER TABLE $tmp RENAME TO $table');
    }

    if (fixBooking) rebuild('booking');
    if (fixSettleItem) rebuild('settlement_item');

    for (final v in views) {
      db.execute(v.value);
    }
    db.execute('COMMIT');
  } catch (e) {
    db.execute('ROLLBACK');
    stderr.writeln('[去掉服务项目外键失败] $e');
  } finally {
    db.execute('PRAGMA foreign_keys = ON');
  }
}

/// 次数冻结明细表（老库补建）
void _ensureTimesHold(Database db) {
  db.execute('''
    CREATE TABLE IF NOT EXISTS times_hold (
        id          TEXT PRIMARY KEY,
        store_id    TEXT NOT NULL REFERENCES store(id),
        booking_id  TEXT NOT NULL REFERENCES booking(id),
        member_id   TEXT NOT NULL REFERENCES member(id),
        batch_id    TEXT NOT NULL REFERENCES times_batch(id),
        times       INTEGER NOT NULL CHECK (times > 0),
        status      TEXT NOT NULL DEFAULT 'held'
                    CHECK (status IN ('held','released','consumed')),
        created_at  TEXT NOT NULL,
        closed_at   TEXT
    )
  ''');
  db.execute('CREATE INDEX IF NOT EXISTS idx_hold_booking ON times_hold(booking_id, status)');
  db.execute('CREATE INDEX IF NOT EXISTS idx_hold_batch ON times_hold(batch_id, status)');
}

/// 热查询用到的索引；老库补齐，新库由 schema.sql 建。
void _ensureIndexes(Database db) {
  const idx = [
    // 时段冲突 / 占用查询：按棚 + 时间区间
    'CREATE INDEX IF NOT EXISTS idx_booking_studio_time ON booking(store_id, studio_id, start_at)',
    // 列表页：按状态 + 时间排序
    'CREATE INDEX IF NOT EXISTS idx_booking_status_time ON booking(store_id, status, start_at)',
    // 日结 / 看板：按创建时间取当天
    'CREATE INDEX IF NOT EXISTS idx_booking_created ON booking(store_id, created_at)',
    // 会员的预约（我的预约、删会员前的校验）
    'CREATE INDEX IF NOT EXISTS idx_booking_member ON booking(member_id)',
    // 充值单：后台待确认列表、按手机号查重
    'CREATE INDEX IF NOT EXISTS idx_recharge_status ON recharge_order(store_id, status)',
    'CREATE INDEX IF NOT EXISTS idx_recharge_phone ON recharge_order(phone)',
    // 场照订单
    'CREATE INDEX IF NOT EXISTS idx_event_order_status ON event_order(store_id, status)',
    // 同一影棚同一开始时间只能有一张未取消的单（防连点/并发重复提交）
    'CREATE UNIQUE INDEX IF NOT EXISTS uq_booking_slot ON booking(studio_id, start_at) '
        "WHERE status != 'cancelled'",
  ];
  for (final sql in idx) {
    try {
      db.execute(sql);
    } catch (e) {
      stderr.writeln('[建索引跳过] $e');
    }
  }
}

void _ensureColumn(Database db, String table, String column, String decl) {
  // 表可能已经被退役删掉（photographer / photo_package 等），这时什么都不做
  final exists = db.select(
    "SELECT 1 FROM sqlite_master WHERE type='table' AND name=? LIMIT 1", [table],
  ).isNotEmpty;
  if (!exists) return;
  final cols = db.select('PRAGMA table_info($table)');
  if (cols.any((c) => c['name'] == column)) return;
  try {
    db.execute('ALTER TABLE $table ADD COLUMN $column $decl');
  } catch (e) {
    stderr.writeln('[补列跳过] $table.$column: $e');
  }
}

/// 老库的 track2_payment.channel 只允许 wechat/alipay/mock，
/// 线下现金收款也要能记，这里重建表把约束放开。
void _relaxTrack2Channel(Database db) {
  final exists = db.select(
    "SELECT 1 FROM sqlite_master WHERE type='table' AND name='track2_payment' LIMIT 1",
  ).isNotEmpty;
  if (!exists) return;
  final ddl = db.select(
    "SELECT sql FROM sqlite_master WHERE type='table' AND name='track2_payment'",
  ).first['sql'] as String?;
  if (ddl == null || !ddl.contains("'mock'")) return; // 已经放开了

  db.execute('BEGIN IMMEDIATE');
  try {
    db.execute('ALTER TABLE track2_payment RENAME TO track2_payment_old');
    db.execute("""
      CREATE TABLE track2_payment (
        id           TEXT PRIMARY KEY,
        store_id     TEXT NOT NULL REFERENCES store(id),
        order_kind   TEXT NOT NULL CHECK (order_kind IN ('photo','event')),
        order_id     TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        channel      TEXT NOT NULL DEFAULT 'wechat',
        status       TEXT NOT NULL DEFAULT 'paid' CHECK (status IN ('paid','refunded')),
        created_at   TEXT NOT NULL
      )
    """);
    db.execute(
      'INSERT INTO track2_payment (id, store_id, order_kind, order_id, amount_cents, channel, status, created_at) '
      "SELECT id, store_id, order_kind, order_id, amount_cents, "
      "CASE WHEN channel='mock' THEN 'wechat' ELSE channel END, status, created_at "
      'FROM track2_payment_old',
    );
    db.execute('DROP TABLE track2_payment_old');
    db.execute('COMMIT');
  } catch (e) {
    db.execute('ROLLBACK');
    stderr.writeln('[放宽收款渠道失败] $e');
  }
}
