import 'dart:math';

import 'package:sqlite3/sqlite3.dart';

import '../../src/auth.dart';

/// 取件码（会员身份码）统一入口。
///
/// 规则：
///   * 一个手机号只有一个取件码，全局唯一（不会被两个人拿到同一个码）
///   * 任何下单的手机号都会自动拥有会员身份和取件码
///   * 店员重置取件码时也走这里，保证不撞码

String _ts() => DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);

/// 生成一个当前门店内没被占用的 4 位取件码
String newPickupCode(Database db, String storeId) {
  final rnd = Random.secure();
  for (var i = 0; i < 200; i++) {
    final code = (1000 + rnd.nextInt(9000)).toString();
    final dup = db.select(
      'SELECT 1 FROM member WHERE store_id=? AND pin_plain=? LIMIT 1',
      [storeId, code],
    );
    if (dup.isEmpty) return code;
  }
  // 极端情况（码池快满）：从 1000 起顺序找空位
  for (var code = 1000; code <= 9999; code++) {
    final c = code.toString();
    final dup = db.select(
      'SELECT 1 FROM member WHERE store_id=? AND pin_plain=? LIMIT 1',
      [storeId, c],
    );
    if (dup.isEmpty) return c;
  }
  throw StateError('取件码已用尽，请联系技术支持');
}

/// 该手机号是否已有会员
Map<String, dynamic>? memberOfPhone(Database db, String storeId, String phone) {
  final rows = db.select('SELECT * FROM member WHERE store_id=? AND phone=?', [storeId, phone]);
  return rows.isEmpty ? null : rows.first;
}

/// 确保这个手机号有会员身份 + 取件码，返回 (memberId, 取件码, 是否新建)
///
/// 已有会员但取件码缺失（历史数据）时会补发一个。
({String memberId, String pin, bool isNew}) ensureMember(
  Database db, {
  required String storeId,
  required String phone,
  String name = '',
  String? now,
  /// 注册通道：track2=场照/正片，studio=预约影棚，空=未知
  String? source,
}) {
  final ts = now ?? _ts();
  final exist = memberOfPhone(db, storeId, phone);
  if (exist != null) {
    final id = exist['id'] as String;
    var pin = (exist['pin_plain'] as String?) ?? '';
    // 加固：既有取件码绝不回传。否则任何人只要知道手机号，匿名下单即可拿到该会员的
    // 登录凭据（POST /api/v1/member/login 用手机号+取件码），属于账号接管。
    // 只有本次刚补发的码才允许返回。
    var issuedPin = '';
    if (pin.length != 4) {
      pin = newPickupCode(db, storeId);
      issuedPin = pin;
      db.execute(
        'UPDATE member SET pin_plain=?, pin_hash=?, updated_at=? WHERE id=?',
        [pin, hashPassword(pin), ts, id],
      );
    }
    // 老会员没有来源时按本次入口补写，已有来源不覆盖
    if (source != null && source.isNotEmpty && (exist['source'] as String?) != null) {
      // 保持原值
    } else if (source != null && source.isNotEmpty) {
      db.execute('UPDATE member SET source=?, updated_at=? WHERE id=?', [source, ts, id]);
    }
    return (memberId: id, pin: issuedPin, isNew: false);
  }

  final id = 'm${DateTime.now().microsecondsSinceEpoch}';
  final pin = newPickupCode(db, storeId);
  db.execute(
    'INSERT INTO member (id, store_id, name, phone, note, status, pin_hash, pin_plain, '
    'source, created_at, updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
    [id, storeId, name.trim().isEmpty ? '顾客' : name.trim(), phone, '',
     'normal', hashPassword(pin), pin, (source ?? '').isEmpty ? null : source, ts, ts],
  );
  db.execute(
    'INSERT INTO member_card (member_id, times_balance, lifetime_recharge_cents, updated_at) '
    'VALUES (?,0,0,?) ON CONFLICT(member_id) DO NOTHING',
    [id, ts],
  );
  return (memberId: id, pin: pin, isNew: true);
}

/// 校验手机号 + 取件码，返回会员行；不匹配返回 null
Map<String, dynamic>? verifyPickupCode(
  Database db, String storeId, String phone, String pin,
) {
  final m = memberOfPhone(db, storeId, phone);
  if (m == null) return null;
  final hash = m['pin_hash'] as String?;
  if (hash == null || hash.isEmpty) return null;
  // 锁定期内一律视为码错误，让匿名查询与会员登录共用同一套失败锁定
  final locked = (m['pin_locked_until'] as String?) ?? '';
  if (locked.isNotEmpty) {
    final now = DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);
    if (locked.compareTo(now) > 0) return null;
  }
  return verifyPassword(pin, hash) ? m : null;
}
