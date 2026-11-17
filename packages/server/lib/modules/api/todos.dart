import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/app_context.dart';
import '../../core/parse.dart';
import '../../src/auth.dart';

/// 后台「待办事项」：把三条业务线的待处理单据汇到一处。
///
/// 分成四组，互相不混：
///   棚子（影棚预约） · 正片 · 场照 · 会员充值
/// 另外单独一栏「待退款」放支付异常（钱到了但单子已取消）。
void mountTodoApi(Router router, AppContext ctx) {
  final db = ctx.db;
  final storeId = ctx.storeId;
  final store = SessionStore(db);
  String? staffOf(Request req) => store.validate(tokenFromCookies(req.headers['cookie']));

  String nowStr() =>
      ctx.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);

  router.get('/api/v1/admin/todos', (Request req) {
    final staff = staffOf(req);
    if (staff == null) return _err('unauthorized', '未登录', status: 401);

    // ---------- 棚子：还没核销的预约 ----------
    final studioRows = db.select(
      'SELECT b.*, s.name AS studio_name FROM booking b '
      'JOIN studio s ON s.id=b.studio_id '
      "WHERE b.store_id=? AND b.status IN ('draft','pending_deposit','confirmed','arrived') "
      'ORDER BY b.start_at ASC LIMIT 50',
      [storeId],
    );
    final now = nowStr();
    final studioItems = studioRows.map((r) {
      final start = (r['start_at'] as String?) ?? '';
      final overdue = start.isNotEmpty && start.compareTo(now) < 0;
      final deposit = intOf(r['deposit_paid_cents']);
      final amount = intOf(r['total_amount_cents']);
      return {
        'id': r['id'],
        'orderNo': r['order_no'],
        'customerName': r['customer_name'],
        'phone': r['customer_phone'] ?? '',
        'when': start,
        'endAt': r['end_at'],
        'title': r['studio_name'],
        'amountCents': amount,
        'paidCents': deposit,
        'unpaidCents': amount - deposit,
        'status': r['status'],
        'overdue': overdue,
        'note': deposit > 0 ? '已收定金 ¥${(deposit / 100).toStringAsFixed(0)}' : '未收款',
      };
    }).toList();

    // ---------- 正片：待确认的单 ----------
    final photoRows = db.select(
      "SELECT * FROM photo_order WHERE store_id=? AND status='pending' "
      'ORDER BY shoot_date ASC, created_at DESC LIMIT 50',
      [storeId],
    );
    final photoItems = photoRows.map((r) {
      final paid = strOf(r['paid_at']).isNotEmpty;
      return {
        'id': r['id'],
        'orderNo': r['order_no'],
        'customerName': r['customer_name'],
        'phone': r['phone'] ?? '',
        'when': strOf(r['start_time']).isNotEmpty && strOf(r['end_time']).isNotEmpty
            ? '${r['shoot_date']} ${r['start_time']}–${r['end_time']}'
            : '${r['shoot_date']} ${_periodLabel(r['period'])}',
        'title': strOf(r['theme']).isEmpty ? strOf(r['service_name']) : r['theme'],
        'amountCents': intOf(r['amount_cents']),
        'paidCents': paid ? intOf(r['amount_cents']) : 0,
        'unpaidCents': paid ? 0 : intOf(r['amount_cents']),
        'status': r['status'],
        'paid': paid,
        'paidNotifiedAt': strOf(r['paid_notified_at']),
        'overdue': false,
        'note': paid
            ? '顾客已付款，待你确认收款'
            : (strOf(r['paid_notified_at']).isNotEmpty ? '顾客说已付，待核对' : '未收款'),
      };
    }).toList();

    // ---------- 场照：待确认的单 ----------
    final eventRows = db.select(
      'SELECT eo.*, e.name AS event_name, e.event_date, sl.time_range '
      'FROM event_order eo '
      'JOIN show_event e ON e.id=eo.event_id '
      'LEFT JOIN show_slot sl ON sl.id=eo.slot_id '
      "WHERE eo.store_id=? AND eo.status='pending' "
      'ORDER BY e.event_date ASC, sl.sort_no ASC LIMIT 50',
      [storeId],
    );
    final eventItems = eventRows.map((r) {
      final paid = strOf(r['paid_at']).isNotEmpty;
      final mutual = intOf(r['is_mutual']) == 1;
      return {
        'id': r['id'],
        'orderNo': r['order_no'],
        'customerName': r['customer_name'],
        'phone': r['phone'] ?? '',
        'when': '${r['event_date']} ${r['time_range'] ?? ''}'.trim(),
        'title': r['event_name'],
        'amountCents': intOf(r['amount_cents']),
        'paidCents': paid ? intOf(r['amount_cents']) : 0,
        'unpaidCents': paid ? 0 : intOf(r['amount_cents']),
        'status': r['status'],
        'paid': paid,
        'isMutual': mutual,
        'paidNotifiedAt': strOf(r['paid_notified_at']),
        'overdue': false,
        'note': mutual
            ? '互勉合作 · 不收费'
            : (paid
                ? '顾客已付款，待你确认收款'
                : (strOf(r['paid_notified_at']).isNotEmpty ? '顾客说已付，待核对' : '未收款')),
      };
    }).toList();

    // ---------- 会员充值：待确认到账 ----------
    final rechargeRows = db.select(
      "SELECT * FROM recharge_order WHERE store_id=? AND status='pending' "
      'ORDER BY created_at ASC LIMIT 50',
      [storeId],
    );
    final rechargeItems = rechargeRows.map((r) => {
          'id': r['id'],
          'orderNo': r['order_no'],
          'customerName': strOf(r['contact_name']).isNotEmpty
              ? r['contact_name']
              : strOf(r['phone']),
          'phone': r['phone'] ?? '',
          'when': r['created_at'],
          'title': '${r['total_times']} 次卡',
          'amountCents': intOf(r['pay_cents']),
          'paidCents': 0,
          'unpaidCents': intOf(r['pay_cents']),
          'status': r['status'],
          'note': '到账后点「确认到账」才会加次数',
        }).toList();

    // ---------- 待退款：钱到了但单据不认 ----------
    final anomalyRows = db.select(
      "SELECT * FROM pay_intent WHERE store_id=? AND status='paid' "
      "AND COALESCE(anomaly,'') != '' ORDER BY paid_at DESC LIMIT 20",
      [storeId],
    );
    final anomalyItems = anomalyRows.map((r) => {
          'id': r['id'],
          'orderNo': r['out_trade_no'],
          'customerName': r['order_kind'] == 'event' ? '场照订单' : '正片订单',
          'phone': '',
          'when': r['paid_at'] ?? '',
          'title': r['channel'],
          'amountCents': intOf(r['amount_cents']),
          'paidCents': intOf(r['amount_cents']),
          'unpaidCents': 0,
          'status': 'anomaly',
          'note': r['anomaly'] == 'paid_after_cancel'
              ? '订单已取消但收到付款，需要退款'
              : '支付异常，需要人工处理',
        }).toList();

    final groups = [
      {
        'kind': 'studio',
        'title': '棚子预约',
        'hint': '还没核销的预约，按拍摄时间排',
        'link': '/admin/studio',
        'items': studioItems,
      },
      {
        'kind': 'photo',
        'title': '正片订单',
        'hint': '提交后等你确认档期与收款',
        'link': '/admin/photo-event',
        'items': photoItems,
      },
      {
        'kind': 'event',
        'title': '场照订单',
        'hint': '展会预约，等你确认',
        'link': '/admin/photo-event',
        'items': eventItems,
      },
      {
        'kind': 'recharge',
        'title': '会员充值',
        'hint': '收到钱后点确认到账才加次数',
        'link': '/admin/member',
        'items': rechargeItems,
      },
      {
        'kind': 'anomaly',
        'title': '待退款',
        'hint': '支付成功但单据已失效，需要退钱',
        'link': '/admin/photo-event',
        'items': anomalyItems,
      },
    ];

    final counts = {
      'studio': studioItems.length,
      'photo': photoItems.length,
      'event': eventItems.length,
      'recharge': rechargeItems.length,
      'anomaly': anomalyItems.length,
    };
    final total = counts.values.fold<int>(0, (a, b) => a + b);

    return _json({
      'counts': counts,
      'total': total,
      'generatedAt': now,
      'groups': groups,
    });
  });
}


String _periodLabel(Object? v) => switch (v) {
      'morning' => '上午',
      'afternoon' => '下午',
      'evening' => '晚上',
      _ => '',
    };

Response _json(Object data) => Response.ok(
      jsonEncode({'ok': true, 'data': data}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Response _err(String code, String message, {int status = 400}) => Response(
      status,
      body: jsonEncode({
        'ok': false,
        'error': {'code': code, 'message': message},
      }),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
