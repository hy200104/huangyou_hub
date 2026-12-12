import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/app_context.dart';
import '../../core/parse.dart';
import '../../core/anti_abuse.dart';
import '../../core/http.dart';
import '../../src/audit.dart';
import 'members.dart';
import '../pay/credit.dart';
import '../../src/auth.dart';

/// 轨道二：正片 / 场照
///
/// 与影棚模块**完全分离**：
///   * 自己的客户信息（不挂会员，不共享次卡）
///   * 自己的收款流水表 `track2_payment`（不进影棚的日结）
///   * 自己的统计口径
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



/// 把 "9:00" / "09:00" / "09:00:00" 统一成 HH:mm；不合法返回空串
String _normTime(Object? v) {
  final raw = (v as String?)?.trim() ?? '';
  if (raw.length < 4) return '';
  final parts = raw.split(':');
  if (parts.length < 2) return '';
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return '';
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

/// 两个 HH:mm 之间的时长（小时，支持半小时）。结束 <= 开始返回 null
double? _timeSpanHours(String start, String end) {
  final sh = int.parse(start.substring(0, 2));
  final sm = int.parse(start.substring(3, 5));
  final eh = int.parse(end.substring(0, 2));
  final em = int.parse(end.substring(3, 5));
  final mins = (eh * 60 + em) - (sh * 60 + sm);
  if (mins <= 0) return null;
  return mins / 60;
}
String _now() => DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);
String _date() => DateTime.now().toIso8601String().substring(0, 10);

