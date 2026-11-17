import 'package:sqlite3/sqlite3.dart';

import '../../src/audit.dart';

/// 轨道二（正片 / 场照）的统一入账。
///
/// 以前 track2 的 recordPayment 和 pay_module 的 settleOrder 各写一份，
/// 改口径容易漏改。现在都走这里。
class Track2Credit {
  Track2Credit(this.db, {required this.storeId});

  final Database db;
  final String storeId;

  static String _now() =>
      DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);

  /// 是否已收过款（幂等判断）
  bool alreadyPaid(String kind, String orderId) => db.select(
        "SELECT 1 FROM track2_payment WHERE order_kind=? AND order_id=? AND status='paid' LIMIT 1",
        [kind, orderId],
      ).isNotEmpty;

  /// 订单是否已取消
  bool orderCancelled(String kind, String orderId) {
    final t = kind == 'event' ? 'event_order' : 'photo_order';
    final r = db.select('SELECT status FROM $t WHERE id=?', [orderId]);
    return r.isEmpty || r.first['status'] == 'cancelled';
  }

  /// 写收款流水 + 推进订单状态（不动 track2_payment 之外的表）
  ///
  /// 返回 false 表示已收过款（幂等跳过）。
  bool credit({
    required String kind,
    required String orderId,
    required int amountCents,
    required String channel,
    String? transactionId,
    bool advanceStatus = true,
  }) {
    if (alreadyPaid(kind, orderId)) return false;

    final now = _now();
    db.execute(
      'INSERT INTO track2_payment (id, store_id, order_kind, order_id, amount_cents, '
      "channel, status, created_at) VALUES (?,?,?,?,?,?,'paid',?)",
      ['pay${DateTime.now().microsecondsSinceEpoch}', storeId, kind, orderId, amountCents,
       channel, now],
    );

    if (advanceStatus) {
      final table = kind == 'event' ? 'event_order' : 'photo_order';
      final next = kind == 'event' ? 'confirmed' : 'scheduled';
      db.execute(
        'UPDATE $table SET paid_at=?, pay_channel=?, '
        'status=CASE WHEN status=? THEN ? ELSE status END, updated_at=? WHERE id=?',
        [now, channel, 'pending', next, now, orderId],
      );
    }

    writeAudit(db,
        storeId: storeId,
        operatorId: null,
        action: '$kind.pay_success',
        entityType: kind == 'event' ? 'event_order' : 'photo_order',
        entityId: orderId,
        after: {
          'amountCents': amountCents,
          'channel': channel,
          'txn': transactionId ?? '',
        },
        terminal: 'api');
    return true;
  }
}
