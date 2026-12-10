import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:studio_domain/studio_domain.dart';

import '../../core/app_context.dart';
import '../../core/parse.dart';
import '../../core/rate_limit.dart';
import '../../src/audit_text.dart';
import 'members.dart';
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

    // 加固：已核销入账的单不能退/没定金，否则 settlement 仍是 settled 而 booking 变
    // cancelled，看板收入会整笔消失（取消接口 api_module 已有同样约束）。
    final settled = db.select(
      "SELECT 1 FROM settlement WHERE booking_id=? AND status='settled' LIMIT 1", [id],
    ).isNotEmpty;
    if (settled) {
      return _fail('already_settled', '这单已经核销入账，不能退/没定金，请走到店退款流程', status: 409);
    }
    final reason = (f['reason'] ?? '').trim();
    try {
      if (decision == 'refund') {
        await ctx.repoOf(req).refundDeposit(
              bookingId: id,
              operatorId: staff,
              reason: reason.isEmpty ? '按政策退还定金' : reason,
            );
      } else {
        // 没收必须留账：DepositPolicy 靠 deposit_forfeited_cents 判断还能不能再退，
        // 不写的话「先没收、再全额退还」两次都会成功。
        db.execute('UPDATE booking SET deposit_forfeited_cents=? WHERE id=?', [deposit, id]);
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
        // 设备信息（登录类日志有值，其余为「未知」）
        'deviceName': (r['device_name'] ?? '').toString().isEmpty
            ? '未知'
            : r['device_name'],
        'osName': (r['os_name'] ?? '').toString().isEmpty ? '未知' : r['os_name'],
        'deviceModel':
            (r['device_model'] ?? '').toString().isEmpty ? '未知' : r['device_model'],
        // 人类可读：对象与详情（历史日志同样转换）
        'objectLabel': objectLabel(
          action: '${r['action']}',
          entityType: '${r['entity_type']}',
          entityId: '${r['entity_id'] ?? ''}',
          before: r['before_json'] as String?,
          after: r['after_json'] as String?,
        ),
        'detailText': detailText(
          action: '${r['action']}',
          entityType: '${r['entity_type']}',
          before: r['before_json'] as String?,
          after: r['after_json'] as String?,
        ),
      }).toList(),
    });
  });

  // ---------------- 顾客自助查询：手机号 + 取件码 ----------------
  // 不再用订单号查询。一个手机号下所有单据一次返回，前端「我的预约/订单」共用。
  router.post('/api/v1/orders/lookup', (Request req) async {
    final f = await readForm(req);
    final phone = (f['phone'] ?? '').trim();
    final pin = (f['pin'] ?? f['code'] ?? '').trim();
    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) {
      return _fail('bad_phone', '请输入正确的手机号');
    }
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      return _fail('bad_pin', '取件码是 4 位数字');
    }
    // 加固：4 位码只有 10^4 空间。此前该接口既无限流也无失败锁定（会员登录那边有），
    // 可并发枚举拿到他人的全部订单与个人资料。
    final limiter = RateLimiter(db);
    final ip = req.headers['cf-connecting-ip']?.trim() ?? '';
    final wIp = limiter.check('lookup:ip:$ip', maxHits: 10,
        window: const Duration(minutes: 10));
    if (wIp != null) {
      return _fail('too_frequent', '尝试太频繁，请 $wIp 秒后再试', status: 429);
    }
    final wPhone = limiter.check('lookup:phone:$phone', maxHits: 5,
        window: const Duration(minutes: 10));
    if (wPhone != null) {
      return _fail('too_frequent', '该手机号尝试太频繁，请 $wPhone 秒后再试', status: 429);
    }
    final m = verifyPickupCode(db, storeId, phone, pin);
    if (m == null) {
      // 记失败次数：连续 5 次锁 15 分钟，与会员登录同一套字段
      final m0 = memberOfPhone(db, storeId, phone);
      if (m0 != null) {
        final failed = intOf(m0['pin_failed']) + 1;
        if (failed >= 5) {
          db.execute(
            'UPDATE member SET pin_failed=0, pin_locked_until=? WHERE id=?',
            [
              DateTime.now().add(const Duration(minutes: 15))
                  .toIso8601String().replaceFirst('T', ' ').substring(0, 19),
              m0['id'],
            ],
          );
        } else {
          db.execute('UPDATE member SET pin_failed=? WHERE id=?', [failed, m0['id']]);
        }
      }
      // 不区分「没这个人」和「码不对」，避免被枚举
      return _fail('login_failed', '手机号或取件码不正确', status: 401);
    }

    final bookings = db.select(
      'SELECT b.*, s.name AS studio_name FROM booking b JOIN studio s ON s.id=b.studio_id '
      'WHERE b.store_id=? AND b.customer_phone=? ORDER BY b.start_at DESC LIMIT 100',
      [storeId, phone],
    );
    final photos = db.select(
      'SELECT * FROM photo_order WHERE store_id=? AND phone=? '
      'ORDER BY shoot_date DESC, created_at DESC LIMIT 100',
      [storeId, phone],
    );
    final events = db.select(
      'SELECT o.*, e.name AS event_name, e.event_date, s.time_range FROM event_order o '
      'JOIN show_event e ON e.id=o.event_id LEFT JOIN show_slot s ON s.id=o.slot_id '
      'WHERE o.store_id=? AND o.phone=? ORDER BY e.event_date DESC, o.created_at DESC LIMIT 100',
      [storeId, phone],
    );
    final recharges = db.select(
      'SELECT * FROM recharge_order WHERE store_id=? AND phone=? '
      'ORDER BY created_at DESC LIMIT 50',
      [storeId, phone],
    );
    final card = db.select('SELECT * FROM member_card WHERE member_id=?', [m['id']]);

    return _ok({
      'member': {
        'name': m['name'],
        'phone': m['phone'],
        'timesBalance': card.isEmpty ? 0 : intOf(card.first['times_balance']),
        'status': m['status'],
      },
      'bookings': bookings.map((b) => {
            'id': b['id'],
            'orderNo': b['order_no'],
            'title': b['studio_name'],
            'startAt': b['start_at'],
            'endAt': b['end_at'],
            'amountCents': intOf(b['total_amount_cents']),
            'depositPaidCents': intOf(b['deposit_paid_cents']),
            'status': b['status'],
          }).toList(),
      'photoOrders': photos.map((o) => {
            'id': o['id'],
            'orderNo': o['order_no'],
            'title': strOf(o['theme']).isEmpty ? strOf(o['service_name']) : o['theme'],
            'date': strOf(o['shoot_date']),
            'startTime': strOf(o['start_time']),
            'endTime': strOf(o['end_time']),
            'amountCents': intOf(o['amount_cents']),
            'paidAt': strOf(o['paid_at']),
            'paidNotifiedAt': strOf(o['paid_notified_at']),
            'status': o['status'],
          }).toList(),
      'eventOrders': events.map((o) => {
            'id': o['id'],
            'orderNo': o['order_no'],
            'title': o['event_name'],
            'date': strOf(o['event_date']),
            'slotTime': strOf(o['time_range']),
            'voucherCode': strOf(o['voucher_code']),
            'expectedShots': intOf(o['expected_shots']),
            'amountCents': intOf(o['amount_cents']),
            'isMutual': intOf(o['is_mutual']) == 1,
            'paidAt': strOf(o['paid_at']),
            'paidNotifiedAt': strOf(o['paid_notified_at']),
            'status': o['status'],
          }).toList(),
      'recharges': recharges.map((r) => {
            'id': r['id'],
            'orderNo': r['order_no'],
            'title': intOf(r['total_times']).toString() + ' 次卡',
            'amountCents': intOf(r['pay_cents']),
            'status': r['status'],
            'createdAt': strOf(r['created_at']),
          }).toList(),
    });
  });
}
