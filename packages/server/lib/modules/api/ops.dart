import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:studio_domain/studio_domain.dart';

import '../../core/app_context.dart';
import '../../core/parse.dart';
import '../../core/http.dart';
import '../../src/auth.dart';
import 'times_hold.dart';

/// 运营必备：日结、退款、审计、游客订单查询
Response _ok(Object? d) => Response.ok(
      jsonEncode({'ok': true, 'data': d}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Response _fail(String code, String msg, {int status = 400}) => Response(
      status,
      body: jsonEncode({'ok': false, 'error': {'code': code, 'message': msg}}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );


void mountOpsApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final storeId = ctx.storeId;
  bool isStaff(Request r) => store.validate(tokenFromCookies(r.headers['cookie'])) != null;
  String today() => ctx.now().toIso8601String().substring(0, 10);

  // ---------------- 日结 ----------------
  router.get('/api/v1/admin/dayclose', (Request req) {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final date = (req.url.queryParameters['date'] ?? '').trim();
    final d = date.isEmpty ? today() : date;
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(d)) {
      return _fail('bad_date', '日期格式应为 YYYY-MM-DD');
    }

    // 现金流入（含充值与核销现金）
    final byChannel = db.select(
      'SELECT channel, SUM(amount_cents) AS s FROM payment_record '
      'WHERE store_id=? AND is_external=1 AND substr(created_at,1,10)=? GROUP BY channel',
      [storeId, d],
    );
    final cashIn = byChannel.fold<int>(0, (a, r) => a + intOf(r['s']));

    // 营业收入：核销时确认
    final revenue = intOf(db.select(
      "SELECT COALESCE(SUM(total_amount_cents),0) AS s FROM settlement "
      "WHERE store_id=? AND status='settled' AND substr(settled_at,1,10)=?",
      [storeId, d],
    ).first['s']);

    // 次数消耗
    final timesUsed = intOf(db.select(
      "SELECT COALESCE(SUM(times_used),0) AS t FROM settlement "
      "WHERE store_id=? AND status='settled' AND substr(settled_at,1,10)=?",
      [storeId, d],
    ).first['t']);

    // 充值与核销单数
    final rechargeCount = intOf(db.select(
      "SELECT COUNT(*) AS c FROM recharge_order WHERE store_id=? AND status='paid' "
      'AND substr(created_at,1,10)=?', [storeId, d],
    ).first['c']);
    final settleCount = intOf(db.select(
      "SELECT COUNT(*) AS c FROM settlement WHERE store_id=? AND status='settled' "
      'AND substr(settled_at,1,10)=?', [storeId, d],
    ).first['c']);

    // 当天新预约（按创建时间）
    final bookingCount = intOf(db.select(
      'SELECT COUNT(*) AS c FROM booking WHERE store_id=? AND substr(created_at,1,10)=?',
      [storeId, d],
    ).first['c']);

    // 明细：核销流水
    final items = db.select(
      'SELECT s.id, s.total_amount_cents, s.times_used, s.deposit_applied_cents, '
      's.cash_amount_cents, s.settled_at, b.order_no, b.customer_name, st.name AS studio_name '
      'FROM settlement s JOIN booking b ON b.id=s.booking_id '
      'JOIN studio st ON st.id=b.studio_id '
      "WHERE s.store_id=? AND s.status='settled' AND substr(s.settled_at,1,10)=? "
      'ORDER BY s.settled_at',
      [storeId, d],
    );

    return _ok({
      'date': d,
      'cashInCents': cashIn,
      'revenueCents': revenue,
      'timesUsed': timesUsed,
      'rechargeCount': rechargeCount,
      'settleCount': settleCount,
      'bookingCount': bookingCount,
      'byChannel': byChannel.map((r) => {
        'channel': r['channel'],
        'amountCents': intOf(r['s']),
      }).toList(),
      'items': items.map((r) => {
        'id': r['id'],
        'orderNo': r['order_no'],
        'customerName': r['customer_name'],
        'studioName': r['studio_name'],
        'revenueCents': intOf(r['total_amount_cents']),
        'timesUsed': intOf(r['times_used']),
        'depositAppliedCents': intOf(r['deposit_applied_cents']),
        'cashCents': intOf(r['cash_amount_cents']),
        'settledAt': r['settled_at'],
      }).toList(),
    });
  });

  // ---------------- 定金退还 / 没收 ----------------
  router.post('/api/v1/bookings/<id>/refund', (Request req, String id) async {
    final staff = store.validate(tokenFromCookies(req.headers['cookie']));
    if (staff == null) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final decision = (f['decision'] ?? '').trim();
    if (decision != 'refund' && decision != 'forfeit') {
      return _fail('bad_decision', 'decision 只能是 refund 或 forfeit');
    }

    final rows = db.select('SELECT * FROM booking WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return _fail('not_found', '预约不存在', status: 404);
    final b = rows.first;
    final deposit = intOf(b['deposit_paid_cents']);
    if (deposit <= 0) return _fail('no_deposit', '该预约没有已收定金', status: 409);
    if (b['status'] == 'cancelled' && decision == 'refund' &&
        db.select("SELECT 1 FROM audit_log WHERE action='booking.deposit_refund' AND entity_id=?",
            [id]).isNotEmpty) {
      return _fail('already_refunded', '定金已经退过了', status: 409);
    }

    final reason = (f['reason'] ?? '').trim();
    try {
      if (decision == 'refund') {
        await ctx.repoOf(req).refundDeposit(
              bookingId: id,
              operatorId: staff,
              reason: reason.isEmpty ? '按政策退还定金' : reason,
            );
      }
      db.execute(
        "UPDATE booking SET status='cancelled', cancel_reason=?, updated_at=? WHERE id=?",
        [
          decision == 'refund' ? '定金已退：${reason.isEmpty ? '按政策退还' : reason}' : '定金没收：${reason.isEmpty ? '客户违约' : reason}',
          ctx.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19),
          id,
        ],
      );
      TimesHold(db).release(id, now: ctx.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19));
      db.execute(
        'INSERT INTO audit_log (id, store_id, operator_id, action, entity_type, entity_id, '
        'before_json, after_json, terminal, created_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
        [
          'au${DateTime.now().microsecondsSinceEpoch}', storeId, staff,
          decision == 'refund' ? 'booking.deposit_refund' : 'booking.deposit_forfeit',
          'booking', id,
          jsonEncode({'depositCents': deposit}),
          jsonEncode({'decision': decision, 'reason': reason}),
          'web', ctx.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19),
        ],
      );
      return _ok({'id': id, 'decision': decision, 'amountCents': deposit});
    } on DomainException catch (e) {
      return _fail(e.code, e.message, status: 409);
    }
  });

  // ---------------- 审计日志 ----------------
  router.get('/api/v1/admin/audit', (Request req) {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final q = req.url.queryParameters;
    final page = int.tryParse(q['page'] ?? '1') ?? 1;
    final size = int.tryParse(q['pageSize'] ?? '20') ?? 20;
    final action = (q['action'] ?? '').trim();

    final where = StringBuffer('a.store_id = ?');
    final args = <Object>[storeId];
    if (action.isNotEmpty) { where.write(' AND a.action LIKE ?'); args.add('%$action%'); }

    final total = intOf(db.select(
      'SELECT COUNT(*) AS c FROM audit_log a WHERE $where', args,
    ).first['c']);
    final rows = db.select(
      'SELECT a.*, s.name AS staff_name FROM audit_log a '
      'LEFT JOIN staff s ON s.id=a.operator_id '
      'WHERE $where ORDER BY a.created_at DESC LIMIT ? OFFSET ?',
      [...args, size, (page - 1) * size],
    );

    return _ok({
      'total': total, 'page': page, 'pageSize': size,
      'items': rows.map((r) => {
        'id': r['id'],
        'action': r['action'],
        'entityType': r['entity_type'],
        'entityId': r['entity_id'],
        'staffName': r['staff_name'] ?? '系统',
        'before': r['before_json'],
        'after': r['after_json'],
        'createdAt': r['created_at'],
      }).toList(),
    });
  });

  // ---------------- 游客订单查询（订单号 + 手机号） ----------------
  router.post('/api/v1/orders/lookup', (Request req) async {
    final f = await readForm(req);
    final orderNo = (f['orderNo'] ?? '').trim().toUpperCase();
    final phone = (f['phone'] ?? '').trim();
    if (orderNo.isEmpty || !RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) {
      return _fail('bad_input', '请填写订单号和手机号');
    }

    final booking = db.select(
      'SELECT b.*, s.name AS studio_name FROM booking b JOIN studio s ON s.id=b.studio_id '
      'WHERE b.store_id=? AND UPPER(b.order_no)=? AND b.customer_phone=?',
      [storeId, orderNo, phone],
    );
    if (booking.isNotEmpty) {
      final b = booking.first;
      return _ok({
        'kind': 'studio',
        'orderNo': b['order_no'],
        'title': b['studio_name'],
        'startAt': b['start_at'],
        'endAt': b['end_at'],
        'amountCents': intOf(b['total_amount_cents']),
        'depositPaidCents': intOf(b['deposit_paid_cents']),
        'status': b['status'],
      });
    }

    final photo = db.select(
      'SELECT * FROM photo_order WHERE store_id=? AND UPPER(order_no)=? AND phone=?',
      [storeId, orderNo, phone],
    );
    if (photo.isNotEmpty) {
      final o = photo.first;
      return _ok({
        'kind': 'photo',
        'orderNo': o['order_no'],
        'title': o['service_name'] ?? '',
        'date': o['shoot_date'] ?? '',
        'amountCents': intOf(o['amount_cents']),
        'status': o['status'],
      });
    }

    final event = db.select(
      'SELECT o.*, e.name AS event_name, s.time_range FROM event_order o '
      'JOIN show_event e ON e.id=o.event_id JOIN show_slot s ON s.id=o.slot_id '
      'WHERE o.store_id=? AND UPPER(o.order_no)=? AND o.phone=?',
      [storeId, orderNo, phone],
    );
    if (event.isNotEmpty) {
      final o = event.first;
      return _ok({
        'kind': 'event',
        'orderNo': o['order_no'],
        'title': o['event_name'],
        'slotTime': o['time_range'],
        'voucherCode': o['voucher_code'],
        'amountCents': intOf(o['amount_cents']),
        'status': o['status'],
      });
    }

    // 不区分"订单不存在"和"手机号不对"，避免被枚举
    return _fail('not_found', '没查到这笔订单，请核对订单号和手机号', status: 404);
  });
}
