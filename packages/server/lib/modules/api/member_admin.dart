import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/app_context.dart';
import '../../src/auth.dart';
import '../../core/http.dart';
import 'member_common.dart';

/// 会员统计与手工调次数
void mountMemberAdminApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final storeId = ctx.storeId;

  final a = MemberApi(ctx, sessions: sessions);
  Response ok(Object? d) => a.ok(d);
  Response fail(String code, String msg, {int status = 400}) => a.fail(code, msg, status: status);
  String? staffOf(Request req) => a.staffOf(req);
  String nowStr() => a.nowStr();
  int cardTimes(String memberId) => a.cardTimes(memberId);

  // ---------------- 会员统计 ----------------
  router.get('/api/v1/admin/member-stats', (Request req) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final today = nowStr().substring(0, 10);
    final month = today.substring(0, 7);
    int sum(String extra, List<Object> args) => (db.select(
      'SELECT COALESCE(SUM(pay_cents),0) AS s FROM recharge_order WHERE store_id=? '
      "AND status='paid' $extra", [storeId, ...args],
    ).first['s'] as int?) ?? 0;

    return ok({
      'todayAmountCents': sum('AND substr(created_at,1,10)=?', [today]),
      'monthAmountCents': sum('AND substr(created_at,1,10) LIKE ?', ['$month%']),
      'totalAmountCents': sum('', []),
      'paidMembers': (db.select(
        'SELECT COUNT(DISTINCT member_id) AS c FROM recharge_order WHERE store_id=? '
        "AND status='paid'", [storeId],
      ).first['c'] as int?) ?? 0,
    });
  });

  // ---------------- 手工调整次数 ----------------
  router.post('/api/v1/members/<id>/adjust', (Request req, String id) async {
    final staff = staffOf(req);
    if (staff == null) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);

    final delta = int.tryParse(f['delta'] ?? '');
    final reason = (f['reason'] ?? '').trim();
    if (delta == null || delta == 0) return fail('bad_delta', '调整次数不能为 0');
    if (reason.isEmpty) return fail('need_reason', '必须填写调整原因（用于对账追溯）');

    final member = db.select('SELECT * FROM member WHERE id=? AND store_id=?', [id, storeId]);
    if (member.isEmpty) return fail('not_found', '会员不存在', status: 404);

    final before = cardTimes(id);
    if (before + delta < 0) {
      return fail('insufficient', '调整后次数不能为负（当前 $before 次）', status: 409);
    }

    final ts = nowStr();
    db.execute('BEGIN IMMEDIATE');
    try {
      if (delta > 0) {
        // 补发：单独建一个批次，有效期 12 个月，避免和真实充值批次混在一起
        final expiry = DateTime.now().add(const Duration(days: 365));
        final batchId = 'tb${DateTime.now().microsecondsSinceEpoch}';
        db.execute(
          'INSERT INTO times_batch (id, member_id, recharge_order_id, total_times, '
          'remaining_times, unit_value_cents, expiry_date, status, created_at) '
          "VALUES (?,?,NULL,?,?,0,?,'active',?)",
          [batchId, id, delta, delta, expiry.toIso8601String().substring(0, 10), ts],
        );
        db.execute('UPDATE member_card SET times_balance = times_balance + ?, updated_at=? WHERE member_id=?',
            [delta, ts, id]);
        db.execute(
          'INSERT INTO card_txn (id, member_id, change_times, times_after, value_cents, '
          'biz_type, biz_id, batch_id, operator_id, note, created_at) '
          "VALUES (?,?,?,?,0,'adjust',NULL,?,?,?,?)",
          ['tx${DateTime.now().microsecondsSinceEpoch}', id, delta, before + delta, batchId, staff, reason, ts],
        );
      } else {
        // 扣减：按「先到期先用」扣，与核销口径保持一致
        var need = -delta;
        final batches = db.select(
          "SELECT * FROM times_batch WHERE member_id=? AND status='active' AND remaining_times>0 "
          'ORDER BY expiry_date, created_at',
          [id],
        );
        for (final b in batches) {
          if (need <= 0) break;
          final take = (b['remaining_times'] as int) < need ? (b['remaining_times'] as int) : need;
          final left = (b['remaining_times'] as int) - take;
          db.execute(
            'UPDATE times_batch SET remaining_times=?, status=? WHERE id=?',
            [left, left == 0 ? 'exhausted' : 'active', b['id']],
          );
          db.execute(
            'INSERT INTO card_txn (id, member_id, change_times, times_after, value_cents, '
            'biz_type, biz_id, batch_id, operator_id, note, created_at) '
            "VALUES (?,?,?,?,0,'adjust',NULL,?,?,?,?)",
            [
              'tx${DateTime.now().microsecondsSinceEpoch}-$take', id, -take,
              before - take, b['id'], staff, reason, ts,
            ],
          );
          need -= take;
        }
        db.execute('UPDATE member_card SET times_balance = times_balance + ?, updated_at=? WHERE member_id=?',
            [delta, ts, id]);
      }
      db.execute('COMMIT');
    } catch (e) {
      db.execute('ROLLBACK');
      return fail('adjust_failed', '$e', status: 500);
    }

    db.execute(
      'INSERT INTO audit_log (id, store_id, operator_id, action, entity_type, entity_id, '
      'before_json, after_json, terminal, created_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
      [
        'au${DateTime.now().microsecondsSinceEpoch}', storeId, staff,
        'member.adjust_times', 'member', id,
        jsonEncode({'times': before}),
        jsonEncode({'times': before + delta, 'reason': reason}),
        'web', ts,
      ],
    );

    return ok({'memberId': id, 'delta': delta, 'timesBalance': cardTimes(id), 'reason': reason});
  });
}

