import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import 'package:studio_domain/studio_domain.dart';

import 'sqlite_loader.dart';
import 'util.dart';

/// 本地 SQLite 实现。直接使用 docs/schema.sql 建表，不做 ORM 映射——
/// schema 已经是经过验证的权威定义，多一层映射只会多一处出错的地方。
class LocalRepository implements StudioRepository {
  LocalRepository(
    this.db, {
    required this.storeId,
    required this.operatorId,
    this.terminal = 'desk-01',
    this.policy = DepositPolicy.standard,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    ensureSqliteLoaded();
  }

  final Database db;
  final String storeId;
  final String operatorId;
  final String terminal;
  final DepositPolicy policy;

  /// 时间源。测试可注入固定时间，生产用系统时钟。
  final DateTime Function() _clock;

  // ==========================================================
  // 会员卡
  // ==========================================================
  @override
  Future<MemberCard> loadCard(String memberId) async {
    final m = db.select('SELECT name FROM member WHERE id = ?', [memberId]);
    if (m.isEmpty) {
      throw DomainException('member_not_found', '找不到会员 $memberId');
    }
    return MemberCard(
      memberId: memberId,
      memberName: m.first['name'] as String,
      batches: _batchesOf(memberId),
    );
  }

  List<TimesBatch> _batchesOf(String memberId) {
    final rows = db.select(
      'SELECT * FROM times_batch WHERE member_id = ? '
      'ORDER BY expiry_date, id',
      [memberId],
    );
    return rows.map(_toBatch).toList();
  }

  TimesBatch _toBatch(Row r) {
    final scope = r['scope_json'] as String?;
    return TimesBatch(
      id: r['id'] as String,
      memberId: r['member_id'] as String,
      totalTimes: r['total_times'] as int,
      remainingTimes: r['remaining_times'] as int,
      unitValueCents: r['unit_value_cents'] as int,
      expiryDate: DateTime.parse(r['expiry_date'] as String),
      scopeServiceIds: scope == null
          ? null
          : (jsonDecode(scope) as List).cast<String>().toSet(),
      status: switch (r['status'] as String) {
        'active' => BatchStatus.active,
        'exhausted' => BatchStatus.exhausted,
        'expired' => BatchStatus.expired,
        _ => BatchStatus.voided,
      },
    );
  }

  // ==========================================================
  // 充值
  // ==========================================================
  @override
  Future<RechargeDraft> recharge({
    required String memberId,
    required RechargePlan plan,
    required PayChannel channel,
    required String operatorId,
    DateTime? now,
    String? idempotencyKey,
  }) async {
    final at = now ?? _clock();

    // 幂等：同一键已成功落单，直接返回同一结果，不重复开卡加次数
    if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
      final existing = _draftByIdempotency(idempotencyKey);
      if (existing != null) return existing;
    }

    final orderId = newId();
    final draft = RechargeMath.build(
      memberId: memberId,
      rechargeOrderId: orderId,
      plan: plan,
      createdAt: at,
    );

    try {
      _tx(() {
        _ensureCard(memberId);

        db.execute(
          'INSERT INTO recharge_order (id, order_no, store_id, member_id, plan_id, '
          'pay_cents, total_times, unit_value_cents, expiry_date, pay_channel, '
          'status, operator_id, created_at, idempotency_key) '
          'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
          [
            orderId,
            orderNo('R', at, _nextSeq('R', at)),
            storeId,
            memberId,
            _planExists(plan.id) ? plan.id : null,
            draft.payCents,
            draft.times,
            draft.unitValueCents,
            fmtDate(draft.expiryDate),
            channel.dbValue,
            'paid',
            operatorId,
            fmtDateTime(at),
            idempotencyKey == null || idempotencyKey.isEmpty ? null : idempotencyKey,
          ],
        );

      final batchId = newId();
      db.execute(
        'INSERT INTO times_batch (id, member_id, recharge_order_id, total_times, '
        'remaining_times, unit_value_cents, expiry_date, scope_json, status, created_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?)',
        [
          batchId,
          memberId,
          orderId,
          draft.times,
          draft.times,
          draft.unitValueCents,
          fmtDate(draft.expiryDate),
          null,
          'active',
          fmtDateTime(at),
        ],
      );

      final after = _bumpCard(
        memberId,
        delta: draft.times,
        lifetimeDelta: draft.payCents,
        at: at,
      );

      _insertTxn(
        memberId: memberId,
        change: draft.times,
        after: after,
        valueCents: draft.payCents,
        bizType: 'recharge',
        bizId: orderId,
        batchId: batchId,
        at: at,
      );

      _insertPayment(
        bizType: 'recharge',
        bizId: orderId,
        stage: 'prepaid',
        channel: channel.dbValue,
        amountCents: draft.payCents,
        isExternal: true,
        at: at,
      );
      });
    } on SqliteException catch (_) {
      // 并发双击：唯一索引挡下第二个请求，把先落库那单返回给前端
      final existing = idempotencyKey == null || idempotencyKey.isEmpty
          ? null
          : _draftByIdempotency(idempotencyKey);
      if (existing != null) return existing;
      rethrow;
    }

    return draft;
  }