void mountTrack2Api(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final storeId = ctx.storeId;

  bool authed(Request r) => store.validate(tokenFromCookies(r.headers['cookie'])) != null;

  Response guard(Request req, Response Function() body) =>
      authed(req) ? body() : _fail('unauthorized', '未登录或会话已过期', status: 401);

  String orderNo(String prefix) {
    final d = DateTime.now();
    final stamp = '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
    final seq = (DateTime.now().microsecondsSinceEpoch % 900 + 100).toString();
    // 末尾随机码：单据号不再可枚举
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = DateTime.now().microsecondsSinceEpoch;
    final tail = List.generate(4, (i) => alphabet[(r >> (i * 5)) % alphabet.length]).join();
    return '$prefix$stamp$seq-$tail';
  }

  String voucher() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = DateTime.now().microsecondsSinceEpoch;
    return List.generate(5, (i) => alphabet[(r >> (i * 3)) % alphabet.length]).join();
  }


  // ================= 展会 =================
  router.get('/api/v1/track2/events', (Request req) {
    final events = db.select(
      'SELECT * FROM show_event WHERE store_id=? AND open=1 ORDER BY event_date', [storeId],
    );
    return _ok(events.map((e) {
      final slots = db.select(
        'SELECT * FROM show_slot WHERE event_id=? ORDER BY sort_no', [e['id']],
      );
      return {
        'id': e['id'],
        'name': e['name'],
        'date': e['event_date'],
        'endDate': strOf(e['end_date'] ?? e['event_date']),
        'venue': strOf(e['venue']),
        'city': strOf(e['city']),
        'pricePerShotCents': intOf(e['price_per_shot_cents']),
        'slots': slots
            .map((s) => {
                  'id': s['id'],
                  'date': strOf(s['slot_date'] ?? e['event_date']),
                  'time': s['time_range'],
                  'total': intOf(s['total']),
                  'left': intOf(s['left_count']),
                })
            .toList(),
      };
    }).toList());
  });

  router.get('/api/v1/track2/events/all', (Request req) => guard(req, () {
        final events = db.select('SELECT * FROM show_event WHERE store_id=?', [storeId]);
        return _ok(events.map((e) {
          final slots = db.select(
              'SELECT * FROM show_slot WHERE event_id=? ORDER BY slot_date, sort_no', [e['id']]);
          return {
            'id': e['id'],
            'name': e['name'],
            'date': e['event_date'],
            'endDate': strOf(e['end_date'] ?? e['event_date']),
            'venue': strOf(e['venue']),
            'city': strOf(e['city']),
            'open': intOf(e['open']) == 1,
            'pricePerShotCents': intOf(e['price_per_shot_cents']),
            'slots': slots
                .map((s) => {
                      'id': s['id'],
                      'date': strOf(s['slot_date'] ?? e['event_date']),
                      'time': s['time_range'],
                      'total': intOf(s['total']),
                      'left': intOf(s['left_count']),
                    })
                .toList(),
          };
        }).toList());
      }));

  router.post('/api/v1/track2/events/<id>/slots/<slotId>', (Request req, String id, String slotId) async {
    if (!authed(req)) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final left = int.tryParse(f['left'] ?? '');
    if (left == null) return _fail('bad_request', 'left 必须是数字');
    final s = db.select('SELECT * FROM show_slot WHERE id=? AND event_id=?', [slotId, id]);
    if (s.isEmpty) return _fail('not_found', '时段不存在', status: 404);
    final total = intOf(s.first['total']);
    final clamp = left.clamp(0, total);
    db.execute('UPDATE show_slot SET left_count=? WHERE id=?', [clamp, slotId]);
    return _ok({'left': clamp});
  });

  // ================= 正片订单 =================
  router.post('/api/v1/track2/photo-orders', (Request req) async {
    final f = await readForm(req);

    final name = (f['customerName'] ?? '').trim();
    final phone = (f['phone'] ?? '').trim();
    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) {
      return _fail('bad_phone', '手机号格式不正确');
    }
    if (name.isEmpty) return _fail('bad_name', '请填写联系人');
    final abuse2 = AntiAbuse(db).checkOrder(
        req: req, phone: phone, table: 'photo_order', maxPending: 10);
    if (abuse2 != null) return _fail('too_frequent', abuse2, status: 429);
    // 正片按小时计价：单价（默认 ¥80/小时）× 小时数
    final unitCents = intOf(
      configOf(db, 'photo_price_cents')?.trim().isNotEmpty == true
          ? int.tryParse(configOf(db, 'photo_price_cents')!.trim())
          : 8000,
    );
    if (unitCents <= 0) {
      return _fail('no_price', '正片单价还没设置，请先到后台设置', status: 409);
    }
    // 拍摄时段：自定义起止时间（14:00-17:00），时长由区间算出来
    final startTime = _normTime(f['startTime'] ?? f['start_time']);
    final endTime = _normTime(f['endTime'] ?? f['end_time']);
    double hours;
    if (startTime.isNotEmpty && endTime.isNotEmpty) {
      final span = _timeSpanHours(startTime, endTime);
      if (span == null) {
        return _fail('bad_time', '结束时间要晚于开始时间');
      }
      if (span < 0.5) return _fail('bad_time', '拍摄时长至少 30 分钟');
      if (span > 12) return _fail('bad_time', '单次预约最长 12 小时');
      hours = span;
    } else {
      // 老接口兼容：只传 hours
      hours = (int.tryParse((f['hours'] ?? '2').trim()) ?? 0).toDouble();
      if (hours < 1 || hours > 12) {
        return _fail('bad_hours', '拍摄时长需在 1–12 小时之间');
      }
    }
    final priceCents = (unitCents * hours).round();
    final qq = (f['wechat'] ?? '').trim();
    if (qq.isEmpty) return _fail('bad_qq', '请填写 QQ');

    // 拍摄日期：必填、格式正确、不能是过去（以前接口层完全不校验）
    final dateStr = (f['date'] ?? '').trim();
    final shootDate = DateTime.tryParse(dateStr);
    if (dateStr.isEmpty || shootDate == null) {
      return _fail('bad_date', '请选择拍摄日期');
    }
    final today = DateTime.now();
    final todayOnly = DateTime(today.year, today.month, today.day);
    if (DateTime(shootDate.year, shootDate.month, shootDate.day).isBefore(todayOnly)) {
      return _fail('bad_date', '不能预约过去的日期');
    }
    // 主题必填
    final theme = (f['theme'] ?? '').trim();
    if (theme.isEmpty) return _fail('bad_theme', '请填写拍摄主题');
    // 时段归类：有具体时间就按开始时间推，没有就沿用传入值
    var period = (f['period'] ?? 'afternoon').trim();
    if (startTime.isNotEmpty) {
      final h = int.tryParse(startTime.split(':').first) ?? 14;
      period = h < 12 ? 'morning' : (h < 18 ? 'afternoon' : 'evening');
    }
    if (!['morning', 'afternoon', 'evening'].contains(period)) {
      return _fail('bad_period', '时段不合法');
    }
    final scene = (f['scene'] ?? 'indoor').trim();
    if (!['indoor', 'outdoor', 'both'].contains(scene)) {
      return _fail('bad_scene', '场景不合法');
    }

    final id = 'po${DateTime.now().microsecondsSinceEpoch}';
    final no = orderNo('PH');
    final amount = priceCents;
    db.execute(
      'INSERT INTO photo_order (id, order_no, store_id, service_name, '
      'customer_name, phone, wechat, theme, scene, shoot_date, period, costume, hours, '
      'start_time, end_time, amount_cents, status, created_at, updated_at) '
      'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        id, no, storeId, strOf(configOf(db, 'photo_service_name') ?? '正片拍摄'),
        name, phone, qq, theme, scene, dateStr, period,
        f['costume'], hours, startTime, endTime, amount, 'pending', _now(), _now(),
      ],
    );
    writeAudit(db,
        storeId: storeId,
        operatorId: null,
        action: 'photo_order.create',
        entityType: 'photo_order',
        entityId: id,
        after: {'orderNo': no, 'amountCents': amount, 'hours': hours, 'source': 'web'},
        terminal: 'web');
    // 任何下单的手机号都自动获得会员身份与取件码
    final mem = ensureMember(db, storeId: storeId, phone: phone, name: name, now: _now(), source: 'track2');
    return _ok({
      'id': id, 'orderNo': no, 'amountCents': amount,
      'hours': hours, 'unitPriceCents': unitCents, 'status': 'pending',
      'startTime': startTime, 'endTime': endTime, 'period': period,
      'pickupCode': mem.pin, 'isNewMember': mem.isNew,
    });
  });

  router.get('/api/v1/track2/photo-orders', (Request req) {
    final q = req.url.queryParameters;
    final page = int.tryParse(q['page'] ?? '1') ?? 1;
    final size = int.tryParse(q['pageSize'] ?? '20') ?? 20;
    final status = q['status'] ?? '';
    final kw = (q['keyword'] ?? '').trim();

    return guard(req, () {
      final where = StringBuffer('o.store_id = ?');
      final args = <Object>[storeId];
      if (status.isNotEmpty) { where.write(' AND o.status = ?'); args.add(status); }
      if (kw.isNotEmpty) {
        where.write(' AND (o.order_no LIKE ? OR o.customer_name LIKE ? OR o.phone LIKE ?)');
        args..add('%$kw%')..add('%$kw%')..add('%$kw%');
      }
      final total = intOf(db.select(
        'SELECT COUNT(*) AS c FROM photo_order o WHERE $where', args,
      ).first['c']);
      final rows = db.select(
        'SELECT o.* FROM photo_order o '
        'WHERE $where ORDER BY o.created_at DESC LIMIT ? OFFSET ?',
        [...args, size, (page - 1) * size],
      );
      return _ok({
        'total': total, 'page': page, 'pageSize': size,
        'items': rows.map((r) => {
          'id': r['id'],
          'orderNo': r['order_no'],
          'serviceName': strOf(r['service_name']),
          'hours': doubleOf(r['hours']),

          'customerName': r['customer_name'],
          'phone': r['phone'],
          'theme': strOf(r['theme']),
          'date': strOf(r['shoot_date']),
          'period': strOf(r['period']),
          'startTime': strOf(r['start_time']),
          'endTime': strOf(r['end_time']),
          'amountCents': intOf(r['amount_cents']),
          'paidAt': strOf(r['paid_at']),
          'payChannel': strOf(r['pay_channel']),
          'paidNotifiedAt': strOf(r['paid_notified_at']),
          'status': r['status'],
          'adminRemark': strOf(r['admin_remark']),
          'createdAt': r['created_at'],
        }).toList(),
      });
    });
  });


  // ---------------- 确认收款（正片 / 场照）----------------
  // 下单只是「待确认」，店家收到钱后才写收款流水，收入统计才会计入
  Future<Response> collectPayment(Request req, String id, String kind) async {
    if (!authed(req)) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final channel = (f['channel'] ?? 'wechat').trim();
    if (!['wechat', 'alipay', 'cash'].contains(channel)) {
      return _fail('bad_channel', '收款方式不合法');
    }

    if (kind == 'photo') {
      final rows = db.select('SELECT * FROM photo_order WHERE id=? AND store_id=?', [id, storeId]);
      if (rows.isEmpty) return _fail('not_found', '订单不存在', status: 404);
      final amount = intOf(rows.first['amount_cents']);
      final status = strOf(rows.first['status']);
      if (status == 'cancelled') return _fail('cancelled', '订单已取消，不能收款', status: 409);
      if (Track2Credit(db, storeId: storeId).alreadyPaid('photo', id) ||
          strOf(rows.first['paid_at']).isNotEmpty) {
        return _fail('already_paid', '这单已经收过款了', status: 409);
      }
      Track2Credit(db, storeId: storeId).credit(
        kind: 'photo', orderId: id, amountCents: amount, channel: channel);
      writeAudit(db,
          storeId: storeId,
          operatorId: SessionStore(db).validate(tokenFromCookies(req.headers['cookie'])),
          action: 'photo.collect',
          entityType: 'photo_order',
          entityId: id,
          after: {'amountCents': amount, 'channel': channel});
      return _ok({'id': id, 'amountCents': amount, 'channel': channel, 'paidAt': _now()});
    }

    final rows = db.select('SELECT * FROM event_order WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return _fail('not_found', '订单不存在', status: 404);
    final amount = intOf(rows.first['amount_cents']);
    final isMutual = intOf(rows.first['is_mutual']) == 1;
    final status = strOf(rows.first['status']);
    if (status == 'cancelled') return _fail('cancelled', '订单已取消，不能收款', status: 409);
    if (isMutual) {
      // 互勉 0 元：不产生收款流水，只标记已确认
      db.execute('UPDATE event_order SET paid_at=NULL, status=?, updated_at=? WHERE id=?',
          [status == 'pending' ? 'confirmed' : status, _now(), id]);
      return _ok({'id': id, 'amountCents': 0, 'mutual': true});
    }
    if (Track2Credit(db, storeId: storeId).alreadyPaid('event', id) ||
        strOf(rows.first['paid_at']).isNotEmpty) {
      return _fail('already_paid', '这单已经收过款了', status: 409);
    }
    Track2Credit(db, storeId: storeId).credit(
      kind: 'event', orderId: id, amountCents: amount, channel: channel);
    writeAudit(db,
        storeId: storeId,
        operatorId: SessionStore(db).validate(tokenFromCookies(req.headers['cookie'])),
        action: 'event.collect',
        entityType: 'event_order',
        entityId: id,
        after: {'amountCents': amount, 'channel': channel});
    return _ok({'id': id, 'amountCents': amount, 'channel': channel, 'paidAt': _now()});
  }


  // ---------------- 顾客声明「我已完成付款」（公开，靠手机号校验）----------------
  Future<Response> notifyPaid(Request req, String id, String kind) async {
    final f = await readForm(req);
    final phone = (f['phone'] ?? '').trim();
    final table = kind == 'event' ? 'event_order' : 'photo_order';
    final rows = db.select('SELECT * FROM $table WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return _fail('not_found', '订单不存在', status: 404);
    final row = rows.first;
    if (row['status'] == 'cancelled') return _fail('cancelled', '订单已取消', status: 409);
    if ((row['phone'] as String?) != phone) {
      return _fail('bad_phone', '手机号和订单不一致', status: 403);
    }
    if (strOf(row['paid_at']).isNotEmpty) {
      return _ok({'alreadyConfirmed': true, 'message': '店家已确认收款'});
    }
    if (strOf(row['paid_notified_at']).isEmpty) {
      db.execute('UPDATE $table SET paid_notified_at=?, updated_at=? WHERE id=?',
          [_now(), _now(), id]);
    }
    return _ok({'notified': true});
  }

  router.post('/api/v1/track2/photo-orders/<id>/notify-paid',
      (Request req, String id) => notifyPaid(req, id, 'photo'));

  router.post('/api/v1/track2/photo-orders/<id>/status', (Request req, String id) async {
    if (!authed(req)) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final status = f['status'] ?? '';
    if (!['pending', 'scheduled', 'completed', 'cancelled'].contains(status)) {
      return _fail('bad_status', '状态不合法');
    }
    if (status == 'cancelled') {
      final pay = db.select('SELECT paid_at FROM photo_order WHERE id=? AND store_id=?', [id, storeId]);
      if (pay.isNotEmpty && strOf(pay.first['paid_at']).isNotEmpty) {
        return _fail('has_payment', '这单已经收款，请先退款，退款会自动取消订单', status: 409);
      }
    }
    db.execute('UPDATE photo_order SET status=?, updated_at=? WHERE id=? AND store_id=?',
        [status, _now(), id, storeId]);
    return _ok({'id': id, 'status': status});
  });

  router.post('/api/v1/track2/photo-orders/<id>/collect',
      (Request req, String id) => collectPayment(req, id, 'photo'));

  router.post('/api/v1/track2/photo-orders/<id>/remark', (Request req, String id) async {
    if (!authed(req)) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    db.execute('UPDATE photo_order SET admin_remark=?, updated_at=? WHERE id=?',
        [f['remark'] ?? '', _now(), id]);
    return _ok({'id': id});
  });

  // ================= 场照订单 =================
  router.post('/api/v1/track2/event-orders', (Request req) async {
    final f = await readForm(req);
    final name = (f['customerName'] ?? '').trim();
    final phone = (f['phone'] ?? '').trim();
    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) {
      return _fail('bad_phone', '手机号格式不正确');
    }
    if (name.isEmpty) return _fail('bad_name', '请填写联系人');
    final abuse1 = AntiAbuse(db).checkOrder(req: req, phone: phone, table: 'event_order');
    if (abuse1 != null) return _fail('too_frequent', abuse1, status: 429);

    // 一次下单可含多天多个时段：items=[{"slotId":"..","shots":1}, ...]
    // 兼容旧参数：只传 slotId + expectedShots 时视为单条
    // 每条：时段 + 该天角色 + 张数（1-99 的整数，缺省 4）
    final want = <({String slotId, String series, int shots})>[];
    final topSeries = (f['series'] ?? '').trim();
    final rawItems = (f['items'] ?? '').trim();
    if (rawItems.isNotEmpty) {
      List<dynamic> parsed;
      try {
        parsed = jsonDecode(rawItems) as List<dynamic>;
      } catch (_) {
        return _fail('bad_items', '提交内容格式不正确');
      }
      for (final e in parsed) {
        if (e is! Map) return _fail('bad_items', '提交内容格式不正确');
        final sid = (e['slotId'] ?? '').toString().trim();
        final series = (e['series'] ?? topSeries).toString().trim();
        final rawShots = e['shots'];
        final sh = rawShots == null || '${rawShots}'.trim().isEmpty
            ? 4
            : int.tryParse('${rawShots}'.trim());
        if (sid.isEmpty) return _fail('bad_items', '缺少时段');
        if (series.isEmpty) return _fail('bad_series', '请填写每天的拍摄角色');
        if (sh == null || sh < 1 || sh > 99) {
          return _fail('bad_shots', '拍摄张数需为 1-99 的整数');
        }
        want.add((slotId: sid, series: series, shots: sh));
      }
    } else {
      final sid = (f['slotId'] ?? '').trim();
      if (sid.isEmpty) return _fail('bad_items', '请选择拍摄时段');
      if (topSeries.isEmpty) return _fail('bad_series', '请填写拍摄角色');
      final rawShots = (f['expectedShots'] ?? '').trim();
      final sh = rawShots.isEmpty ? 4 : int.tryParse(rawShots);
      if (sh == null || sh < 1 || sh > 99) {
        return _fail('bad_shots', '拍摄张数需为 1-99 的整数');
      }
      want.add((slotId: sid, series: topSeries, shots: sh));
    }
    if (want.isEmpty) return _fail('bad_items', '请至少选择一个时段');
    if (want.length > 20) return _fail('too_many_items', '一次最多选择 20 个时段');
    final seen = <String>{};
    for (final it in want) {
      if (!seen.add(it.slotId)) return _fail('dup_slot', '同一个时段只能选一次');
      if (it.series.trim().isEmpty) return _fail('bad_series', '请填写每天的拍摄角色');
      if (it.shots < 1 || it.shots > 99) {
        return _fail('bad_shots', '拍摄张数需为 1-99 的整数');
      }
    }

    final mutual = (f['mutual'] ?? '') == '1' || (f['mutual'] ?? '').toLowerCase() == 'true';

    String? eventId;
    var unitPrice = 0;
    final lines = <({String slotId, String series, String date, String time, int shots, int cents})>[];
    for (final it in want) {
      final s = db.select('SELECT * FROM show_slot WHERE id=?', [it.slotId]);
      if (s.isEmpty) return _fail('not_found', '时段不存在', status: 404);
      final sid = s.first['event_id'] as String;
      eventId ??= sid;
      if (sid != eventId) return _fail('cross_event', '一次只能预约同一个展会的时段');

      final evOpen = db.select('SELECT open FROM show_event WHERE id=?', [sid]);
      if (evOpen.isEmpty || intOf(evOpen.first['open']) != 1) {
        return _fail('event_closed', '该展会已结束报名', status: 409);
      }
      if (intOf(s.first['left_count']) <= 0) {
        return _fail('sold_out',
            '${strOf(s.first['slot_date'])} ${strOf(s.first['time_range'])} 已满', status: 409);
      }
      final ev = db.select('SELECT price_per_shot_cents FROM show_event WHERE id=?', [sid]);
      unitPrice = intOf(ev.first['price_per_shot_cents']);
      final cents = mutual ? 0 : unitPrice * it.shots;
      lines.add((
        slotId: it.slotId,
        series: it.series,
        date: strOf(s.first['slot_date']),
        time: strOf(s.first['time_range']),
        shots: it.shots,
        cents: cents,
      ));
    }
    if (!mutual && unitPrice <= 0) {
      return _fail('no_price', '该展会还没设置每张单价，请联系店家', status: 409);
    }

    final totalShots = lines.fold<int>(0, (a, l) => a + l.shots);
    final totalCents = lines.fold<int>(0, (a, l) => a + l.cents);
    final id = 'eo${DateTime.now().microsecondsSinceEpoch}';
    final code = voucher();
    final eventOrderNo = orderNo('EV');

    db.execute('BEGIN IMMEDIATE');
    try {
      for (final l in lines) {
        db.execute(
            'UPDATE show_slot SET left_count = left_count - 1 WHERE id=? AND left_count > 0',
            [l.slotId]);
        if (db.updatedRows == 0) {
          db.execute('ROLLBACK');
          return _fail('sold_out', '${l.date} ${l.time} 已满', status: 409);
        }
      }
      db.execute(
        'INSERT INTO event_order (id, order_no, voucher_code, store_id, event_id, slot_id, '
        'customer_name, phone, cos_name, series, expected_shots, remark, amount_cents, '
        'is_mutual, status, created_at, updated_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [
          id, eventOrderNo, code, storeId, eventId, lines.first.slotId,
          name, phone, f['cosName'], lines.first.series, totalShots, f['remark'],
          totalCents, mutual ? 1 : 0, 'pending', _now(), _now(),
        ],
      );
      var seq = 0;
      for (final l in lines) {
        seq++;
        db.execute(
          'INSERT INTO event_order_item (id, order_id, slot_id, slot_date, time_range, '
          'series, expected_shots, amount_cents, created_at) VALUES (?,?,?,?,?,?,?,?,?)',
          ['eoi${id}-${seq}', id, l.slotId, l.date, l.time, l.series, l.shots, l.cents,
           _now()],
        );
      }
      db.execute('COMMIT');
    } catch (e) {
      db.execute('ROLLBACK');
      return _fail('create_failed', '$e', status: 500);
    }

    // 场照注册的会员昵称用 CN（cosName），QQ 只是联系方式，不能当昵称
    final cn = (f['cosName'] ?? '').trim();
    final mem = ensureMember(db, storeId: storeId, phone: phone,
        name: cn.isNotEmpty ? cn : name, now: _now(), source: 'track2');
    return _ok({
      'id': id, 'orderNo': eventOrderNo, 'voucherCode': code,
      'amountCents': totalCents, 'status': 'pending', 'isMutual': mutual,
      'unitPriceCents': unitPrice, 'shots': totalShots,
      'slotTime': lines.first.time,
      'lines': lines
          .map((l) => {
                'slotId': l.slotId, 'date': l.date, 'time': l.time,
                'series': l.series, 'shots': l.shots, 'amountCents': l.cents,
              })
          .toList(),
      'pickupCode': mem.pin, 'isNewMember': mem.isNew,
    });
  });

  router.get('/api/v1/track2/event-orders', (Request req) {
    final q = req.url.queryParameters;
    final page = int.tryParse(q['page'] ?? '1') ?? 1;
    final size = int.tryParse(q['pageSize'] ?? '20') ?? 20;
    final status = q['status'] ?? '';
    final kw = (q['keyword'] ?? '').trim();

    return guard(req, () {
      final where = StringBuffer('o.store_id = ?');
      final args = <Object>[storeId];
      if (status.isNotEmpty) { where.write(' AND o.status = ?'); args.add(status); }
      if (kw.isNotEmpty) {
        where.write(' AND (o.order_no LIKE ? OR o.customer_name LIKE ? OR o.cos_name LIKE ?)');
        args..add('%$kw%')..add('%$kw%')..add('%$kw%');
      }
      final total = intOf(db.select(
        'SELECT COUNT(*) AS c FROM event_order o WHERE $where', args,
      ).first['c']);
      final rows = db.select(
        'SELECT o.*, e.name AS event_name, s.time_range FROM event_order o '
        'JOIN show_event e ON e.id=o.event_id JOIN show_slot s ON s.id=o.slot_id '
        'WHERE $where ORDER BY o.created_at DESC LIMIT ? OFFSET ?',
        [...args, size, (page - 1) * size],
      );
      return _ok({
        'total': total, 'page': page, 'pageSize': size,
        'items': rows.map((r) => {
          'id': r['id'],
          'orderNo': r['order_no'],
          'voucherCode': r['voucher_code'],
          'eventName': r['event_name'],
          'slotTime': r['time_range'],
          // 多天多时段：把明细汇总给后台看
          'slotSummary': db
              .select(
                'SELECT slot_date, time_range, series, expected_shots '
                'FROM event_order_item WHERE order_id=? ORDER BY slot_date, time_range',
                [r['id']],
              )
              .map((x) {
                final d = strOf(x['slot_date']);
                final ds = d.length >= 10 ? d.substring(5) : d;
                final se = strOf(x['series']);
                return '$ds ${strOf(x['time_range'])}'
                    '${se.isEmpty ? '' : ' · $se'}'
                    '（${intOf(x['expected_shots'])} 张）';
              })
              .join(' / '),
          'lineCount': intOf(db.select(
                'SELECT COUNT(*) AS c FROM event_order_item WHERE order_id=?', [r['id']],
              ).first['c']),
          'customerName': r['customer_name'],
          'phone': r['phone'],
          'cosName': strOf(r['cos_name']),
          'series': strOf(r['series']),
          'expectedShots': intOf(r['expected_shots']),
          'amountCents': intOf(r['amount_cents']),
          'isMutual': intOf(r['is_mutual']) == 1,
          'paidAt': strOf(r['paid_at']),
          'payChannel': strOf(r['pay_channel']),
          'paidNotifiedAt': strOf(r['paid_notified_at']),
          'status': r['status'],
          'adminRemark': strOf(r['admin_remark']),
          'createdAt': r['created_at'],
        }).toList(),
      });
    });
  });

  router.post('/api/v1/track2/event-orders/<id>/notify-paid',
      (Request req, String id) => notifyPaid(req, id, 'event'));

  router.post('/api/v1/track2/event-orders/<id>/status', (Request req, String id) async {
    if (!authed(req)) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final status = f['status'] ?? '';
    if (!['pending', 'confirmed', 'completed', 'cancelled'].contains(status)) {
      return _fail('bad_status', '状态不合法');
    }
    final row = db.select('SELECT * FROM event_order WHERE id=?', [id]);
    if (row.isEmpty) return _fail('not_found', '订单不存在', status: 404);

    // 已收款的单不能直接取消：钱收了又取消，账就乱了。先退款再取消。
    if (status == 'cancelled' && strOf(row.first['paid_at']).isNotEmpty) {
      return _fail('has_payment', '这单已经收款，请先在支付里退款，退款会自动取消订单', status: 409);
    }

    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('UPDATE event_order SET status=?, updated_at=? WHERE id=?', [status, _now(), id]);
      // 取消时把名额还回去，避免"取消后名额永久占用"
      if (status == 'cancelled' && row.first['status'] != 'cancelled') {
        final items = db.select('SELECT slot_id FROM event_order_item WHERE order_id=?', [id]);
        if (items.isEmpty) {
          db.execute('UPDATE show_slot SET left_count = left_count + 1 WHERE id=?',
              [row.first['slot_id']]);
        } else {
          for (final it in items) {
            db.execute('UPDATE show_slot SET left_count = left_count + 1 WHERE id=?',
                [it['slot_id']]);
          }
        }
      } else if (status != 'cancelled' && row.first['status'] == 'cancelled') {
        // 加固：取消作废后又恢复，必须把还回去的名额重新占用，否则
        // 「取消→恢复」反复几次就能把时段容量无限抬高（现场超员）。
        final items = db.select('SELECT slot_id FROM event_order_item WHERE order_id=?', [id]);
        final slots = items.isEmpty
            ? <Object?>[row.first['slot_id']]
            : items.map((e) => e['slot_id']).toList();
        for (final sid in slots) {
          db.execute(
              'UPDATE show_slot SET left_count = left_count - 1 WHERE id=? AND left_count > 0',
              [sid]);
        }
      }
      db.execute('COMMIT');
    } catch (e) {
      db.execute('ROLLBACK');
      return _fail('update_failed', '$e', status: 500);
    }
    return _ok({'id': id, 'status': status});
  });

  router.post('/api/v1/track2/event-orders/<id>/collect',
      (Request req, String id) => collectPayment(req, id, 'event'));

  router.post('/api/v1/track2/event-orders/<id>/remark', (Request req, String id) async {
    if (!authed(req)) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    db.execute('UPDATE event_order SET admin_remark=?, updated_at=? WHERE id=?',
        [f['remark'] ?? '', _now(), id]);
    return _ok({'id': id});
  });

  // ================= 轨道二独立统计 =================
  router.get('/api/v1/track2/overview', (Request req) => guard(req, () {
        final today = _date();
        final month = today.substring(0, 7);
        int count(String table, String where, List<Object> args) =>
            intOf(db.select('SELECT COUNT(*) AS c FROM $table WHERE $where', args).first['c']);

        final photoTotal = count('photo_order', 'store_id=?', [storeId]);
        final eventTotal = count('event_order', 'store_id=?', [storeId]);
        final pending = count('photo_order', "store_id=? AND status='pending'", [storeId]) +
            count('event_order', "store_id=? AND status='pending'", [storeId]);
        final todayCount =
            count('photo_order', "store_id=? AND status!='cancelled' AND substr(created_at,1,10)=?", [storeId, today]) +
            count('event_order', "store_id=? AND status!='cancelled' AND substr(created_at,1,10)=?", [storeId, today]);
        // 只算「收款成功 且 订单没被取消」的钱。
        // 以前只看收款流水，取消了订单钱还挂在收入里，账就不对了。
        int income(String like) => intOf(db.select(
              '''
              SELECT COALESCE(SUM(t.amount_cents),0) AS s FROM track2_payment t
              LEFT JOIN event_order e ON t.order_kind='event' AND e.id=t.order_id
              LEFT JOIN photo_order p ON t.order_kind='photo' AND p.id=t.order_id
              WHERE t.store_id=? AND t.status='paid'
                AND substr(t.created_at,1,10) LIKE ?
                AND COALESCE(e.status,'') != 'cancelled'
                AND COALESCE(p.status,'') != 'cancelled'
              ''',
              [storeId, like],
            ).first['s']);

        final todayIncome = income(today);
        final monthIncome = income('$month%');
        final totalIncome = income('%');

        return _ok({
          'photoOrders': photoTotal,
          'eventOrders': eventTotal,
          'pending': pending,
          'todayOrders': todayCount,
          'todayIncomeCents': todayIncome,
          'monthIncomeCents': monthIncome,
          'totalIncomeCents': totalIncome,
          'ledger': 'track2_payment', // 独立账本，不进影棚日结
        });
      }));
}
