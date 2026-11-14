import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../src/auth.dart';

/// 展会与名额的后台管理。
///
/// 删除一律先看有没有订单：有单的展会不会被删掉，只能关闭预约。
Response _ok(Object? data, {int status = 200}) => Response(
      status,
      body: jsonEncode({'ok': true, 'data': data}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Response _fail(String code, String msg, {int status = 400}) => Response(
      status,
      body: jsonEncode({'ok': false, 'error': {'code': code, 'message': msg}}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

int _i(Object? v) => (v is int) ? v : int.tryParse('${v ?? 0}') ?? 0;

/// 场照默认时段：每 25 分钟一档，一个时段只接 1 组。
/// 顺序按当天时间排列，sort_no 直接按下标。
const defaultSlotTimes = <String>[
  '9:30', '9:55', '10:20', '10:45', '11:10', '11:35', '12:00',
  '12:50', '13:15', '13:40', '14:05', '14:30', '14:55', '15:20', '15:45', '16:10', '16:35',
];
const defaultSlotCapacity = 1;

void mountEventAdminApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final storeId = ctx.storeId;

  bool isStaff(Request r) => store.validate(tokenFromCookies(r.headers['cookie'])) != null;
  String ts() => ctx.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);
  int count(String sql, List<Object> args) =>
      (db.select(sql, args).first['c'] as int?) ?? 0;

  // ---------------- 新增 / 编辑展会 ----------------
  router.post('/api/v1/admin/events', (Request req) async {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final name = (f['name'] ?? '').trim();
    final date = (f['date'] ?? '').trim();
    final endDate = ((f['endDate'] ?? '').trim().isEmpty ? date : (f['endDate'] ?? '').trim());
    if (name.isEmpty) return _fail('bad_name', '请填写展会名称');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      return _fail('bad_date', '请选择展会开始日期');
    }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(endDate)) {
      return _fail('bad_date', '请选择展会结束日期');
    }
    if (endDate.compareTo(date) < 0) {
      return _fail('bad_date', '结束日期不能早于开始日期');
    }

    final priceCents = (double.tryParse(f['pricePerShot'] ?? '') ?? 0) * 100;
    if (priceCents <= 0) return _fail('bad_price', '请填写每张单价');

    final id = (f['id'] ?? '').trim();
    if (id.isEmpty) {
      final newId = 'ev${DateTime.now().microsecondsSinceEpoch}';
      final withDefaults = (f['withDefaultSlots'] ?? '1') != '0';
      db.execute('BEGIN IMMEDIATE');
      try {
        db.execute(
          'INSERT INTO show_event (id, store_id, name, event_date, venue, city, open, '
          'price_per_shot_cents, end_date, created_at) VALUES (?,?,?,?,?,?,1,?,?,?)',
          [newId, storeId, name, date, f['venue'] ?? '', f['city'] ?? '',
           priceCents.round(), endDate, ts()],
        );
        if (withDefaults) {
          for (var i = 0; i < defaultSlotTimes.length; i++) {
            db.execute(
              'INSERT INTO show_slot (id, event_id, time_range, total, left_count, sort_no) '
              'VALUES (?,?,?,?,?,?)',
              [
                'sl${DateTime.now().microsecondsSinceEpoch}$i',
                newId,
                defaultSlotTimes[i],
                defaultSlotCapacity,
                defaultSlotCapacity,
                i + 1,
              ],
            );
          }
        }
        db.execute('COMMIT');
      } catch (e) {
        db.execute('ROLLBACK');
        return _fail('create_failed', '$e', status: 500);
      }
      return _ok({
        'id': newId,
        'slotCount': withDefaults ? defaultSlotTimes.length : 0,
      });
    }

    final exists = db.select('SELECT id FROM show_event WHERE id=? AND store_id=?', [id, storeId]);
    if (exists.isEmpty) return _fail('not_found', '展会不存在', status: 404);
    db.execute(
      'UPDATE show_event SET name=?, event_date=?, end_date=?, venue=?, city=?, '
      'price_per_shot_cents=? WHERE id=?',
      [name, date, endDate, f['venue'] ?? '', f['city'] ?? '', priceCents.round(), id],
    );
    return _ok({'id': id});
  });

  // ---------------- 开 / 关预约 ----------------
  router.post('/api/v1/admin/events/<id>/toggle', (Request req, String id) {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final rows = db.select('SELECT open FROM show_event WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return _fail('not_found', '展会不存在', status: 404);
    final next = _i(rows.first['open']) == 1 ? 0 : 1;
    db.execute('UPDATE show_event SET open=? WHERE id=?', [next, id]);
    return _ok({'id': id, 'open': next == 1});
  });

  // ---------------- 删除展会 ----------------
  router.post('/api/v1/admin/events/<id>/delete', (Request req, String id) {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final rows = db.select('SELECT name FROM show_event WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return _fail('not_found', '展会不存在', status: 404);

    final orders = count('SELECT COUNT(*) AS c FROM event_order WHERE event_id=?', [id]);
    if (orders > 0) {
      return _fail('has_orders', '该展会已有 $orders 个场照订单，不能删除，只能关闭预约',
          status: 409);
    }
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('DELETE FROM show_slot WHERE event_id=?', [id]);
      db.execute('DELETE FROM show_event WHERE id=?', [id]);
      db.execute('COMMIT');
    } catch (e) {
      db.execute('ROLLBACK');
      return _fail('delete_failed', '$e', status: 500);
    }
    return _ok({'id': id});
  });

  // ---------------- 新增时段 ----------------
  router.post('/api/v1/admin/events/<id>/slots', (Request req, String id) async {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final time = (f['time'] ?? '').trim();
    final total = int.tryParse(f['total'] ?? '') ?? 0;
    if (!RegExp(r'^\d{1,2}:\d{2}(\s*-\s*\d{1,2}:\d{2})?$').hasMatch(time)) {
      return _fail('bad_time', '时段格式应如 9:30 或 10:00-12:00');
    }
    if (total <= 0) return _fail('bad_total', '名额必须大于 0');

    final ev = db.select('SELECT id FROM show_event WHERE id=? AND store_id=?', [id, storeId]);
    if (ev.isEmpty) return _fail('not_found', '展会不存在', status: 404);

    final seq = count('SELECT COUNT(*) AS c FROM show_slot WHERE event_id=?', [id]) + 1;
    final newId = 'sl${DateTime.now().microsecondsSinceEpoch}';
    db.execute(
      'INSERT INTO show_slot (id, event_id, time_range, total, left_count, sort_no) '
      'VALUES (?,?,?,?,?,?)',
      [newId, id, time, total, total, seq],
    );
    return _ok({'id': newId});
  });

  // ---------------- 编辑时段（名额 / 时间） ----------------
  router.post('/api/v1/admin/slots/<slotId>', (Request req, String slotId) async {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);

    final rows = db.select(
      'SELECT s.*, e.store_id FROM show_slot s JOIN show_event e ON e.id=s.event_id WHERE s.id=?',
      [slotId],
    );
    if (rows.isEmpty) return _fail('not_found', '时段不存在', status: 404);
    final s = rows.first;
    if (s['store_id'] != storeId) return _fail('not_found', '时段不存在', status: 404);

    final total = int.tryParse(f['total'] ?? '') ?? _i(s['total']);
    if (total <= 0) return _fail('bad_total', '名额必须大于 0');

    // 已卖出 = 总数 - 剩余，总数不能改到比已卖出还小
    final sold = _i(s['total']) - _i(s['left_count']);
    if (total < sold) {
      return _fail('too_small', '已经卖出 $sold 个名额，总数不能小于 $sold', status: 409);
    }
    final left = total - sold;
    final time = (f['time'] ?? '').trim();

    db.execute(
      'UPDATE show_slot SET total=?, left_count=?, time_range=? WHERE id=?',
      [total, left, time.isEmpty ? s['time_range'] : time, slotId],
    );
    return _ok({'id': slotId, 'total': total, 'left': left});
  });

  // ---------------- 删除时段 ----------------
  router.post('/api/v1/admin/slots/<slotId>/delete', (Request req, String slotId) {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final rows = db.select(
      'SELECT s.id FROM show_slot s JOIN show_event e ON e.id=s.event_id '
      'WHERE s.id=? AND e.store_id=?',
      [slotId, storeId],
    );
    if (rows.isEmpty) return _fail('not_found', '时段不存在', status: 404);

    final orders = count('SELECT COUNT(*) AS c FROM event_order WHERE slot_id=?', [slotId]);
    if (orders > 0) {
      return _fail('has_orders', '该时段已有 $orders 个订单，不能删除，请把名额调小', status: 409);
    }
    db.execute('DELETE FROM show_slot WHERE id=?', [slotId]);
    return _ok({'id': slotId});
  });
}
