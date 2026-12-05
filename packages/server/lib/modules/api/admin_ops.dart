import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../src/auth.dart';

/// 后台的删除类操作。
///
/// 原则：**宁可拒绝，也不级联删掉业务数据**。
/// 有账目/订单关联的会员或摄影师不允许删，只能停用——否则账就对不上了。
void mountAdminOpsApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final storeId = ctx.storeId;

  bool isStaff(Request r) => store.validate(tokenFromCookies(r.headers['cookie'])) != null;

  Response ok(Object? data) => Response.ok(
        jsonEncode({'ok': true, 'data': data}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Response fail(String code, String msg, {int status = 400}) => Response(
        status,
        body: jsonEncode({'ok': false, 'error': {'code': code, 'message': msg}}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  int count(String sql, List<Object> args) =>
      (db.select(sql, args).first['c'] as int?) ?? 0;

  // ---------------- 停用 / 启用会员 ----------------
  // 停用只冻结登录与下单，**剩余次数原样保留**（不做清零、不做退费），
  // 恢复启用后次数和有效期都不变。
  router.post('/api/v1/members/<id>/status', (Request req, String id) async {
    if (!isStaff(req)) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final next = (f['status'] ?? '').trim();
    if (next != 'normal' && next != 'frozen') {
      return fail('bad_status', '状态只能是 normal（启用）或 frozen（停用）');
    }

    final rows = db.select('SELECT * FROM member WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return fail('not_found', '会员不存在', status: 404);
    final before = rows.first['status'] as String;
    if (before == next) return ok({'id': id, 'status': next, 'changed': false});

    final ts = DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('UPDATE member SET status=?, updated_at=? WHERE id=?', [next, ts, id]);
      if (next == 'frozen') {
        // 停用后立即踢下线，避免已登录设备继续操作
        db.execute('DELETE FROM member_session WHERE member_id=?', [id]);
      }
      db.execute(
        'INSERT INTO audit_log (id, store_id, operator_id, action, entity_type, entity_id, '
        'before_json, after_json, terminal, created_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
        [
          'au${DateTime.now().microsecondsSinceEpoch}', storeId,
          store.validate(tokenFromCookies(req.headers['cookie'])),
          next == 'frozen' ? 'member.freeze' : 'member.unfreeze', 'member', id,
          jsonEncode({'status': before}),
          jsonEncode({'status': next, 'timesKept': true}),
          'web', ts,
        ],
      );
      db.execute('COMMIT');
    } catch (e) {
      db.execute('ROLLBACK');
      return fail('update_failed', '$e', status: 500);
    }

    final left = count(
      "SELECT COALESCE(SUM(remaining_times),0) AS c FROM times_batch "
      "WHERE member_id=? AND status='active'",
      [id],
    );
    return ok({'id': id, 'status': next, 'timesBalance': left, 'changed': true});
  });

  // ---------------- 删除会员 ----------------
  router.post('/api/v1/members/<id>/delete', (Request req, String id) {
    if (!isStaff(req)) return fail('unauthorized', '未登录', status: 401);
    final rows = db.select('SELECT * FROM member WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return fail('not_found', '会员不存在', status: 404);
    final name = rows.first['name'];

    final blockers = <String>[];
    if (count('SELECT COUNT(*) AS c FROM booking WHERE member_id=?', [id]) > 0) {
      blockers.add('预约');
    }
    if (count('SELECT COUNT(*) AS c FROM recharge_order WHERE member_id=?', [id]) > 0) {
      blockers.add('充值记录');
    }
    if (count('SELECT COUNT(*) AS c FROM card_txn WHERE member_id=?', [id]) > 0) {
      blockers.add('次数流水');
    }
    if (count('SELECT COUNT(*) AS c FROM times_batch WHERE member_id=?', [id]) > 0) {
      blockers.add('次数批次');
    }
    if (blockers.isNotEmpty) {
      return fail(
        'has_records',
        '该会员有${blockers.join('、')}，不能删除。如需停止使用，请改为「停用」',
        status: 409,
      );
    }

    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('DELETE FROM member_session WHERE member_id=?', [id]);
      db.execute(
        'UPDATE customer_intake SET member_id=NULL, status=? WHERE member_id=?',
        ['pending', id],
      );
      db.execute('DELETE FROM member_card WHERE member_id=?', [id]);
      db.execute('DELETE FROM member WHERE id=?', [id]);
      db.execute(
        'INSERT INTO audit_log (id, store_id, operator_id, action, entity_type, entity_id, '
        'before_json, after_json, terminal, created_at) VALUES (?,?,?,?,?,?,?,NULL,?,?)',
        [
          'au${DateTime.now().microsecondsSinceEpoch}', storeId,
          store.validate(tokenFromCookies(req.headers['cookie'])),
          'member.delete', 'member', id,
          jsonEncode({'name': name}), 'web',
          DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19),
        ],
      );
      db.execute('COMMIT');
    } catch (e) {
      db.execute('ROLLBACK');
      return fail('delete_failed', '$e', status: 500);
    }
    return ok({'id': id, 'name': name});
  });
}

/// 影棚（拍摄空间）的后台管理。
void mountStudioAdminApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final storeId = ctx.storeId;

  bool isStaff(Request r) => store.validate(tokenFromCookies(r.headers['cookie'])) != null;
  Response ok(Object? d) => Response.ok(
        jsonEncode({'ok': true, 'data': d}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
  Response fail(String code, String msg, {int status = 400}) => Response(
        status,
        body: jsonEncode({'ok': false, 'error': {'code': code, 'message': msg}}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  // 新建 / 编辑

/// 把 dataURL 图片落盘到 uploads/studio/，返回相对路径；不合法返回 null

/// 上传根目录：与 upload.dart 保持一致的优先级
String _uploadRoot(Database db) {
  final v = configOf(db, 'upload_dir')?.trim();
  if (v != null && v.isNotEmpty) return v;
  return Platform.environment['STUDIO_UPLOAD_DIR'] ?? '/opt/studio/uploads';
}
String? _saveStudioCover(Database db, String studioId, String raw) {
  if (raw.isEmpty || !raw.startsWith('data:image/')) return null;
  final comma = raw.indexOf(',');
  if (comma < 0) return null;
  final mime = raw.substring(5, comma).split(';').first.trim().toLowerCase();
  final ext = switch (mime) {
    'image/png' => 'png',
    'image/jpeg' || 'image/jpg' => 'jpg',
    'image/webp' => 'webp',
    _ => '',
  };
  if (ext.isEmpty) return null;
  List<int> bytes;
  try {
    bytes = base64Decode(raw.substring(comma + 1));
  } catch (_) {
    return null;
  }
  if (bytes.isEmpty || bytes.length > 3 * 1024 * 1024) return null;
  final dir = Directory('${_uploadRoot(db)}/studio');
  dir.createSync(recursive: true);
  final name = '$studioId-${DateTime.now().millisecondsSinceEpoch}.$ext';
  File('${dir.path}/$name').writeAsBytesSync(bytes);
  return 'studio/$name';
}

  router.post('/api/v1/admin/studios', (Request req) async {
    if (!isStaff(req)) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final name = (f['name'] ?? '').trim();
    if (name.isEmpty) return fail('bad_name', '请填写影棚名称');
    final capacity = int.tryParse(f['capacity'] ?? '1') ?? 1;
    if (capacity <= 0) return fail('bad_capacity', '容纳人数必须大于 0');

    final areaSqm = int.tryParse(f['areaSqm'] ?? '') ?? 0;
    if (areaSqm < 0) return fail('bad_area', '面积不能为负');
    // 影棚默认价 150 元/档（2 小时）
    final rawPrice = f['pricePerHour'];
    final priceCents = rawPrice == null || rawPrice.trim().isEmpty
        ? 15000
        : ((double.tryParse(rawPrice) ?? 0) * 100).round();
    if (priceCents < 0) return fail('bad_price', '价格不能为负');
    final styles = (f['styles'] ?? '').trim();
    final description = (f['description'] ?? '').trim();

    final id = (f['id'] ?? '').trim();
    if (id.isEmpty) {
      final newId = 'st${DateTime.now().microsecondsSinceEpoch}';
      final sort = ((db.select(
        'SELECT COALESCE(MAX(sort_no),0) AS m FROM studio WHERE store_id=?', [storeId],
      ).first['m'] as int?) ?? 0) + 1;
      db.execute(
        'INSERT INTO studio (id, store_id, name, capacity, status, sort_no, '
        'styles, area_sqm, description, price_per_hour_cents) '
        "VALUES (?,?,?,?,'active',?,?,?,?,?)",
        [newId, storeId, name, capacity, sort, styles, areaSqm, description, priceCents],
      );
      // 新建时就带的封面图（可选）
      final cover = _saveStudioCover(db, newId, (f['cover'] ?? '').trim());
      if (cover != null) {
        db.execute('UPDATE studio SET cover_image=? WHERE id=?', [cover, newId]);
      }
      return ok({'id': newId, 'coverImage': cover});
    }
    final exists = db.select('SELECT id FROM studio WHERE id=? AND store_id=?', [id, storeId]);
    if (exists.isEmpty) return fail('not_found', '影棚不存在', status: 404);
    db.execute(
      'UPDATE studio SET name=?, capacity=?, styles=?, area_sqm=?, description=?, '
      'price_per_hour_cents=? WHERE id=?',
      [name, capacity, styles, areaSqm, description, priceCents, id],
    );
    return ok({'id': id});
  });

  // 只改价格（系统设置里的「定价管理」用）
  router.post('/api/v1/admin/studios/<id>/price', (Request req, String id) async {
    if (!isStaff(req)) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final yuan = double.tryParse((f['pricePerHour'] ?? '').trim());
    if (yuan == null || yuan <= 0) return fail('bad_price', '价格必须大于 0');
    final cnt = db.select('SELECT 1 FROM studio WHERE id=? AND store_id=?', [id, storeId]);
    if (cnt.isEmpty) return fail('not_found', '影棚不存在', status: 404);
    db.execute('UPDATE studio SET price_per_hour_cents=? WHERE id=?',
        [(yuan * 100).round(), id]);
    return ok({'id': id, 'pricePerHourCents': (yuan * 100).round()});
  });

  // 上架 / 下架（在 active 与 disabled 之间切换）
  router.post('/api/v1/admin/studios/<id>/toggle', (Request req, String id) {
    if (!isStaff(req)) return fail('unauthorized', '未登录', status: 401);
    final rows = db.select('SELECT status FROM studio WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return fail('not_found', '影棚不存在', status: 404);
    final next = rows.first['status'] == 'active' ? 'disabled' : 'active';
    db.execute('UPDATE studio SET status=? WHERE id=?', [next, id]);
    return ok({'id': id, 'status': next});
  });

  // 删除：有预约就不能删，只能下架
  router.post('/api/v1/admin/studios/<id>/delete', (Request req, String id) {
    if (!isStaff(req)) return fail('unauthorized', '未登录', status: 401);
    final rows = db.select('SELECT * FROM studio WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return fail('not_found', '影棚不存在', status: 404);

    final booked = (db.select(
      'SELECT COUNT(*) AS c FROM booking WHERE studio_id=?', [id],
    ).first['c'] as int?) ?? 0;
    if (booked > 0) {
      return fail('has_bookings', '该影棚有 $booked 个预约，不能删除，请改为下架', status: 409);
    }
    db.execute('DELETE FROM studio WHERE id=?', [id]);
    return ok({'id': id, 'name': rows.first['name']});
  });
}

/// 服务项目管理（影棚预约的价格与抵扣次数都来自这里）


/// 后台账号（白名单）管理：只有 owner 能增删改。
void mountStaffAdminApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final storeId = ctx.storeId;
  String nowStr() =>
      ctx.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);

  Response ok(Object? d) => Response.ok(
        jsonEncode({'ok': true, 'data': d}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
  Response fail(String code, String msg, {int status = 400}) => Response(
        status,
        body: jsonEncode({'ok': false, 'error': {'code': code, 'message': msg}}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Map<String, Object?>? staffOf(Request r) {
    final id = store.validate(tokenFromCookies(r.headers['cookie']));
    if (id == null) return null;
    final rows = db.select('SELECT * FROM staff WHERE id=?', [id]);
    return rows.isEmpty ? null : rows.first;
  }

  router.get('/api/v1/admin/staff', (Request req) {
    final me = staffOf(req);
    if (me == null) return fail('unauthorized', '未登录', status: 401);
    if (me['role'] != 'owner') return fail('forbidden', '只有老板账号能管理后台账号', status: 403);
    final rows = db.select(
      "SELECT id, name, login_name, role, status, created_at FROM staff "
      "WHERE store_id=? AND login_name IS NOT NULL AND login_name != '' ORDER BY created_at",
      [storeId],
    );
    return ok({
      'whitelistEnabled': rows.isNotEmpty,
      'items': rows.map((r) => {
        'id': r['id'],
        'name': r['name'],
        'loginName': r['login_name'],
        'role': r['role'],
        'status': r['status'],
        'createdAt': r['created_at'],
      }).toList(),
    });
  });

  router.post('/api/v1/admin/staff', (Request req) async {
    final me = staffOf(req);
    if (me == null) return fail('unauthorized', '未登录', status: 401);
    if (me['role'] != 'owner') return fail('forbidden', '只有老板账号能管理后台账号', status: 403);
    final f = await readForm(req);
    final id = (f['id'] ?? '').trim();
    final name = (f['name'] ?? '').trim();
    final loginName = normalizeLoginName(f['loginName'] ?? '');
    final password = (f['password'] ?? '').trim();
    final role = (f['role'] ?? 'manager').trim();

    if (name.isEmpty) return fail('bad_name', '请填写账号名称');
    if (loginName.isEmpty) return fail('bad_login', '请填写登录账号');
    if (!RegExp(r'^[A-Za-z0-9_.-]{3,24}$').hasMatch(loginName)) {
      return fail('bad_login', '账号只能用字母/数字/下划线，3–24 位');
    }
    if (!['owner', 'manager', 'clerk'].contains(role)) {
      return fail('bad_role', '角色不合法');
    }
    final dup = db.select(
      'SELECT id FROM staff WHERE login_name=? AND id != ?', [loginName, id],
    );
    if (dup.isNotEmpty) return fail('login_taken', '这个账号已被占用', status: 409);

    if (id.isEmpty) {
      if (password.length < 6) return fail('bad_password', '密码至少 6 位');
      final newId = 'st${DateTime.now().microsecondsSinceEpoch}';
      db.execute(
        'INSERT INTO staff (id, store_id, name, role, login_name, pin_hash, status, created_at) '
        "VALUES (?,?,?,?,?,?,'active',?)",
        [newId, storeId, name, role, loginName, hashPassword(password), nowStr()],
      );
      return ok({'id': newId});
    }

    final exists = db.select('SELECT 1 FROM staff WHERE id=? AND store_id=?', [id, storeId]);
    if (exists.isEmpty) return fail('not_found', '账号不存在', status: 404);
    db.execute('UPDATE staff SET name=?, login_name=?, role=? WHERE id=?',
        [name, loginName, role, id]);
    if (password.isNotEmpty) {
      if (password.length < 6) return fail('bad_password', '密码至少 6 位');
      db.execute('UPDATE staff SET pin_hash=? WHERE id=?', [hashPassword(password), id]);
      // 改密码后踢掉该账号已登录的会话
      db.execute('DELETE FROM app_session WHERE staff_id=?', [id]);
    }
    return ok({'id': id});
  });

  router.post('/api/v1/admin/staff/<id>/toggle', (Request req, String id) {
    final me = staffOf(req);
    if (me == null) return fail('unauthorized', '未登录', status: 401);
    if (me['role'] != 'owner') return fail('forbidden', '只有老板账号能管理后台账号', status: 403);
    final rows = db.select('SELECT status FROM staff WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return fail('not_found', '账号不存在', status: 404);
    final next = rows.first['status'] == 'active' ? 'disabled' : 'active';
    db.execute('UPDATE staff SET status=? WHERE id=?', [next, id]);
    if (next == 'disabled') db.execute('DELETE FROM app_session WHERE staff_id=?', [id]);
    return ok({'id': id, 'status': next});
  });

  router.post('/api/v1/admin/staff/<id>/delete', (Request req, String id) {
    final me = staffOf(req);
    if (me == null) return fail('unauthorized', '未登录', status: 401);
    if (me['role'] != 'owner') return fail('forbidden', '只有老板账号能管理后台账号', status: 403);
    if (me['id'] == id) return fail('self', '不能删除自己正在用的账号', status: 409);
    final active = db.select(
      "SELECT COUNT(*) AS c FROM staff WHERE store_id=? AND status='active' "
      "AND login_name IS NOT NULL AND login_name != ''", [storeId],
    ).first['c'] as int;
    if (active <= 1) return fail('last_one', '至少要保留一个能登录的账号', status: 409);
    db.execute('DELETE FROM app_session WHERE staff_id=?', [id]);
    db.execute('DELETE FROM staff WHERE id=? AND store_id=?', [id, storeId]);
    return ok({'id': id});
  });
}