  /// 按幂等键找回已有充值单，还原成与首次返回一致的草稿
  RechargeDraft? _draftByIdempotency(String key) {
    final rows = db.select(
      'SELECT id, member_id, pay_cents, total_times, unit_value_cents, expiry_date '
      'FROM recharge_order WHERE store_id=? AND idempotency_key=?',
      [storeId, key],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return RechargeDraft(
      memberId: r['member_id'] as String,
      rechargeOrderId: r['id'] as String,
      payCents: r['pay_cents'] as int,
      times: r['total_times'] as int,
      unitValueCents: r['unit_value_cents'] as int,
      expiryDate: DateTime.parse(r['expiry_date'] as String),
    );
  }


  /// 确认一笔「待确认」的顾客自助充值单。
  ///
  /// 与 [recharge] 的关键区别：**复用原单**，不再另插一条 recharge_order，
  /// 因此充值记录里始终只有顾客自己下的那一单，不会出现两条同额记录。
  ///
  /// 并发与连点安全：`UPDATE ... WHERE status='pending'` 的受影响行数就是抢占凭据，
  /// 只有一个请求能拿到 1，其余拿到 0 直接抛「已处理」。
  @override
  Future<RechargeDraft> confirmRechargeOrder({
    required String orderId,
    required String memberId,
    required PayChannel channel,
    required String operatorId,
    DateTime? now,
  }) async {
    final at = now ?? _clock();
    late RechargeDraft draft;

    _tx(() {
      final rows = db.select(
        'SELECT * FROM recharge_order WHERE id = ? AND store_id = ?',
        [orderId, storeId],
      );
      if (rows.isEmpty) {
        throw DomainException('order_not_found', '找不到充值单 $orderId');
      }
      final o = rows.first;
      if (o['status'] != 'pending') {
        throw DomainException('order_already_processed', '该充值单已处理过');
      }

      final payCents = o['pay_cents'] as int;
      final times = o['total_times'] as int;
      draft = RechargeMath.build(
        memberId: memberId,
        rechargeOrderId: orderId,
        plan: RechargePlan(
          id: (o['plan_id'] as String?) ?? 'adhoc',
          name: '线上充值',
          payCents: payCents,
          times: times,
        ),
        createdAt: at,
      );

      // 原子抢占：只有把 pending 改成 paid 成功的那一次才发次数
      db.execute(
        "UPDATE recharge_order SET status='paid', member_id=?, pay_channel=?, paid_at=?, "
        'confirmed_by=?, operator_id=?, unit_value_cents=?, expiry_date=? '
        "WHERE id=? AND status='pending'",
        [memberId, channel.dbValue, fmtDateTime(at), operatorId, operatorId,
         draft.unitValueCents, fmtDate(draft.expiryDate), orderId],
      );
      if (db.updatedRows != 1) {
        throw DomainException('order_already_processed', '该充值单已处理过');
      }

      _ensureCard(memberId);
      // 双保险：同一单不允许存在两个次数批次
      final granted = db.select(
        'SELECT COUNT(*) AS c FROM times_batch WHERE recharge_order_id = ?', [orderId],
      ).first['c'] as int;
      if (granted > 0) {
        throw DomainException('already_granted', '这单的次数已经发放过');
      }

      final batchId = newId();
      db.execute(
        'INSERT INTO times_batch (id, member_id, recharge_order_id, total_times, '
        'remaining_times, unit_value_cents, expiry_date, scope_json, status, created_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?)',
        [batchId, memberId, orderId, draft.times, draft.times,
         draft.unitValueCents, fmtDate(draft.expiryDate), null, 'active', fmtDateTime(at)],
      );

      final after = _bumpCard(
        memberId,
        delta: draft.times,
        lifetimeDelta: payCents,
        at: at,
      );

      _insertTxn(
        memberId: memberId,
        change: draft.times,
        after: after,
        valueCents: payCents,
        bizType: 'recharge',
        bizId: orderId,
        batchId: batchId,
        at: at,
      );

      _insertPayment(
        bizType: 'recharge',
        bizId: orderId,
        stage: 'prepaid',
        channel: channel.dbValue,
        amountCents: payCents,
        isExternal: true,
        at: at,
      );
    });

    return draft;
  }
  @override
  Future<void> revokeRecharge({
    required String rechargeOrderId,
    required String operatorId,
    String? reason,
  }) async {
    final at = _clock();
    final order = db.select(
      'SELECT * FROM recharge_order WHERE id = ?',
      [rechargeOrderId],
    );
    if (order.isEmpty) {
      throw DomainException('order_not_found', '找不到充值单 $rechargeOrderId');
    }
    final o = order.first;
    if (o['status'] != 'paid') {
      throw DomainException('order_not_paid', '该充值单状态为 ${o['status']}，不能撤销');
    }

    final batchRows = db.select(
      'SELECT * FROM times_batch WHERE recharge_order_id = ?',
      [rechargeOrderId],
    );
    if (batchRows.isEmpty) {
      throw DomainException('batch_not_found', '找不到该充值产生的次数批次');
    }
    final b = batchRows.first;
    RechargeMath.assertCanRevoke(
      timesIssued: b['total_times'] as int,
      timesRemaining: b['remaining_times'] as int,
    );

    final payCents = o['pay_cents'] as int;
    final times = b['remaining_times'] as int;
    final memberId = o['member_id'] as String;

    _tx(() {
      db.execute(
        "UPDATE times_batch SET remaining_times = 0, status = 'void' WHERE id = ?",
        [b['id']],
      );
      final after = _bumpCard(memberId, delta: -times, at: at);
      _insertTxn(
        memberId: memberId,
        change: -times,
        after: after,
        valueCents: -payCents,
        bizType: 'revoke',
        bizId: rechargeOrderId,
        batchId: b['id'] as String,
        at: at,
      );
      _insertPayment(
        bizType: 'recharge',
        bizId: rechargeOrderId,
        stage: 'refund',
        channel: o['pay_channel'] as String,
        amountCents: -payCents,
        isExternal: true,
        at: at,
      );
      db.execute(
        "UPDATE recharge_order SET status = 'revoked', revoked_at = ?, "
        'revoked_by = ?, revoke_reason = ? WHERE id = ?',
        [fmtDateTime(at), operatorId, reason, rechargeOrderId],
      );
      _audit('recharge.revoke', 'recharge_order', rechargeOrderId,
          before: {'status': 'paid'}, after: {'status': 'revoked', 'reason': reason});
    });
  }

  // ==========================================================
  // 预约与定金
  // ==========================================================
  /// 建预约。定金截止日在创建时算好落库，之后改政策不影响历史单据。
  String createBooking({
    required String studioId,
    required String customerName,
    required DateTime startAt,
    required DateTime endAt,
    required int listAmountCents,
    SettleMode mode = SettleMode.depositBalance,
    int depositRequiredCents = 0,
    String? memberId,
    String? customerPhone,
    String? serviceItemId,
    int discountCents = 0,
    DateTime? now,
  }) {
    final at = now ?? _clock();
    final id = newId();
    final depositRequired = mode == SettleMode.full ? 0 : depositRequiredCents;

    _tx(() {
      db.execute(
        'INSERT INTO booking (id, order_no, store_id, studio_id, member_id, '
        'customer_name, customer_phone, service_item_id, start_at, end_at, '
        'settle_mode, list_amount_cents, discount_cents, total_amount_cents, '
        'deposit_required_cents, deposit_refund_deadline, status, operator_id, '
        'created_at, updated_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [
          id,
          orderNo('B', at, _nextSeq('B', at)),
          storeId,
          studioId,
          memberId,
          customerName,
          customerPhone,
          serviceItemId,
          fmtDateTime(startAt),
          fmtDateTime(endAt),
          mode == SettleMode.full ? 'full' : 'deposit_balance',
          listAmountCents,
          discountCents,
          listAmountCents - discountCents,
          depositRequired,
          fmtDate(policy.deadlineFor(startAt)),
          depositRequired > 0 ? 'pending_deposit' : 'confirmed',
          operatorId,
          fmtDateTime(at),
          fmtDateTime(at),
        ],
      );
    });
    return id;
  }

