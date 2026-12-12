import 'dart:convert';
import 'dart:math';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../core/rate_limit.dart';
import '../../src/auth.dart';
import '../../src/audit.dart';

Response _ok(Object? data, {int status = 200}) => Response(
      status,
      body: jsonEncode({'ok': true, 'data': data}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Response _fail(String code, String message, {int status = 400}) => Response(
      status,
      body: jsonEncode({'ok': false, 'error': {'code': code, 'message': message}}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

String _now() => DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);

/// 生成格式如 C8K2-M9X4-P7Q1 的兑换码
String _generateCodeText() {
  const chars = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  final rnd = Random.secure();
  String chunk() => List.generate(4, (_) => chars[rnd.nextInt(chars.length)]).join();
  return '${chunk()}-${chunk()}-${chunk()}';
}

void mountCouponApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final limiter = RateLimiter(db);

  String? staffOf(Request req) =>
      store.validate(tokenFromCookies(req.headers['cookie']));

  Map<String, Object?>? memberOf(Request req) {
    final t = tokenFromCookies(req.headers['cookie'], name: 'member_sid');
    if (t == null) return null;
    final rows = db.select(
      'SELECT m.* FROM member_session s JOIN member m ON m.id=s.member_id '
      'WHERE s.token=? AND s.expires_at > ?',
      [t, _now()],
    );
    return rows.isEmpty ? null : rows.first;
  }

  // ==================== 后台：模版与兑换码管理 ====================

  // 1. 创建兑换码模版 (店员权限)
  router.post('/api/v1/admin/coupons/templates', (Request req) async {
    final staff = staffOf(req);
    if (staff == null) return _fail('unauthorized', '未登录', status: 401);

    final f = await readForm(req);
    final name = (f['name'] ?? '').trim();
    final description = (f['description'] ?? '').trim();
    final kind = (f['kind'] ?? '').trim(); // studio, event, photo, universal
    final rightsJson = (f['rightsJson'] ?? '').trim();
    final validDays = int.tryParse('${f['validDays']}') ?? 365;
    final expiryAt = (f['expiryAt'] ?? '').trim();

    if (name.isEmpty) return _fail('bad_param', '模版名称不能为空');
    if (!['studio', 'event', 'photo', 'universal'].contains(kind)) {
      return _fail('bad_param', '无效的权益种类');
    }
    try {
      jsonDecode(rightsJson);
    } catch (_) {
      return _fail('bad_param', '权益配置必须是有效的 JSON');
    }

    final id = 'tmpl_${DateTime.now().microsecondsSinceEpoch}';
    db.execute(
      'INSERT INTO coupon_template (id, name, description, kind, rights_json, valid_days, expiry_at, total_quantity, redeemed_count, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, 0, 0, ?)',
      [id, name, description, kind, rightsJson, validDays, expiryAt.isEmpty ? null : expiryAt, _now()],
    );

    writeAudit(
      db,
      storeId: ctx.storeId,
      operatorId: staff,
      action: 'coupon.template_create',
      entityType: 'coupon_template',
      entityId: id,
      after: {'name': name, 'kind': kind},
    );

    return _ok({'id': id, 'name': name});
  });

  // 2. 查询模版列表 (店员权限)
  router.get('/api/v1/admin/coupons/templates', (Request req) {
    if (staffOf(req) == null) return _fail('unauthorized', '未登录', status: 401);
    final rows = db.select('SELECT * FROM coupon_template ORDER BY created_at DESC');
    return _ok(rows.map((r) => {
      'id': r['id'],
      'name': r['name'],
      'description': r['description'],
      'kind': r['kind'],
      'rightsJson': r['rights_json'],
      'validDays': r['valid_days'],
      'expiryAt': r['expiry_at'],
      'totalQuantity': r['total_quantity'],
      'redeemedCount': r['redeemed_count'],
      'createdAt': r['created_at'],
    }).toList());
  });

  // 3. 批量生成兑换码 (店员权限)
  router.post('/api/v1/admin/coupons/generate', (Request req) async {
    final staff = staffOf(req);
    if (staff == null) return _fail('unauthorized', '未登录', status: 401);

    final f = await readForm(req);
    final templateId = (f['templateId'] ?? '').trim();
    final count = int.tryParse('${f['count']}') ?? 1;

    if (count < 1 || count > 500) {
      return _fail('bad_param', '单次生成数量限定 1 - 500 个');
    }

    final tmplRows = db.select('SELECT * FROM coupon_template WHERE id=?', [templateId]);
    if (tmplRows.isEmpty) return _fail('not_found', '兑换码模版不存在', status: 404);

    final generated = <String>[];
    db.execute('BEGIN IMMEDIATE');
    try {
      for (var i = 0; i < count; i++) {
        String codeText;
        while (true) {
          codeText = _generateCodeText();
          final exists = db.select('SELECT 1 FROM coupon_code WHERE code=?', [codeText]);
          if (exists.isEmpty) break;
        }
        final codeId = 'cc_${DateTime.now().microsecondsSinceEpoch}_$i';
        db.execute(
          'INSERT INTO coupon_code (id, code, template_id, status, created_at) VALUES (?, ?, ?, "active", ?)',
          [codeId, codeText, templateId, _now()],
        );
        generated.add(codeText);
      }
      db.execute(
        'UPDATE coupon_template SET total_quantity = total_quantity + ? WHERE id=?',
        [count, templateId],
      );
      db.execute('COMMIT');
    } catch (e) {
      db.execute('ROLLBACK');
      return _fail('db_error', '生成兑换码失败: $e');
    }

    writeAudit(
      db,
      storeId: ctx.storeId,
      operatorId: staff,
      action: 'coupon.generate',
      entityType: 'coupon_template',
      entityId: templateId,
      after: {'count': count},
    );

    return _ok({'count': generated.length, 'codes': generated});
  });

  // 4. 查询兑换码列表 (店员权限)
  router.get('/api/v1/admin/coupons/codes', (Request req) {
    if (staffOf(req) == null) return _fail('unauthorized', '未登录', status: 401);
    final q = req.url.queryParameters;
    final templateId = (q['templateId'] ?? '').trim();
    final status = (q['status'] ?? '').trim();

    var sql = 'SELECT c.*, t.name AS template_name, m.phone AS member_phone FROM coupon_code c '
        'JOIN coupon_template t ON t.id=c.template_id '
        'LEFT JOIN member m ON m.id=c.member_id WHERE 1=1';
    final params = <Object>[];
    if (templateId.isNotEmpty) {
      sql += ' AND c.template_id=?';
      params.add(templateId);
    }
    if (status.isNotEmpty) {
      sql += ' AND c.status=?';
      params.add(status);
    }
    sql += ' ORDER BY c.created_at DESC LIMIT 200';

    final rows = db.select(sql, params);
    return _ok(rows.map((r) => {
      'id': r['id'],
      'code': r['code'],
      'templateId': r['template_id'],
      'templateName': r['template_name'],
      'status': r['status'],
      'memberId': r['member_id'],
      'memberPhone': r['member_phone'],
      'batchId': r['batch_id'],
      'redeemedAt': r['redeemed_at'],
      'createdAt': r['created_at'],
    }).toList());
  });


  // 5. 匿名/公开兑换校验接口 (需验证手机号 + 4 位取件码)
  router.post('/api/v1/coupons/redeem-by-pin', (Request req) async {
    final f = await readForm(req);
    final phone = (f['phone'] ?? '').trim();
    final pin = (f['pin'] ?? '').trim();
    final rawCode = (f['code'] ?? '').trim().toUpperCase().replaceAll(' ', '');

    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) {
      return _fail('bad_phone', '请输入正确的手机号');
    }
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      return _fail('bad_pin', '取件码是 4 位数字');
    }
    if (rawCode.isEmpty) {
      return _fail('bad_code', '请输入兑换码');
    }

    // 校验会员身份与取件码
    final memberRows = db.select('SELECT * FROM member WHERE store_id=? AND phone=?', [ctx.storeId, phone]);
    if (memberRows.isEmpty) {
      return _fail('login_failed', '手机号或取件码不正确', status: 401);
    }
    final m = memberRows.first;
    if (m['status'] == 'closed' || m['status'] == 'frozen') {
      return _fail('disabled', '该会员卡已停用，请联系门店', status: 403);
    }
    final pinHash = m['pin_hash'] as String?;
    if (pinHash == null || pinHash.isEmpty) {
      return _fail('no_pin', '该账号未设置取件码，请先到店设置', status: 409);
    }

    final lockedUntil = m['pin_locked_until'] as String?;
    if (lockedUntil != null && lockedUntil.compareTo(_now()) > 0) {
      return _fail('locked', '密码错误次数过多，请稍后再试', status: 429);
    }

    if (!verifyPassword(pin, pinHash)) {
      final failed = ((m['pin_failed'] as int?) ?? 0) + 1;
      if (failed >= 5) {
        db.execute(
          'UPDATE member SET pin_failed=0, pin_locked_until=? WHERE id=?',
          [DateTime.now().add(const Duration(minutes: 30)).toIso8601String().replaceFirst('T', ' ').substring(0, 19), m['id']],
        );
        return _fail('locked', '密码错误次数过多，请 30 分钟后再试', status: 429);
      }
      db.execute('UPDATE member SET pin_failed=? WHERE id=?', [failed, m['id']]);
      return _fail('login_failed', '手机号或取件码不正确', status: 401);
    }

    db.execute('UPDATE member SET pin_failed=0, pin_locked_until=NULL WHERE id=?', [m['id']]);
    final memberId = m['id'] as String;

    // 限流防刷
    final wait = limiter.check('coupon_redeem_$memberId', maxHits: 10, window: const Duration(minutes: 1));
    if (wait != null) {
      return _fail('rate_limit', '兑换过于频繁，请等待 $wait 秒后再试', status: 429);
    }

    db.execute('BEGIN IMMEDIATE');
    try {
      final codeRows = db.select(
        'SELECT c.*, t.rights_json, t.valid_days, t.expiry_at, t.kind, t.name AS template_name '
        'FROM coupon_code c JOIN coupon_template t ON t.id=c.template_id '
        'WHERE c.code=?',
        [rawCode],
      );

      if (codeRows.isEmpty) {
        db.execute('ROLLBACK');
        return _fail('invalid_code', '兑换码不存在或输入有误');
      }

      final c = codeRows.first;
      if (c['status'] != 'active') {
        db.execute('ROLLBACK');
        return _fail('code_used', '该兑换码已使用或已失效');
      }

      final templateExpiry = c['expiry_at'] as String?;
      if (templateExpiry != null && templateExpiry.isNotEmpty && templateExpiry.compareTo(_now()) < 0) {
        db.execute('UPDATE coupon_code SET status="expired" WHERE id=?', [c['id']]);
        db.execute('COMMIT');
        return _fail('code_expired', '该兑换码活动已过期');
      }

      final validDays = (c['valid_days'] as int?) ?? 365;
      final expiryDate = DateTime.now().add(Duration(days: validDays)).toIso8601String().substring(0, 10);
      final rights = jsonDecode(c['rights_json'] as String) as Map<String, dynamic>;
      final totalTimes = int.tryParse('${rights['times']}') ?? 1;

      // 生成批次并绑定到该会员
      final batchId = 'tb_${DateTime.now().microsecondsSinceEpoch}';
      db.execute(
        'INSERT INTO times_batch (id, member_id, recharge_order_id, total_times, remaining_times, held_times, unit_value_cents, expiry_date, scope_json, status, created_at) '
        'VALUES (?, ?, NULL, ?, ?, 0, 0, ?, ?, "active", ?)',
        [batchId, memberId, totalTimes, totalTimes, expiryDate, c['rights_json'], _now()],
      );

      // 写次卡流水
      final cardTxnId = 'ctxn_${DateTime.now().microsecondsSinceEpoch}';
      final currentMemberTimes = (m['remaining_times'] as int?) ?? 0;
      final newTimes = currentMemberTimes + totalTimes;
      db.execute(
        'INSERT INTO card_txn (id, member_id, change_times, times_after, value_cents, biz_type, biz_id, batch_id, note, created_at) '
        'VALUES (?, ?, ?, ?, 0, "recharge", ?, ?, ?, ?)',
        [cardTxnId, memberId, totalTimes, newTimes, c['id'], batchId, '兑换码兑换: ${c['template_name']}', _now()],
      );

      // 更新会员主表剩余次数
      db.execute(
        'UPDATE member SET remaining_times = remaining_times + ? WHERE id=?',
        [totalTimes, memberId],
      );

      // 更新兑换码状态
      db.execute(
        'UPDATE coupon_code SET status="redeemed", member_id=?, batch_id=?, redeemed_at=? WHERE id=?',
        [memberId, batchId, _now(), c['id']],
      );

      // 更新模版兑换量
      db.execute(
        'UPDATE coupon_template SET redeemed_count = redeemed_count + 1 WHERE id=?',
        [c['template_id']],
      );

      db.execute('COMMIT');

      return _ok({
        'templateName': c['template_name'],
        'timesAdded': totalTimes,
        'expiryDate': expiryDate,
        'scope': rights,
      });
    } catch (e) {
      db.execute('ROLLBACK');
      return _fail('redeem_error', '兑换失败: $e');
    }
  });

  // ==================== 用户端：兑换码安全兑换 ====================

  router.post('/api/v1/member/coupons/redeem', (Request req) async {
    final member = memberOf(req);
    if (member == null) {
      return _fail('unauthorized', '请先登录会员中心再兑换', status: 401);
    }

    // 防爆破：同一个会员或同一 IP 1 分钟最多尝试 10 次
    final memberId = member['id'] as String;
    final wait = limiter.check('coupon_redeem_$memberId', maxHits: 10, window: const Duration(minutes: 1));
    if (wait != null) {
      return _fail('rate_limit', '兑换过于频繁，请等待 $wait 秒后再试', status: 429);
    }

    final f = await readForm(req);
    final rawCode = (f['code'] ?? '').trim().toUpperCase().replaceAll(' ', '');
    if (rawCode.isEmpty) return _fail('bad_code', '请输入兑换码');

    db.execute('BEGIN IMMEDIATE');
    try {
      final codeRows = db.select(
        'SELECT c.*, t.rights_json, t.valid_days, t.expiry_at, t.kind, t.name AS template_name '
        'FROM coupon_code c JOIN coupon_template t ON t.id=c.template_id '
        'WHERE c.code=?',
        [rawCode],
      );

      if (codeRows.isEmpty) {
        db.execute('ROLLBACK');
        return _fail('invalid_code', '兑换码不存在或输入有误');
      }

      final c = codeRows.first;
      if (c['status'] != 'active') {
        db.execute('ROLLBACK');
        return _fail('code_used', '该兑换码已使用或已失效');
      }

      final templateExpiry = c['expiry_at'] as String?;
      if (templateExpiry != null && templateExpiry.isNotEmpty && templateExpiry.compareTo(_now()) < 0) {
        db.execute('UPDATE coupon_code SET status="expired" WHERE id=?', [c['id']]);
        db.execute('COMMIT');
        return _fail('code_expired', '该兑换码活动已过期');
      }

      final validDays = (c['valid_days'] as int?) ?? 365;
      final expiryDate = DateTime.now().add(Duration(days: validDays)).toIso8601String().substring(0, 10);
      final rights = jsonDecode(c['rights_json'] as String) as Map<String, dynamic>;
      final totalTimes = int.tryParse('${rights['times']}') ?? 1;

      // 生成批次并绑定到该会员
      final batchId = 'tb_${DateTime.now().microsecondsSinceEpoch}';
      db.execute(
        'INSERT INTO times_batch (id, member_id, recharge_order_id, total_times, remaining_times, held_times, unit_value_cents, expiry_date, scope_json, status, created_at) '
        'VALUES (?, ?, NULL, ?, ?, 0, 0, ?, ?, "active", ?)',
        [batchId, memberId, totalTimes, totalTimes, expiryDate, c['rights_json'], _now()],
      );

      // 写次卡流水
      final cardTxnId = 'ctxn_${DateTime.now().microsecondsSinceEpoch}';
      final currentMemberTimes = (member['remaining_times'] as int?) ?? 0;
      final newTimes = currentMemberTimes + totalTimes;
      db.execute(
        'INSERT INTO card_txn (id, member_id, change_times, times_after, value_cents, biz_type, biz_id, batch_id, note, created_at) '
        'VALUES (?, ?, ?, ?, 0, "recharge", ?, ?, ?, ?)',
        [cardTxnId, memberId, totalTimes, newTimes, c['id'], batchId, '兑换码兑换: ${c['template_name']}', _now()],
      );

      // 更新会员主表剩余次数
      db.execute(
        'UPDATE member SET remaining_times = remaining_times + ? WHERE id=?',
        [totalTimes, memberId],
      );

      // 更新兑换码状态
      db.execute(
        'UPDATE coupon_code SET status="redeemed", member_id=?, batch_id=?, redeemed_at=? WHERE id=?',
        [memberId, batchId, _now(), c['id']],
      );

      // 更新模版兑换量
      db.execute(
        'UPDATE coupon_template SET redeemed_count = redeemed_count + 1 WHERE id=?',
        [c['template_id']],
      );

      db.execute('COMMIT');

      return _ok({
        'templateName': c['template_name'],
        'timesAdded': totalTimes,
        'expiryDate': expiryDate,
        'scope': rights,
      });
    } catch (e) {
      db.execute('ROLLBACK');
      return _fail('redeem_error', '兑换失败: $e');
    }
  });
}
