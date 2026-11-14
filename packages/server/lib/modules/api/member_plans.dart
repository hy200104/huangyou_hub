import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/app_context.dart';
import '../../src/auth.dart';
import '../../core/http.dart';
import 'member_common.dart';

/// 充值套餐：用户端可选套餐 + 后台增删改上下架
void mountMemberPlansApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final storeId = ctx.storeId;

  final a = MemberApi(ctx, sessions: sessions);
  Response ok(Object? d) => a.ok(d);
  Response fail(String code, String msg, {int status = 400}) => a.fail(code, msg, status: status);
  String? staffOf(Request req) => a.staffOf(req);
  String nowStr() => a.nowStr();
  int _int(Object? v) => a.intOf(v);

  // ---------------- 充值套餐 ----------------
  router.get('/api/v1/recharge-plans', (Request req) {
    final rows = db.select(
      'SELECT * FROM recharge_plan WHERE store_id=? AND active=1 ORDER BY sort_no',
      [storeId],
    );
    return ok(rows
        .map((p) => {
              'id': p['id'],
              'name': p['name'],
              'payCents': p['pay_cents'],
              'totalTimes': p['total_times'],
              'expiryMonths': p['expiry_months'],
            })
        .toList());
  });

  // ---------------- 充值套餐管理 ----------------
  router.get('/api/v1/admin/plans', (Request req) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final rows = db.select(
      'SELECT * FROM recharge_plan WHERE store_id=? ORDER BY sort_no', [storeId],
    );
    return ok(rows.map((p) => {
      'id': p['id'],
      'name': p['name'],
      'payCents': _int(p['pay_cents']),
      'totalTimes': _int(p['total_times']),
      'expiryMonths': _int(p['expiry_months']),
      'active': _int(p['active']) == 1,
    }).toList());
  });

  router.post('/api/v1/admin/plans', (Request req) async {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final name = (f['name'] ?? '').trim();
    final payCents = (double.tryParse(f['pay'] ?? '') ?? 0) * 100;
    final times = int.tryParse(f['times'] ?? '') ?? 0;
    final months = int.tryParse(f['months'] ?? '') ?? 12;
    if (name.isEmpty) return fail('bad_name', '请填写套餐名称');
    if (payCents <= 0) return fail('bad_pay', '金额必须大于 0');
    if (times <= 0) return fail('bad_times', '次数必须大于 0');

    final id = (f['id'] ?? '').trim();
    if (id.isEmpty) {
      final newId = 'plan${DateTime.now().microsecondsSinceEpoch}';
      final sort = ((db.select(
        'SELECT COALESCE(MAX(sort_no),0) AS m FROM recharge_plan WHERE store_id=?', [storeId],
      ).first['m'] as int?) ?? 0) + 1;
      db.execute(
        'INSERT INTO recharge_plan (id, store_id, name, pay_cents, total_times, '
        'expiry_months, active, sort_no, created_at) VALUES (?,?,?,?,?,?,1,?,?)',
        [newId, storeId, name, payCents.round(), times, months, sort, nowStr()],
      );
      return ok({'id': newId});
    }
    final exists = db.select('SELECT id FROM recharge_plan WHERE id=? AND store_id=?', [id, storeId]);
    if (exists.isEmpty) return fail('not_found', '套餐不存在', status: 404);
    db.execute(
      'UPDATE recharge_plan SET name=?, pay_cents=?, total_times=?, expiry_months=? WHERE id=?',
      [name, payCents.round(), times, months, id],
    );
    return ok({'id': id});
  });

  router.post('/api/v1/admin/plans/<id>/toggle', (Request req, String id) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final rows = db.select('SELECT active FROM recharge_plan WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return fail('not_found', '套餐不存在', status: 404);
    final next = _int(rows.first['active']) == 1 ? 0 : 1;
    db.execute('UPDATE recharge_plan SET active=? WHERE id=?', [next, id]);
    return ok({'id': id, 'active': next == 1});
  });

  router.post('/api/v1/admin/plans/<id>/delete', (Request req, String id) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final used = (db.select(
      'SELECT COUNT(*) AS c FROM recharge_order WHERE plan_id=?', [id],
    ).first['c'] as int?) ?? 0;
    if (used > 0) {
      return fail('has_orders', '该套餐已有 $used 笔充值记录，不能删除，请改为下架', status: 409);
    }
    db.execute('DELETE FROM recharge_plan WHERE id=? AND store_id=?', [id, storeId]);
    return ok({'id': id});
  });

}