  @override
  Future<void> collectDeposit({
    required String bookingId,
    required int amountCents,
    required PayChannel channel,
    required String operatorId,
  }) async {
    final at = _clock();
    final rows = db.select('SELECT * FROM booking WHERE id = ?', [bookingId]);
    if (rows.isEmpty) {
      throw DomainException('booking_not_found', '找不到预约 $bookingId');
    }
    final b = rows.first;
    if (b['settle_mode'] == 'full') {
      throw DomainException(
          DomainErrorCode.depositExceeds, '全款模式不接受定金');
    }
    if (b['deposit_paid_cents'] as int > 0) {
      throw DomainException('deposit_duplicated', '该预约已收过定金');
    }

    _tx(() {
      _insertPayment(
        bizType: 'booking_deposit',
        bizId: bookingId,
        stage: 'deposit',
        channel: channel.dbValue,
        amountCents: amountCents,
        isExternal: true,
        at: at,
      );
      db.execute(
        "UPDATE booking SET deposit_paid_cents = ?, status = 'confirmed', "
        'updated_at = ? WHERE id = ?',
        [amountCents, fmtDateTime(at), bookingId],
      );
      _logStatus(bookingId, b['status'] as String, 'confirmed', '收定金');
    });
  }

  @override
  Future<DepositRefundDecision> evaluateDepositRefund(
    String bookingId, {
    DateTime? today,
  }) async {
    final rows = db.select('SELECT * FROM booking WHERE id = ?', [bookingId]);
    if (rows.isEmpty) {
      throw DomainException('booking_not_found', '找不到预约 $bookingId');
    }
    final b = rows.first;
    return policy.evaluate(
      shootDate: parseDateTime(b['start_at'] as String),
      today: today ?? _clock(),
      depositPaidCents: b['deposit_paid_cents'] as int,
      alreadyRefundedCents: b['deposit_refunded_cents'] as int,
      alreadyForfeitedCents: b['deposit_forfeited_cents'] as int,
    );
  }

