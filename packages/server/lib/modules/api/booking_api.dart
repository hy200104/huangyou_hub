import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:studio_domain/studio_domain.dart';

import '../../core/app_context.dart';
import '../../core/parse.dart';
import '../../core/anti_abuse.dart';
import '../../core/http.dart';
import '../../src/auth.dart';
import 'members.dart';
import 'times_hold.dart';

/// 影棚预约 + 核销的 JSON 接口。
///
/// 关键规则（与账务口径一致）：
///   * 下单**不扣次数**，只做时段占用校验
///   * 核销才扣次数、才确认营业收入
///   * 定金优惠边界由 DepositPolicy 统一处理，这里不重复实现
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


void mountBookingApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final hold = TimesHold(db);
  final storeId = ctx.storeId;

  bool isStaff(Request r) => store.validate(tokenFromCookies(r.headers['cookie'])) != null;
  String nowStr() => ctx.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);

  // ---------------- 某天某棚已占用的时段 ----------------
  router.get('/api/v1/bookings/busy', (Request req) {
    final q = req.url.queryParameters;
    final studioId = q['studioId'] ?? '';
    final date = q['date'] ?? '';
    if (studioId.isEmpty || date.isEmpty) return _fail('bad_request', '缺少 studioId 或 date');

    // 已取消的不占位
    final rows = db.select(
      'SELECT start_at, end_at FROM booking WHERE store_id=? AND studio_id=? '
      "AND substr(start_at,1,10)=? AND status != 'cancelled' ORDER BY start_at",
      [storeId, studioId, date],
    );
    return _ok(rows
        .map((r) => {
              'start': (r['start_at'] as String).substring(11, 16),
              'end': (r['end_at'] as String).substring(11, 16),
            })
        .toList());
  });

  // ---------------- 手机号查会员（下单时判断能否用次数） ----------------
  router.get('/api/v1/bookings/member-by-phone', (Request req) {
    final phone = (req.url.queryParameters['phone'] ?? '').trim();
    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) return _fail('bad_phone', '手机号格式不正确');
    final rows = db.select('SELECT * FROM member WHERE store_id=? AND phone=?', [storeId, phone]);
    if (rows.isEmpty) return _ok({'isMember': false, 'timesBalance': 0, 'batches': []});
    final m = rows.first;
    final batches = db.select(
      "SELECT * FROM times_batch WHERE member_id=? AND status='active' AND remaining_times>0 "
      'ORDER BY expiry_date',
      [m['id']],
    );
    return _ok({
      'isMember': true,
      'memberId': m['id'],
      'name': m['name'],
      'status': m['status'],
      'timesBalance': batches.fold<int>(0, (a, b) => a + (intOf(b['remaining_times']) - intOf(b['held_times']))),
      'nearestExpiry': batches.isEmpty ? null : batches.first['expiry_date'],
    });
  });

  // ---------------- 下单 ----------------
  router.post('/api/v1/bookings', (Request req) async {
    final f = await readForm(req);
    final studioId = (f['studioId'] ?? '').trim();
    final date = (f['date'] ?? '').trim();
    final start = (f['start'] ?? '').trim();
    final hours = double.tryParse(f['hours'] ?? '2') ?? 2;
    final serviceId = (f['serviceItemId'] ?? '').trim();
    final name = (f['customerName'] ?? '').trim();
    final phone = (f['phone'] ?? '').trim();

    if (studioId.isEmpty || date.isEmpty || start.isEmpty) {
      return _fail('bad_request', '请选择影棚、日期和时段');
    }
    if (name.isEmpty) return _fail('bad_name', '请填写联系人');
    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) {
      return _fail('bad_phone', '手机号格式不正确');
    }
    // 防滥用：同号/同 IP 频率 + 待处理单上限
    final abuse = AntiAbuse(db).checkOrder(
        req: req, phone: phone, table: 'booking',
        phoneColumn: 'customer_phone', maxPending: 0);
    if (abuse != null) return _fail('too_frequent', abuse, status: 429);

    DateTime startAt;
    try {
      startAt = DateTime.parse('$date $start:00');
    } catch (_) {
      return _fail('bad_date', '日期或时间格式不正确');
    }
    if (startAt.isBefore(ctx.now().subtract(const Duration(minutes: 1)))) {
      return _fail('past', '不能预约过去的时间');
    }
    final endAt = startAt.add(Duration(minutes: (hours * 60).round()));

    // 影棚按「2 小时一档」出租，价格就是影棚自己的每档价
    final studioRow = db.select(
      'SELECT price_per_hour_cents FROM studio WHERE id=? AND store_id=?', [studioId, storeId],
    );
    if (studioRow.isEmpty) return _fail('not_found', '影棚不存在', status: 404);
    final unit = intOf(studioRow.first['price_per_hour_cents']);
    if (unit <= 0) return _fail('no_price', '该影棚还没设置价格，请先到后台设置', status: 409);
    // 按「档」计价：一档 2 小时，所以时长必须是 2 的整数倍
    if (hours % 2 != 0 || hours <= 0) {
      return _fail('bad_hours', '时长必须是 2 小时的整数倍（一档 2 小时）');
    }
    final amount = (unit * (hours ~/ 2)).round();

    // 时段冲突：同棚、未取消、区间有交集就拒绝
    final clash = db.select(
      'SELECT order_no, start_at, end_at FROM booking WHERE store_id=? AND studio_id=? '
      "AND status != 'cancelled' AND start_at < ? AND end_at > ? LIMIT 1",
      [storeId, studioId, endAt.toIso8601String().replaceFirst('T', ' ').substring(0, 19),
       startAt.toIso8601String().replaceFirst('T', ' ').substring(0, 19)],
    );
    if (clash.isNotEmpty) {
      final c = clash.first;
      return _fail('slot_taken',
          '该时段已被占用（${(c['start_at'] as String).substring(11, 16)}-'
          '${(c['end_at'] as String).substring(11, 16)}）', status: 409);
    }

    // 支付方式：在线支付 或 会员卡（扣次数）
    final payMethod = (f['payMethod'] ?? 'online').trim();
    if (payMethod != 'online' && payMethod != 'times_card') {
      return _fail('bad_pay_method', '支付方式只能是 在线支付 或 会员卡');
    }
    final mode = f['mode'] == 'full' ? SettleMode.full : SettleMode.depositBalance;
    final depositYuan = double.tryParse(f['deposit'] ?? '') ?? 0;
    final depositCents = mode == SettleMode.full ? 0 : (depositYuan * 100).round();
    if (mode == SettleMode.depositBalance && depositCents <= 0) {
      return _fail('bad_deposit', '定金金额必须大于 0');
    }
    if (mode == SettleMode.depositBalance && depositCents >= amount) {
      return _fail('bad_deposit', '定金不能大于等于总价，请改用全款');
    }

    // 手机号是会员就自动挂上（方便后续用次数核销）
    final memberRow = db.select(
      'SELECT id, status FROM member WHERE store_id=? AND phone=?', [storeId, phone],
    );
    final memberId = memberRow.isEmpty ? null : memberRow.first['id'] as String;

    // 会员卡支付必须已经开卡，且可用次数足够（可用 = 未消耗 - 已被预约冻结）
    if (payMethod == 'times_card') {
      if (memberId == null) {
        return _fail('need_member', '选择会员卡支付时，该手机号还不是会员，请先开卡', status: 409);
      }
      final unitsNeeded = hours ~/ 2;
      final avail = hold.availableTimes(memberId);
      if (avail < unitsNeeded) {
        return _fail('not_enough_times',
            '会员卡可用 $avail 次，不够本次 $unitsNeeded 档（其他预约已占用部分次数）',
            status: 409);
      }
    }

    try {
      final id = ctx.repoOf(req).createBooking(
            studioId: studioId,
            customerName: name,
            startAt: startAt,
            endAt: endAt,
            listAmountCents: amount,
            mode: mode,
            depositRequiredCents: depositCents,
            memberId: memberId,
            customerPhone: phone,
            serviceItemId: serviceId,
          );
      // 支付方式不是 repository 关心的业务，这里直接落库
      db.execute('UPDATE booking SET pay_method=? WHERE id=?', [payMethod, id]);

      // 会员卡：立刻冻结次数，避免同一批次数被多张订单重复占用
      if (payMethod == 'times_card' && memberId != null) {
        final okHold = hold.hold(
          storeId: storeId,
          bookingId: id,
          memberId: memberId,
          times: hours ~/ 2,
          now: nowStr(),
        );
        if (!okHold) {
          // 理论上前面已校验过，这里兜底：撤单
          db.execute("UPDATE booking SET status='cancelled', cancel_reason=? WHERE id=?",
              ['次数冻结失败', id]);
          return _fail('not_enough_times', '会员卡次数不足，请重新下单', status: 409);
        }
      }
      // 任何下单的手机号都自动获得会员身份与取件码（不充值也是会员）
      final mem = ensureMember(db, storeId: storeId, phone: phone, name: name, now: nowStr(), source: 'studio');
      if (memberId == null) {
        db.execute('UPDATE booking SET member_id=? WHERE id=?', [mem.memberId, id]);
      }
      final row = db.select('SELECT order_no, deposit_refund_deadline FROM booking WHERE id=?', [id]).first;
      return _ok({
        'id': id,
        'orderNo': row['order_no'],
        'pickupCode': mem.pin,
        'isNewMember': mem.isNew,
        'amountCents': amount,
        'depositRequiredCents': depositCents,
        'refundDeadline': row['deposit_refund_deadline'],
        'payMethod': payMethod,
        'memberId': memberId,
      });
    } on DomainException catch (e) {
      return _fail(e.code, e.message, status: 409);
    }
  });

  // ---------------- 预约详情（核销页要用） ----------------
  router.get('/api/v1/bookings/<id>', (Request req, String id) {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final rows = db.select(
      'SELECT b.*, s.name AS studio_name, m.name AS member_name, m.phone AS member_phone '
      'FROM booking b JOIN studio s ON s.id=b.studio_id '
      'LEFT JOIN member m ON m.id=b.member_id WHERE b.id=?',
      [id],
    );
    if (rows.isEmpty) return _fail('not_found', '预约不存在', status: 404);
    final b = rows.first;

    var times = 0;
    var batches = <Map<String, Object?>>[];
    if (b['member_id'] != null) {
      final bs = db.select(
        "SELECT * FROM times_batch WHERE member_id=? AND status='active' AND remaining_times>0 "
        'ORDER BY expiry_date',
        [b['member_id']],
      );
      times = bs.fold<int>(0, (a, x) => a + (intOf(x['remaining_times']) - intOf(x['held_times'])));
      batches = bs.map((x) => {
        'id': x['id'],
        'remainingTimes': intOf(x['remaining_times']) - intOf(x['held_times']),
        'unitValueCents': intOf(x['unit_value_cents']),
        'expiryDate': x['expiry_date'],
      }).toList();
    }
    final settled = db.select('SELECT id FROM settlement WHERE booking_id=?', [id]).isNotEmpty;

    return _ok({
      'id': b['id'],
      'orderNo': b['order_no'],
      'studioName': b['studio_name'],
      'memberName': b['member_name'],
      'memberPhone': b['member_phone'],
      'customerName': b['customer_name'],
      'customerPhone': b['customer_phone'],
      'startAt': b['start_at'],
      'endAt': b['end_at'],
      'settleMode': b['settle_mode'],
      'payMethod': b['pay_method'] ?? 'online',
      'listAmountCents': intOf(b['list_amount_cents']),
      'depositPaidCents': intOf(b['deposit_paid_cents']),
      'status': b['status'],
      'settled': settled,
      'timesHeld': intOf(b['times_held']),
      'timesBalance': times,
      'batches': batches,
    });
  });

  // ---------------- 核销 ----------------
  router.post('/api/v1/bookings/<id>/settle', (Request req, String id) async {
    final staff = store.validate(tokenFromCookies(req.headers['cookie']));
    if (staff == null) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);

    final rows = db.select('SELECT * FROM booking WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return _fail('not_found', '预约不存在', status: 404);
    final b = rows.first;
    if (b['status'] == 'cancelled') return _fail('cancelled', '已取消的预约不能核销', status: 409);
    if (db.select('SELECT id FROM settlement WHERE booking_id=?', [id]).isNotEmpty) {
      return _fail('already_settled', '该预约已核销', status: 409);
    }

    // 二选一：用次数核销，或收现金核销，不能混用
    final method = (f['method'] ?? '').trim();
    if (method != 'times' && method != 'cash') {
      return _fail('bad_method', '请选择核销方式：用次数 或 收现金');
    }

    final listAmount = intOf(b['list_amount_cents']);
    final depositPaid = intOf(b['deposit_paid_cents']);
    final memberId = b['member_id'] as String?;

    var batches = <TimesBatch>[];
    if (memberId != null) {
      // 可用次数 = 剩余 - 冻结（本单自己的冻结要还给它，否则会算少）
      final bs = db.select(
        "SELECT *, (remaining_times - held_times + COALESCE("
        "  (SELECT SUM(times) FROM times_hold WHERE booking_id=? AND batch_id=times_batch.id "
        "   AND status='held'), 0)) AS usable "
        "FROM times_batch WHERE member_id=? AND status='active' "
        'AND (remaining_times - held_times + COALESCE('
        "  (SELECT SUM(times) FROM times_hold WHERE booking_id=? AND batch_id=times_batch.id "
        "   AND status='held'), 0)) > 0 ORDER BY expiry_date",
        [id, memberId, id],
      );
      batches = bs
          .map((x) => TimesBatch(
                id: x['id'] as String,
                memberId: memberId,
                totalTimes: intOf(x['total_times']),
                remainingTimes: intOf(x['usable']),
                unitValueCents: intOf(x['unit_value_cents']),
                expiryDate: DateTime.parse(x['expiry_date'] as String),
                status: BatchStatus.active,
              ))
          .toList();
    }

    var timesNeeded = 0;
    var cashCents = 0;
    var bookAmount = listAmount; // 记入营业额的金额
    var depositApplied = depositPaid;

    if (method == 'times') {
      if (memberId == null) {
        return _fail('no_member', '该预约没有绑定会员，不能用次数核销', status: 409);
      }
      if (depositPaid > 0) {
        return _fail('has_deposit',
            '该预约已收定金 ¥${(depositPaid / 100).toStringAsFixed(2)}，请先退定金或改用现金核销',
            status: 409);
      }
      // 默认扣「本单下单时冻结的档数」，允许店员手动改。
      // 以前默认 1，导致订 2 档只扣 1 次（白送次数）。
      final heldTimes = intOf(b['times_held']);
      var want = int.tryParse(f['timesNeeded'] ?? '') ?? (heldTimes > 0 ? heldTimes : 1);
      if (want <= 0) want = heldTimes > 0 ? heldTimes : 1;

      final preview = SettlementEngine.preview(SettlementRequest(
        listAmountCents: listAmount,
        mode: b['settle_mode'] == 'full' ? SettleMode.full : SettleMode.depositBalance,
        today: ctx.now(),
        batches: batches,
        depositPaidCents: 0,
        timesNeeded: want,
      ));
      if (preview.shortfallTimes > 0) {
        return _fail('not_enough_times',
            '次数不够：需要 $want 次，只剩 ${preview.availableTimes} 次', status: 409);
      }
      timesNeeded = want;
      cashCents = 0;
      depositApplied = 0;
      // 次卡核销不计入营业额：钱在充值时已收，这里只是消费次数
      bookAmount = 0;
    } else {
      cashCents = listAmount - depositPaid;
      if (cashCents < 0) {
        return _fail('overpaid', '定金已超过总价，请先处理定金差额', status: 409);
      }
      timesNeeded = 0;
      depositApplied = depositPaid;
      bookAmount = listAmount;
    }

    try {
      final r = await ctx.repoOf(req).settle(SettlementRequest(
            listAmountCents: bookAmount,
            mode: b['settle_mode'] == 'full' ? SettleMode.full : SettleMode.depositBalance,
            today: ctx.now(),
            batches: batches,
            depositPaidCents: depositApplied,
            depositAppliedCents: depositApplied,
            timesNeeded: timesNeeded,
            cashAmountCents: cashCents,
            timesCountsAsRevenue: method == 'cash',
            
            bookingId: id,
            memberId: memberId,
            customerName: b['customer_name'] as String,
            customerPhone: b['customer_phone'] as String?,
            payChannel: PayChannel.fromDb(f['channel'] ?? 'cash'),
          ));

      db.execute("UPDATE booking SET status='served', updated_at=? WHERE id=?", [nowStr(), id]);
      db.execute(
        'INSERT INTO audit_log (id, store_id, operator_id, action, entity_type, entity_id, '
        'before_json, after_json, terminal, created_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
        [
          'au${DateTime.now().microsecondsSinceEpoch}', storeId, staff,
          'booking.settle', 'booking', id,
          jsonEncode({'status': b['status']}),
          jsonEncode({
            'timesUsed': r.timesUsed,
            'cashCents': r.cashAmountCents,
            'revenueCents': r.totalAmountCents,
          }),
          'web', nowStr(),
        ],
      );

      // 次数已从 remaining_times 扣掉，这里把该单的冻结转成「已消耗」，
      // 否则 held_times 会虚占、可用次数算少
      if (timesNeeded > 0) {
        hold.release(id, now: nowStr(), status: 'consumed');
      }

      return _ok({
        'method': method,
        'timesUsed': r.timesUsed,
        'timesValueCents': r.timesValueCents,
        'cashAmountCents': r.cashAmountCents,
        'revenueCents': r.totalAmountCents,
        'depositAppliedCents': r.depositAppliedCents,
      });
    } on DomainException catch (e) {
      return _fail(e.code, e.message, status: 409);
    }
  });
}
