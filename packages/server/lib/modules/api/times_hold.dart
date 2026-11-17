import 'package:sqlite3/sqlite3.dart';

/// 次数冻结（A 方案）
///
/// 下单占次数 → 取消释放 → 核销转消耗。
/// 口径：批次 `remaining_times` 是「未消耗总数」，`held_times` 是其中被预约占住、
/// 不能给别人用的部分，**可用 = remaining_times - held_times**。
class TimesHold {
  TimesHold(this.db);
  final Database db;

  /// 某会员当前可用次数（扣掉被冻结的）
  int availableTimes(String memberId) {
    final r = db.select(
      "SELECT COALESCE(SUM(remaining_times - held_times),0) AS t FROM times_batch "
      "WHERE member_id=? AND status='active' AND remaining_times>0",
      [memberId],
    );
    return (r.first['t'] as int?) ?? 0;
  }

  /// 下单冻结：按「先到期先用」占用次数。次数不够返回 false。
  bool hold({
    required String storeId,
    required String bookingId,
    required String memberId,
    required int times,
    required String now,
  }) {
    if (times <= 0) return true;
    final rows = db.select(
      "SELECT id, remaining_times, held_times FROM times_batch "
      "WHERE member_id=? AND status='active' AND remaining_times - held_times > 0 "
      'ORDER BY expiry_date, id',
      [memberId],
    );

    final plan = <({String batchId, int take})>[];
    var left = times;
    for (final b in rows) {
      if (left <= 0) break;
      final free = (b['remaining_times'] as int) - (b['held_times'] as int);
      final take = left < free ? left : free;
      plan.add((batchId: b['id'] as String, take: take));
      left -= take;
    }
    if (left > 0) return false; // 不够，不落任何数据

    for (final p in plan) {
      db.execute(
        'INSERT INTO times_hold (id, store_id, booking_id, member_id, batch_id, times, '
        "status, created_at) VALUES (?,?,?,?,?,?,'held',?)",
        [
          'h${DateTime.now().microsecondsSinceEpoch}${plan.indexOf(p)}',
          storeId, bookingId, memberId, p.batchId, p.take, now,
        ],
      );
      // 条件更新：即使外部校验被绕过，也绝不把冻结数顶到超过剩余数
      db.execute(
        'UPDATE times_batch SET held_times = held_times + ? '
        'WHERE id=? AND remaining_times - held_times >= ?',
        [p.take, p.batchId, p.take],
      );
      if (db.updatedRows == 0) {
        throw StateError('冻结次数失败：批次 ${p.batchId} 可用次数不足');
      }
    }
    db.execute('UPDATE booking SET times_held=? WHERE id=?', [times, bookingId]);
    return true;
  }

  /// 取消订单：把冻结还回去
  void release(String bookingId, {required String now, String status = 'released'}) {
    final rows = db.select(
      "SELECT id, batch_id, times FROM times_hold WHERE booking_id=? AND status='held'",
      [bookingId],
    );
    for (final r in rows) {
      db.execute(
        'UPDATE times_batch SET held_times = MAX(held_times - ?, 0) WHERE id=?',
        [r['times'], r['batch_id']],
      );
    }
    db.execute(
      "UPDATE times_hold SET status=?, closed_at=? WHERE booking_id=? AND status='held'",
      [status, now, bookingId],
    );
    db.execute('UPDATE booking SET times_held=0 WHERE id=?', [bookingId]);
  }
}