  @override
  Future<void> refundDeposit({
    required String bookingId,
    required String operatorId,
    String? reason,
  }) async {
    final at = _clock();
    final decision = await evaluateDepositRefund(bookingId, today: at);
    if (!decision.allowed) {
      throw DomainException('deposit_not_refundable', decision.reason);
    }
    final rows = db.select('SELECT * FROM booking WHERE id = ?', [bookingId]);
    final b = rows.first;
    final refund = decision.refundCents;

    _tx(() {
      _insertPayment(
        bizType: 'deposit_refund',
        bizId: bookingId,
        stage: 'refund',
        channel: 'cash',
        amountCents: -refund,
        isExternal: true,
        at: at,
        remark: reason ?? decision.reason,
      );
      db.execute(
        "UPDATE booking SET deposit_refunded_cents = ?, status = 'cancelled', "
        'cancel_reason = ?, updated_at = ? WHERE id = ?',
        [refund, reason, fmtDateTime(at), bookingId],
      );
      _logStatus(bookingId, b['status'] as String, 'cancelled', reason ?? '退定金');
      _audit('booking.refundDeposit', 'booking', bookingId,
          before: {'deposit_paid': b['deposit_paid_cents']},
          after: {'refunded': refund, 'reason': reason});
    });
  }

  // ==========================================================
  // 核销
  // ==========================================================
  @override
  Future<SettlementResult> settle(SettlementRequest request) async {
    final at = request.today;
    // 批次以数据库为准，不信任调用方传入的列表
    final batches = request.memberId == null
        ? <TimesBatch>[]
        : _batchesOf(request.memberId!);

    final req = SettlementRequest(
      listAmountCents: request.listAmountCents,
      discountCents: request.discountCents,
      mode: request.mode,
      depositPaidCents: request.depositPaidCents,
      depositAppliedCents: request.depositAppliedCents,
      timesNeeded: request.timesNeeded,
      cashAmountCents: request.cashAmountCents,
      serviceId: request.serviceId,
      bookingId: request.bookingId,
      memberId: request.memberId,
      customerName: request.customerName,
      customerPhone: request.customerPhone,
      payChannel: request.payChannel,
      timesCountsAsRevenue: request.timesCountsAsRevenue,
      items: request.items,
      batches: batches,
      today: at,
    );

    // 先跑纯计算，任何校验不过都在写库之前抛出
    final r = SettlementEngine.settle(req);
    final settlementId = newId();
    final stage = req.depositAppliedCents > 0 ? 'balance' : 'full';

    _tx(() {
      db.execute(
        'INSERT INTO settlement (id, order_no, store_id, booking_id, member_id, '
        'customer_name, customer_phone, settle_mode, list_amount_cents, '
        'discount_cents, total_amount_cents, deposit_applied_cents, times_used, '
        'times_value_cents, cash_amount_cents, due_amount_cents, paid_amount_cents, '
        'status, settled_at, created_at, operator_id) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [
          settlementId,
          orderNo('S', at, _nextSeq('S', at)),
          storeId,
          req.bookingId,
          req.memberId,
          req.customerName,
          req.customerPhone,
          req.mode == SettleMode.full ? 'full' : 'deposit_balance',
          r.listAmountCents,
          r.discountCents,
          r.totalAmountCents,
          req.depositAppliedCents,
          r.timesUsed,
          r.timesValueCents,
          r.cashAmountCents,
          r.dueAmountCents,
          r.paidAmountCents,
          'settled',
          fmtDateTime(at),
          fmtDateTime(at),
          operatorId,
        ],
      );

      for (var i = 0; i < req.items.length; i++) {
        final it = req.items[i];
        db.execute(
          'INSERT INTO settlement_item (id, settlement_id, service_item_id, '
          'name_snapshot, qty, times_cost, unit_price_cents, amount_cents, sort_no) '
          'VALUES (?,?,?,?,?,?,?,?,?)',
          [
            newId(),
            settlementId,
            it.serviceItemId,
            it.nameSnapshot,
            it.qty,
            it.timesCost,
            it.unitPriceCents,
            it.amountCents,
            i,
          ],
        );
      }

      // 扣批次 + 写流水
      String? firstTxnId;
      for (final a in r.allocations) {
        final batch = db.select(
            'SELECT remaining_times FROM times_batch WHERE id = ?', [a.batchId]);
        final left = (batch.first['remaining_times'] as int) - a.times;
        db.execute(
          'UPDATE times_batch SET remaining_times = ?, status = ? WHERE id = ?',
          [left, left == 0 ? 'exhausted' : 'active', a.batchId],
        );
        final after = _bumpCard(req.memberId!, delta: -a.times, at: at);
        final txnId = _insertTxn(
          memberId: req.memberId!,
          change: -a.times,
          after: after,
          valueCents: -a.amountCents,
          bizType: 'consume',
          bizId: settlementId,
          batchId: a.batchId,
          at: at,
        );
        firstTxnId ??= txnId;
      }

      if (r.timesValueCents > 0) {
        _insertPayment(
          bizType: 'settlement',
          bizId: settlementId,
          stage: stage,
          channel: 'member_times',
          amountCents: r.timesValueCents,
          isExternal: false,
          txnId: firstTxnId,
          at: at,
        );
      }
      if (r.cashAmountCents > 0) {
        _insertPayment(
          bizType: 'settlement',
          bizId: settlementId,
          stage: stage,
          channel: req.payChannel.dbValue,
          amountCents: r.cashAmountCents,
          isExternal: true,
          at: at,
        );
      }

      if (req.bookingId != null) {
        db.execute(
          "UPDATE booking SET status = 'served', updated_at = ? WHERE id = ?",
          [fmtDateTime(at), req.bookingId],
        );
      }
    });

