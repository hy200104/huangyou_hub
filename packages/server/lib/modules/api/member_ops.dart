import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_domain/studio_domain.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../src/auth.dart';
import '../../core/rate_limit.dart';
import '../../core/turnstile.dart';

/// 会员充值 + 手工调次数的 JSON 接口。
///
/// 充值走 domain 的 `repo.recharge`（生成批次、写流水、记收款），不重写规则；
/// 手工调账属于纠错/补发，单独立一个批次或按先到期先扣，并强制写 card_txn 与审计。
String? _qrUrl(Database db, String key) {
  final v = configOf(db, key);
  if (v == null || v.trim().isEmpty) return null;
  return '/uploads/${v.trim()}';
}

void mountMemberOpsApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final storeId = ctx.storeId;

  String? staffOf(Request req) => store.validate(tokenFromCookies(req.headers['cookie']));
  String nowStr() => DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);

  Response fail(String code, String msg, {int status = 400}) => Response(
        status,
        body: jsonEncode({'ok': false, 'error': {'code': code, 'message': msg}}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
  int _int(Object? v) => (v is int) ? v : int.tryParse('${v ?? 0}') ?? 0;

  Response ok(Object? data) => Response.ok(
        jsonEncode({'ok': true, 'data': data}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  int cardTimes(String memberId) {
    final r = db.select('SELECT times_balance FROM member_card WHERE member_id=?', [memberId]);
    return r.isEmpty ? 0 : (r.first['times_balance'] as int);
  }

  // ---------------- 充值套餐 ----------------
  router.get('/api/v1/recharge-plans', (Request req) {
    final rows = db.select(
      'SELECT * FROM recharge_plan WHERE store_id=? AND active=1 ORDER BY sort_no',
      [storeId],
    );
    return ok(rows
        .map((p) => {
              'id': p['id'],
              'name': p['name'],
              'payCents': p['pay_cents'],
              'totalTimes': p['total_times'],
              'expiryMonths': p['expiry_months'],
            })
        .toList());
  });

  // ---------------- 会员充值（生成批次） ----------------
  router.post('/api/v1/members/<id>/recharge', (Request req, String id) async {
    final staff = staffOf(req);
    if (staff == null) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);

    final member = db.select('SELECT * FROM member WHERE id=? AND store_id=?', [id, storeId]);
    if (member.isEmpty) return fail('not_found', '会员不存在', status: 404);
    if (member.first['status'] != 'normal') {
      return fail('member_disabled', '该会员卡处于停用状态，不能充值', status: 409);
    }

    final planId = (f['planId'] ?? '').trim();
    final payYuan = double.tryParse(f['pay'] ?? '') ?? 0;
    final times = int.tryParse(f['times'] ?? '') ?? 0;
    final months = int.tryParse(f['months'] ?? '') ?? 12;

    RechargePlan plan;
    if (planId.isNotEmpty) {
      final row = db.select('SELECT * FROM recharge_plan WHERE id=? AND store_id=?', [planId, storeId]);
      if (row.isEmpty) return fail('plan_missing', '套餐不存在', status: 404);
      final p = row.first;
      final effPay = payYuan > 0 ? (payYuan * 100).round() : p['pay_cents'] as int;
      if (effPay > 10000000) {
        return fail('bad_amount', '单笔充值不能超过 100000 元，请核对金额');
      }
      plan = RechargePlan(
        id: planId,
        name: p['name'] as String,
        payCents: effPay,
        times: times > 0 ? times : p['total_times'] as int,
        expiryMonths: months,
      );
    } else {
      // 自定义：金额与次数都必填，且必须是正数
      if (payYuan <= 0) return fail('bad_amount', '充值金额必须大于 0');
      if (payYuan > 100000) return fail('bad_amount', '单笔充值不能超过 100000 元，请核对金额');
      if (times <= 0) return fail('bad_times', '次数必须大于 0');
      if (times > 1000) return fail('bad_times', '单笔次数不能超过 1000 次，请核对次数');
      plan = RechargePlan(
        id: 'custom',
        name: '自定义充值',
        payCents: (payYuan * 100).round(),
        times: times,
        expiryMonths: months,
      );
    }

    try {
      final draft = await ctx.repoOf(req).recharge(
            memberId: id,
            plan: plan,
            channel: PayChannel.fromDb(f['channel'] ?? 'wechat'),
            operatorId: staff,
          );
      return ok({
        'memberId': id,
        'timesAdded': draft.times,
        'expiryDate': draft.expiryDate.toIso8601String().substring(0, 10),
        'payCents': plan.payCents,
        'timesBalance': cardTimes(id),
      });
    } on DomainException catch (e) {
      return fail(e.code, e.message, status: 409);
    }
  });

  // ---------------- 前端需要的公开配置 ----------------
  router.get('/api/v1/public/config', (Request req) {
    return ok({
      'turnstileSiteKey': configOf(db, 'turnstile_site_key') ?? '',
      'shopName': configOf(db, 'shop_name') ?? '',
      'photoPriceCents': int.tryParse(configOf(db, 'photo_price_cents') ?? '') ?? 80000,
      'photoServiceName': configOf(db, 'photo_service_name') ?? '正片拍摄',
      'payQrWechat': _qrUrl(db, 'pay_qr_wechat'),
      'payQrAlipay': _qrUrl(db, 'pay_qr_alipay'),
      'payNotice': configOf(db, 'pay_notice') ?? '',
    });
  });


  // ---------------- 真实收款：先出充值订单，到账后再开通 ----------------
  //
  // 没有商户号时唯一合规做法：顾客扫码付到店家的微信/支付宝，
  // 店员核对到账后在后台点「确认到账」，系统此时才写次数、发取件码。

  String newOrderNo() {
    final d = ctx.now();
    final ymd = '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
    final c = db.select(
      "SELECT COUNT(*) AS c FROM recharge_order WHERE substr(order_no,2,8)=?", [ymd],
    ).first['c'] as int;
    return 'R$ymd-${(c + 1).toString().padLeft(4, '0')}';
  }

  router.post('/api/v1/public/recharge-order', (Request req) async {
    final f = await readForm(req);
    final phone = (f['phone'] ?? '').trim();
    final name = (f['name'] ?? '').trim();
    final planId = (f['planId'] ?? '').trim();

    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) {
      return fail('bad_phone', '请输入正确的手机号');
    }
    if (planId.isEmpty) return fail('bad_plan', '请选择充值套餐');

    // 人机校验：只有配置了 Turnstile 密钥才生效
    final secret = configOf(db, 'turnstile_secret') ?? '';
    Turnstile.configure(secret: secret);
    if (Turnstile.enabled) {
      final token = (f['turnstileToken'] ?? '').trim();
      if (token.isEmpty) return fail('need_captcha', '请先完成人机验证', status: 403);
      final ok = await Turnstile.verify(
        token,
        req.headers['cf-connecting-ip'] ?? req.headers['x-forwarded-for'],
      );
      if (!ok) return fail('bad_captcha', '人机验证未通过，请重试', status: 403);
    }

    // 已有待确认订单就直接复用（重复点击不该被限流误伤）——放在限流之前
    final dup0 = db.select(
      "SELECT o.*, p.name AS plan_name FROM recharge_order o "
      'LEFT JOIN recharge_plan p ON p.id = o.plan_id '
      "WHERE o.store_id=? AND o.phone=? AND o.status='pending' "
      'ORDER BY o.created_at DESC LIMIT 1', [storeId, phone],
    );
    if (dup0.isNotEmpty) {
      final d = dup0.first;
      return ok({
        'orderNo': d['order_no'],
        'payCents': d['pay_cents'],
        'times': d['total_times'],
        'planName': d['plan_name'] ?? '充值',
        'confirmCode': d['confirm_code'],
        'status': d['status'],
        'reused': true,
        'qrWechat': _qrUrl(db, 'pay_qr_wechat'),
        'qrAlipay': _qrUrl(db, 'pay_qr_alipay'),
        'payNotice': configOf(db, 'pay_notice') ?? '',
      });
    }

    // 限流：同号 30 秒 1 次，同 IP 30 秒 3 次
    final limiter = RateLimiter(db);
    final ip = req.headers['cf-connecting-ip'] ?? req.headers['x-forwarded-for'] ?? 'unknown';
    final w1 = limiter.check('rcorder:phone:$phone', maxHits: 1, window: const Duration(seconds: 30));
    if (w1 != null) return fail('too_frequent', '操作太快了，请 $w1 秒后再试', status: 429);
    final w2 = limiter.check('rcorder:ip:$ip', maxHits: 3, window: const Duration(seconds: 30));
    if (w2 != null) return fail('too_frequent', '操作太频繁，请 $w2 秒后再试', status: 429);

    final planRow = db.select(
      'SELECT * FROM recharge_plan WHERE id=? AND store_id=? AND active=1', [planId, storeId],
    );
    if (planRow.isEmpty) return fail('plan_missing', '套餐不存在或已下架', status: 404);
    final p = planRow.first;
    final payCents = _int(p['pay_cents']);
    final times = _int(p['total_times']);
    if (payCents <= 0 || times <= 0) return fail('bad_plan', '套餐配置异常，请联系店家');

    final member = db.select('SELECT * FROM member WHERE store_id=? AND phone=?', [storeId, phone]);
    if (member.isNotEmpty && member.first['status'] != 'normal') {
      return fail('member_disabled', '该手机号的会员卡已停用，请联系门店', status: 409);
    }

    final id = 'ro${DateTime.now().microsecondsSinceEpoch}';
    final no = newOrderNo();
    final code = (DateTime.now().microsecondsSinceEpoch % 9000 + 1000).toString();
    final ts = nowStr();
    db.execute(
      'INSERT INTO recharge_order (id, order_no, store_id, member_id, plan_id, pay_cents, '
      'total_times, unit_value_cents, expiry_date, pay_channel, status, phone, contact_name, '
      'confirm_code, created_at) '
      "VALUES (?,?,?,?,?,?,?,?,?,'wechat','pending',?,?,?,?)",
      [
        id, no, storeId, member.isEmpty ? null : member.first['id'], planId, payCents,
        times, (payCents / times).round(),
        DateTime(ctx.now().year + _int(p['expiry_months']), ctx.now().month, ctx.now().day)
            .toIso8601String().substring(0, 10),
        phone, name.isEmpty ? '手机尾号${phone.substring(7)}' : name, code, ts,
      ],
    );

    return ok({
      'orderNo': no,
      'payCents': payCents,
      'times': times,
      'planName': p['name'],
      'confirmCode': code,
      'status': 'pending',
      'reused': false,
      'qrWechat': _qrUrl(db, 'pay_qr_wechat'),
      'qrAlipay': _qrUrl(db, 'pay_qr_alipay'),
      'payNotice': configOf(db, 'pay_notice') ?? '',
    });
  });

  // 顾客查询自己的订单状态（订单号 + 手机号）
  router.post('/api/v1/public/recharge-order/status', (Request req) async {
    final f = await readForm(req);
    final orderNo = (f['orderNo'] ?? '').trim().toUpperCase();
    final phone = (f['phone'] ?? '').trim();
    if (orderNo.isEmpty || !RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) {
      return fail('bad_input', '请填写订单号和手机号');
    }
    final rows = db.select(
      'SELECT * FROM recharge_order WHERE store_id=? AND UPPER(order_no)=? AND phone=?',
      [storeId, orderNo, phone],
    );
    if (rows.isEmpty) return fail('not_found', '没查到这笔订单', status: 404);
    final r = rows.first;
    String? pin;
    final mid = r['member_id'];
    if (r['status'] == 'paid' && mid != null) {
      // 确认到账时生成的取件码存在批次备注里，这里回给顾客一次
      final m = db.select('SELECT pin_plain FROM member WHERE id=?', [mid]);
      if (m.isNotEmpty) pin = m.first['pin_plain'] as String?;
    }
    return ok({
      'orderNo': r['order_no'],
      'status': r['status'],
      'payCents': r['pay_cents'],
      'times': r['total_times'],
      'confirmedAt': r['paid_at'],
      'pin': pin,
    });
  });

  // ---------------- 后台：待确认充值 ----------------
  router.get('/api/v1/admin/recharge-orders', (Request req) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final q = req.url.queryParameters;
    final status = (q['status'] ?? 'pending').trim();
    final where = StringBuffer('o.store_id = ?');
    final args = <Object>[storeId];
    if (status.isNotEmpty) { where.write(' AND o.status = ?'); args.add(status); }

    final rows = db.select(
      'SELECT o.*, p.name AS plan_name FROM recharge_order o '
      'LEFT JOIN recharge_plan p ON p.id = o.plan_id '
      'WHERE $where ORDER BY o.created_at DESC LIMIT 100', args,
    );
    return ok(rows.map((r) {
      return <String, Object?>{
      'id': r['id'],
      'orderNo': r['order_no'],
      'phone': r['phone'] ?? '',
      'contactName': r['contact_name'] ?? '',
      'planName': r['plan_name'] ?? '自定义',
      'payCents': _int(r['pay_cents']),
      'times': _int(r['total_times']),
      'confirmCode': r['confirm_code'] ?? '',
      'status': r['status'],
      'createdAt': r['created_at'],
      'paidAt': r['paid_at'],
      };
    }).toList());
  });

  // 确认到账：此时才建会员、写次数、发取件码
  router.post('/api/v1/admin/recharge-orders/<id>/confirm', (Request req, String id) async {
    final staff = staffOf(req);
    if (staff == null) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final channel = (f['channel'] ?? 'wechat').trim();

    final rows = db.select(
      'SELECT * FROM recharge_order WHERE id=? AND store_id=?', [id, storeId],
    );
    if (rows.isEmpty) return fail('not_found', '订单不存在', status: 404);
    final o = rows.first;
    if (o['status'] != 'pending') {
      return fail('bad_status', '该订单已处理过', status: 409);
    }
    final phone = o['phone'] as String?;
    if (phone == null || phone.isEmpty) {
      return fail('no_phone', '订单缺少手机号，无法开通', status: 409);
    }

    // 找会员，没有就注册
    var member = db.select('SELECT * FROM member WHERE store_id=? AND phone=?', [storeId, phone]);
    String? pin;
    if (member.isEmpty) {
      final mid = 'm${DateTime.now().microsecondsSinceEpoch}';
      final ts = nowStr();
      pin = (1000 + DateTime.now().microsecondsSinceEpoch % 9000).toString();
      db.execute('BEGIN IMMEDIATE');
      try {
        db.execute(
          'INSERT INTO member (id, store_id, name, phone, note, status, pin_hash, pin_plain, '
          "created_at, updated_at) VALUES (?,?,?,?,'','normal',?,?,?,?)",
          [mid, storeId, o['contact_name'] ?? '手机尾号${phone.substring(7)}', phone,
           hashPassword(pin), pin, ts, ts],
        );
        db.execute(
          'INSERT INTO member_card (member_id, times_balance, lifetime_recharge_cents, updated_at) '
          'VALUES (?,0,0,?)', [mid, ts],
        );
        db.execute('COMMIT');
      } catch (e) {
        db.execute('ROLLBACK');
        return fail('register_failed', '开通会员失败：$e', status: 500);
      }
      member = db.select('SELECT * FROM member WHERE id=?', [mid]);
    } else {
      pin = member.first['pin_plain'] as String?;
      if (member.first['status'] != 'normal') {
        return fail('member_disabled', '该会员已停用，请先启用', status: 409);
      }
    }
    final memberId = member.first['id'] as String;

    try {
      await ctx.repoOf(req).recharge(
            memberId: memberId,
            plan: RechargePlan(
              id: o['plan_id'] as String? ?? 'adhoc',
              name: '线上充值',
              payCents: _int(o['pay_cents']),
              times: _int(o['total_times']),
              expiryMonths: 12,
            ),
            channel: PayChannel.fromDb(channel),
            operatorId: staff,
          );
      db.execute(
        "UPDATE recharge_order SET status='paid', member_id=?, pay_channel=?, paid_at=?, "
        'confirmed_by=?, operator_id=? WHERE id=?',
        [memberId, channel, nowStr(), staff, staff, id],
      );
      return ok({
        'id': id, 'orderNo': o['order_no'], 'memberId': memberId,
        'times': _int(o['total_times']), 'pin': pin,
      });
    } on DomainException catch (e) {
      return fail(e.code, e.message, status: 409);
    }
  });

  // 作废（顾客没付 / 拖太久）
  router.post('/api/v1/admin/recharge-orders/<id>/cancel', (Request req, String id) async {
    final staff = staffOf(req);
    if (staff == null) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final rows = db.select('SELECT status FROM recharge_order WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return fail('not_found', '订单不存在', status: 404);
    if (rows.first['status'] != 'pending') return fail('bad_status', '只能作废待确认的订单', status: 409);
    db.execute(
      "UPDATE recharge_order SET status='revoked', revoked_at=?, revoked_by=?, revoke_reason=? "
      'WHERE id=?',
      [nowStr(), staff, (f['reason'] ?? '顾客未付款').trim(), id],
    );
    return ok({'id': id, 'status': 'revoked'});
  });

  // ---------------- 后台：Turnstile 密钥配置 ----------------
  router.get('/api/v1/admin/config', (Request req) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final secret = configOf(db, 'turnstile_secret') ?? '';
    return ok({
      'turnstileSiteKey': configOf(db, 'turnstile_site_key') ?? '',
      // 不回传明文密钥，只告诉前端配没配
      'turnstileSecretSet': secret.isNotEmpty,
      'photoPriceCents': int.tryParse(configOf(db, 'photo_price_cents') ?? '') ?? 80000,
      'photoServiceName': configOf(db, 'photo_service_name') ?? '正片拍摄',
      'payQrWechat': _qrUrl(db, 'pay_qr_wechat'),
      'payQrAlipay': _qrUrl(db, 'pay_qr_alipay'),
      'payNotice': configOf(db, 'pay_notice') ?? '',
    });
  });

  router.post('/api/v1/admin/config', (Request req) async {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    void put(String key, String? value) {
      if (value == null) return;
      db.execute(
        'INSERT INTO app_config (key, value, updated_at) VALUES (?,?,?) '
        'ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at',
        [key, value, nowStr()],
      );
    }

    if (f.containsKey('photoPriceCents')) {
      final v = int.tryParse((f['photoPriceCents'] ?? '').trim());
      if (v != null && v > 0) put('photo_price_cents', '$v');
    }
    if (f.containsKey('photoServiceName')) {
      final v = (f['photoServiceName'] ?? '').trim();
      if (v.isNotEmpty) put('photo_service_name', v);
    }

    if (f.containsKey('payNotice')) {
      put('pay_notice', (f['payNotice'] ?? '').trim());
    }

    if (f.containsKey('turnstileSiteKey')) {
      put('turnstile_site_key', (f['turnstileSiteKey'] ?? '').trim());
    }
    final secret = (f['turnstileSecret'] ?? '').trim();
    if (secret.isNotEmpty) put('turnstile_secret', secret);

    // 允许一键关闭
    if ((f['disable'] ?? '') == '1') {
      put('turnstile_secret', '');
    }

    final s2 = configOf(db, 'turnstile_secret') ?? '';
    return ok({
      'turnstileSiteKey': configOf(db, 'turnstile_site_key') ?? '',
      'turnstileSecretSet': s2.isNotEmpty,
      'photoPriceCents': int.tryParse(configOf(db, 'photo_price_cents') ?? '') ?? 80000,
      'photoServiceName': configOf(db, 'photo_service_name') ?? '正片拍摄',
    });
  });

  // ---------------- 自助充值：手机号即注册 ----------------
  //
  // 顾客在充值页选套餐 → 填手机号 → 直接开通会员并充值，
  // 同时生成一个随机 4 位取件码（只在这里返回一次，之后只能重设）。
  router.post('/api/v1/public/recharge', (Request req) async {
    final f = await readForm(req);
    final phone = (f['phone'] ?? '').trim();
    final name = (f['name'] ?? '').trim();
    final planId = (f['planId'] ?? '').trim();

    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) {
      return fail('bad_phone', '请输入正确的手机号');
    }
    if (planId.isEmpty) return fail('bad_plan', '请选择充值套餐');

    // 频率限制：同一手机号 30 秒只能 1 次；
    // 同一 IP 给 3 次余量，避免门店 wifi 下两个顾客同时充值被误伤。
    final limiter = RateLimiter(db);
    final ip = req.headers['cf-connecting-ip'] ?? req.headers['x-forwarded-for'] ?? 'unknown';
    final waitPhone = limiter.check(
      'recharge:phone:$phone', maxHits: 1, window: const Duration(seconds: 30),
    );
    if (waitPhone != null) {
      return fail('too_frequent', '操作太快了，请 $waitPhone 秒后再试', status: 429);
    }
    final waitIp = limiter.check(
      'recharge:ip:$ip', maxHits: 3, window: const Duration(seconds: 30),
    );
    if (waitIp != null) {
      return fail('too_frequent', '操作太频繁，请 $waitIp 秒后再试', status: 429);
    }

    // 人机校验：只有配置了 Turnstile 密钥才生效
    final secret = configOf(db, 'turnstile_secret') ?? '';
    Turnstile.configure(secret: secret);
    if (Turnstile.enabled) {
      final token = (f['turnstileToken'] ?? '').trim();
      if (token.isEmpty) {
        return fail('need_captcha', '请先完成人机验证', status: 403);
      }
      final ok = await Turnstile.verify(
        token,
        req.headers['cf-connecting-ip'] ?? req.headers['x-forwarded-for'],
      );
      if (!ok) return fail('bad_captcha', '人机验证未通过，请重试', status: 403);
    }

    final planRow = db.select(
      'SELECT * FROM recharge_plan WHERE id=? AND store_id=? AND active=1', [planId, storeId],
    );
    if (planRow.isNotEmpty && _int(planRow.first['pay_cents']) > 10000000) {
      return fail('bad_plan', '该套餐金额异常，请联系店家', status: 409);
    }
    if (planRow.isEmpty) return fail('plan_missing', '套餐不存在或已下架', status: 404);
    final p = planRow.first;

    var member = db.select('SELECT * FROM member WHERE store_id=? AND phone=?', [storeId, phone]);
    var isNew = false;
    String? issuedPin;

    if (member.isEmpty) {
      // 手机号直接注册成会员
      final id = 'm${DateTime.now().microsecondsSinceEpoch}';
      final ts = nowStr();
      final pin = (1000 + DateTime.now().microsecondsSinceEpoch % 9000).toString();
      issuedPin = pin;
      isNew = true;

      db.execute('BEGIN IMMEDIATE');
      try {
        db.execute(
          'INSERT INTO member (id, store_id, name, phone, note, status, pin_hash, created_at, updated_at) '
          "VALUES (?,?,?,?,'','normal',?,?,?)",
          [id, storeId, name.isEmpty ? '手机尾号${phone.substring(7)}' : name, phone,
           hashPassword(pin), ts, ts],
        );
        db.execute(
          'INSERT INTO member_card (member_id, times_balance, lifetime_recharge_cents, updated_at) '
          'VALUES (?,0,0,?)',
          [id, ts],
        );
        db.execute('COMMIT');
      } catch (e) {
        db.execute('ROLLBACK');
        return fail('register_failed', '开通会员失败，请到店办理', status: 500);
      }
      member = db.select('SELECT * FROM member WHERE id=?', [id]);
    } else {
      final status = member.first['status'];
      if (status != 'normal') {
        return fail('member_disabled', '该手机号的会员卡已停用，请联系门店', status: 409);
      }
    }

    final memberId = member.first['id'] as String;
    final owner = db.select(
      "SELECT id FROM staff WHERE role='owner' ORDER BY created_at LIMIT 1",
    );
    if (owner.isEmpty) return fail('no_operator', '门店账号异常，请到店办理', status: 500);

    try {
      final draft = await ctx.repoOf(req).recharge(
            memberId: memberId,
            plan: RechargePlan(
              id: planId,
              name: p['name'] as String,
              payCents: p['pay_cents'] as int,
              times: p['total_times'] as int,
              expiryMonths: p['expiry_months'] as int,
            ),
            channel: PayChannel.fromDb(f['channel'] ?? 'wechat'),
            // 自助充值没有店员，记在店长名下并在备注里标明来源
            operatorId: owner.first['id'] as String,
          );
      db.execute(
        'INSERT INTO audit_log (id, store_id, operator_id, action, entity_type, entity_id, '
        'before_json, after_json, terminal, created_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
        [
          'au${DateTime.now().microsecondsSinceEpoch}', storeId, owner.first['id'],
          'member.self_recharge', 'member', memberId,
          jsonEncode({'isNewMember': isNew, 'phone': phone}),
          jsonEncode({'times': draft.times, 'payCents': p['pay_cents']}),
          'web', nowStr(),
        ],
      );

      return ok({
        'memberId': memberId,
        'isNewMember': isNew,
        'pin': issuedPin,
        'timesAdded': draft.times,
        'expiryDate': draft.expiryDate.toIso8601String().substring(0, 10),
        'payCents': p['pay_cents'],
        'timesBalance': cardTimes(memberId),
      });
    } on DomainException catch (e) {
      return fail(e.code, e.message, status: 409);
    }
  });

  // ---------------- 充值记录列表 ----------------
  router.get('/api/v1/admin/recharges', (Request req) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final q = req.url.queryParameters;
    final page = int.tryParse(q['page'] ?? '1') ?? 1;
    final size = int.tryParse(q['pageSize'] ?? '20') ?? 20;
    final kw = (q['keyword'] ?? '').trim();
    final from = (q['from'] ?? '').trim();
    final to = (q['to'] ?? '').trim();
    final channel = (q['channel'] ?? '').trim();
    final status = (q['status'] ?? '').trim();

    final where = StringBuffer('r.store_id = ?');
    final args = <Object>[storeId];
    if (kw.isNotEmpty) {
      where.write(' AND (r.order_no LIKE ? OR m.name LIKE ? OR m.phone LIKE ?)');
      args..add('%$kw%')..add('%$kw%')..add('%$kw%');
    }
    if (from.isNotEmpty) { where.write(' AND substr(r.created_at,1,10) >= ?'); args.add(from); }
    if (to.isNotEmpty) { where.write(' AND substr(r.created_at,1,10) <= ?'); args.add(to); }
    if (channel.isNotEmpty) { where.write(' AND r.pay_channel = ?'); args.add(channel); }
    if (status.isNotEmpty) { where.write(' AND r.status = ?'); args.add(status); }

    final total = (db.select(
      'SELECT COUNT(*) AS c FROM recharge_order r JOIN member m ON m.id=r.member_id '
      'WHERE $where', args,
    ).first['c'] as int?) ?? 0;
    final rows = db.select(
      'SELECT r.*, m.name AS member_name, m.phone AS member_phone FROM recharge_order r '
      'JOIN member m ON m.id=r.member_id WHERE $where '
      'ORDER BY r.created_at DESC LIMIT ? OFFSET ?',
      [...args, size, (page - 1) * size],
    );

    return ok({
      'total': total, 'page': page, 'pageSize': size,
      'items': rows.map((r) => {
        'id': r['id'],
        'orderNo': r['order_no'],
        'memberId': r['member_id'],
        'memberName': r['member_name'],
        'memberPhone': r['member_phone'],
        'payCents': _int(r['pay_cents']),
        'totalTimes': _int(r['total_times']),
        'unitValueCents': _int(r['unit_value_cents']),
        'expiryDate': r['expiry_date'],
        'channel': r['pay_channel'],
        'status': r['status'],
        'createdAt': r['created_at'],
      }).toList(),
    });
  });

  // ---------------- 充值套餐管理 ----------------
  router.get('/api/v1/admin/plans', (Request req) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final rows = db.select(
      'SELECT * FROM recharge_plan WHERE store_id=? ORDER BY sort_no', [storeId],
    );
    return ok(rows.map((p) => {
      'id': p['id'],
      'name': p['name'],
      'payCents': _int(p['pay_cents']),
      'totalTimes': _int(p['total_times']),
      'expiryMonths': _int(p['expiry_months']),
      'active': _int(p['active']) == 1,
    }).toList());
  });

  router.post('/api/v1/admin/plans', (Request req) async {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final name = (f['name'] ?? '').trim();
    final payCents = (double.tryParse(f['pay'] ?? '') ?? 0) * 100;
    final times = int.tryParse(f['times'] ?? '') ?? 0;
    final months = int.tryParse(f['months'] ?? '') ?? 12;
    if (name.isEmpty) return fail('bad_name', '请填写套餐名称');
    if (payCents <= 0) return fail('bad_pay', '金额必须大于 0');
    if (times <= 0) return fail('bad_times', '次数必须大于 0');

    final id = (f['id'] ?? '').trim();
    if (id.isEmpty) {
      final newId = 'plan${DateTime.now().microsecondsSinceEpoch}';
      final sort = ((db.select(
        'SELECT COALESCE(MAX(sort_no),0) AS m FROM recharge_plan WHERE store_id=?', [storeId],
      ).first['m'] as int?) ?? 0) + 1;
      db.execute(
        'INSERT INTO recharge_plan (id, store_id, name, pay_cents, total_times, '
        'expiry_months, active, sort_no, created_at) VALUES (?,?,?,?,?,?,1,?,?)',
        [newId, storeId, name, payCents.round(), times, months, sort, nowStr()],
      );
      return ok({'id': newId});
    }
    final exists = db.select('SELECT id FROM recharge_plan WHERE id=? AND store_id=?', [id, storeId]);
    if (exists.isEmpty) return fail('not_found', '套餐不存在', status: 404);
    db.execute(
      'UPDATE recharge_plan SET name=?, pay_cents=?, total_times=?, expiry_months=? WHERE id=?',
      [name, payCents.round(), times, months, id],
    );
    return ok({'id': id});
  });

  router.post('/api/v1/admin/plans/<id>/toggle', (Request req, String id) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final rows = db.select('SELECT active FROM recharge_plan WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return fail('not_found', '套餐不存在', status: 404);
    final next = _int(rows.first['active']) == 1 ? 0 : 1;
    db.execute('UPDATE recharge_plan SET active=? WHERE id=?', [next, id]);
    return ok({'id': id, 'active': next == 1});
  });

  router.post('/api/v1/admin/plans/<id>/delete', (Request req, String id) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final used = (db.select(
      'SELECT COUNT(*) AS c FROM recharge_order WHERE plan_id=?', [id],
    ).first['c'] as int?) ?? 0;
    if (used > 0) {
      return fail('has_orders', '该套餐已有 $used 笔充值记录，不能删除，请改为下架', status: 409);
    }
    db.execute('DELETE FROM recharge_plan WHERE id=? AND store_id=?', [id, storeId]);
    return ok({'id': id});
  });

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