    return r;
  }

  // ==========================================================
  // 报表
  // ==========================================================
  @override
  Future<DailyReport> dailyReport(DateTime bizDate) async {
    final d = fmtDate(bizDate);

    final cashIn = db.select(
      'SELECT COALESCE(SUM(amount_cents),0) AS s FROM payment_record '
      'WHERE store_id = ? AND is_external = 1 AND substr(created_at,1,10) = ?',
      [storeId, d],
    ).first['s'] as int;

    final rev = db.select(
      'SELECT COALESCE(SUM(total_amount_cents),0) AS s, '
      'COALESCE(SUM(times_used),0) AS t FROM settlement '
      "WHERE store_id = ? AND status = 'settled' AND substr(settled_at,1,10) = ?",
      [storeId, d],
    ).first;

    final liab = db.select(
      'SELECT COALESCE(SUM(b.remaining_times),0) AS t, '
      'COALESCE(SUM(b.remaining_times * b.unit_value_cents),0) AS c '
      'FROM times_batch b JOIN member m ON m.id = b.member_id '
      "WHERE m.store_id = ? AND b.status = 'active'",
      [storeId],
    ).first;

    return DailyReport(
      bizDate: bizDate,
      cashInCents: cashIn,
      revenueCents: rev['s'] as int,
      timesUsed: rev['t'] as int,
      liabilityTimes: liab['t'] as int,
      liabilityCents: liab['c'] as int,
    );
  }

  // ==========================================================
  // 内部工具
  // ==========================================================
  void _tx(void Function() body) {
    db.execute('BEGIN IMMEDIATE');
    try {
      body();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  bool _planExists(String planId) =>
      db.select('SELECT 1 FROM recharge_plan WHERE id = ?', [planId]).isNotEmpty;

  void _ensureCard(String memberId) {
    final rows =
        db.select('SELECT 1 FROM member_card WHERE member_id = ?', [memberId]);
    if (rows.isEmpty) {
      db.execute(
        'INSERT INTO member_card (member_id, times_balance, updated_at) '
        'VALUES (?, 0, ?)',
        [memberId, fmtDateTime(_clock())],
      );
    }
  }

  int _bumpCard(String memberId, {
    required int delta,
    int lifetimeDelta = 0,
    required DateTime at,
  }) {
    _ensureCard(memberId);
    db.execute(
      'UPDATE member_card SET times_balance = times_balance + ?, '
      'lifetime_recharge_cents = lifetime_recharge_cents + ?, '
      'version = version + 1, updated_at = ? WHERE member_id = ?',
      [delta, lifetimeDelta, fmtDateTime(at), memberId],
    );
    return db.select(
      'SELECT times_balance FROM member_card WHERE member_id = ?',
      [memberId],
    ).first['times_balance'] as int;
  }

  String _insertTxn({
    required String memberId,
    required int change,
    required int after,
    required int valueCents,
    required String bizType,
    required String bizId,
    String? batchId,
    required DateTime at,
  }) {
    final id = newId();
    db.execute(
      'INSERT INTO card_txn (id, member_id, change_times, times_after, value_cents, '
      'biz_type, biz_id, batch_id, operator_id, created_at) '
      'VALUES (?,?,?,?,?,?,?,?,?,?)',
      [id, memberId, change, after, valueCents, bizType, bizId, batchId,
       operatorId, fmtDateTime(at)],
    );
    return id;
  }

  void _insertPayment({
    required String bizType,
    required String bizId,
    required String stage,
    required String channel,
    required int amountCents,
    required bool isExternal,
    required DateTime at,
    String? txnId,
    String? remark,
  }) {
    db.execute(
      'INSERT INTO payment_record (id, store_id, biz_type, biz_id, stage, channel, '
      'amount_cents, is_external, txn_id, operator_id, terminal, remark, created_at) '
      'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [newId(), storeId, bizType, bizId, stage, channel, amountCents,
       isExternal ? 1 : 0, txnId, operatorId, terminal, remark, fmtDateTime(at)],
    );
  }

  void _logStatus(String bookingId, String from, String to, String note) {
    db.execute(
      'INSERT INTO booking_status_log (id, booking_id, from_status, to_status, '
      'operator_id, note, created_at) VALUES (?,?,?,?,?,?,?)',
      [newId(), bookingId, from, to, operatorId, note, fmtDateTime(_clock())],
    );
  }

  void _audit(String action, String entityType, String entityId,
      {Object? before, Object? after}) {
    db.execute(
      'INSERT INTO audit_log (id, store_id, operator_id, action, entity_type, '
      'entity_id, before_json, after_json, terminal, created_at) '
      'VALUES (?,?,?,?,?,?,?,?,?,?)',
      [
        newId(),
        storeId,
        operatorId,
        action,
        entityType,
        entityId,
        before == null ? null : jsonEncode(before),
        after == null ? null : jsonEncode(after),
        terminal,
        fmtDateTime(_clock()),
      ],
    );
  }

  int _nextSeq(String prefix, DateTime at) {
    final like = '$prefix${fmtDate(at).replaceAll('-', '')}-%';
    final row = db.select(
      'SELECT COUNT(*) AS c FROM ' +
          (prefix == 'R'
              ? 'recharge_order'
              : prefix == 'B'
                  ? 'booking'
                  : 'settlement') +
          ' WHERE order_no LIKE ?',
      [like],
    ).first;
    return (row['c'] as int) + 1;
  }
}
