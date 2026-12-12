import 'dart:convert';
import 'dart:math';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../src/auth.dart';

/// 会员自助入口：手机号 + 4 位取件码。
///
/// 为什么不是短信：单店、顾客都是到店办卡，4 位码零成本；
/// 用 PBKDF2 存哈希 + 连续失败锁定，挡住撞库。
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

const _maxFailed = 5;
const _lockMinutes = 30;
const _cookieName = 'member_sid';

String _ts() => DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);

void mountMemberAuthApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);

  String? tokenOf(Request req) => tokenFromCookies(req.headers['cookie'], name: _cookieName);

  Map<String, Object?>? memberOf(Request req) {
    final t = tokenOf(req);
    if (t == null) return null;
    final rows = db.select(
      'SELECT m.* FROM member_session s JOIN member m ON m.id=s.member_id '
      'WHERE s.token=? AND s.expires_at > ?',
      [t, _ts()],
    );
    return rows.isEmpty ? null : rows.first;
  }


  // ---------------- 会员自助注册 ----------------
  router.post('/api/v1/member/register', (Request req) async {
    final f = await readForm(req);
    final phone = (f['phone'] ?? '').trim();
    final name = (f['name'] ?? '').trim();
    final pin = (f['pin'] ?? '').trim();

    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) {
      return _fail('bad_phone', '请输入正确的 11 位手机号');
    }
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      return _fail('bad_pin', '取件码须为 4 位数字');
    }

    final exists = db.select('SELECT id FROM member WHERE store_id=? AND phone=?', [ctx.storeId, phone]);
    if (exists.isNotEmpty) {
      return _fail('phone_exists', '该手机号已注册，请直接登录');
    }

    final id = 'mb_${DateTime.now().microsecondsSinceEpoch}';
    final memberName = name.isEmpty ? '顾客${phone.substring(7)}' : name;
    final pinHash = hashPassword(pin);
    final ts = _ts();

    db.execute(
      'INSERT INTO member (id, store_id, phone, name, pin_hash, status, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, "active", ?, ?)',
      [id, ctx.storeId, phone, memberName, pinHash, ts, ts],
    );

    // 自动登录生成会话
    final token = base64Url
        .encode(List<int>.generate(32, (_) => Random.secure().nextInt(256)))
        .replaceAll('=', '');
    final now = DateTime.now();
    db.execute(
      'INSERT INTO member_session (token, member_id, ip, created_at, expires_at) VALUES (?,?,?,?,?)',
      [
        token,
        id,
        req.headers['x-forwarded-for'] ?? 'member',
        now.toIso8601String().replaceFirst('T', ' ').substring(0, 19),
        now.add(const Duration(days: 30)).toIso8601String().replaceFirst('T', ' ').substring(0, 19),
      ],
    );

    return Response.ok(
      jsonEncode({'ok': true, 'data': {'id': id, 'name': memberName, 'pin': pin}}),
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'set-cookie': buildSetCookie(token,
            name: _cookieName,
            ttl: const Duration(days: 30),
            secure: (configOf(db, 'cookie_secure') ?? '0') == '1'),
      },
    );
  });

  // ---------------- 会员登录 ----------------
  router.post('/api/v1/member/login', (Request req) async {
    final f = await readForm(req);
    final phone = (f['phone'] ?? '').trim();
    final pin = (f['pin'] ?? '').trim();

    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) {
      return _fail('bad_phone', '请输入正确的手机号');
    }
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      return _fail('bad_pin', '取件码是 4 位数字');
    }

    final rows = db.select('SELECT * FROM member WHERE store_id=? AND phone=?', [ctx.storeId, phone]);
    if (rows.isEmpty) {
      // 不暴露「该手机号未注册」，避免被用来枚举会员
      return _fail('login_failed', '手机号或取件码不正确', status: 401);
    }
    final m = rows.first;
    if (m['status'] == 'closed' || m['status'] == 'frozen') {
      return _fail('disabled', '该会员卡已停用，请联系门店', status: 403);
    }
    final pinHash = m['pin_hash'] as String?;
    if (pinHash == null || pinHash.isEmpty) {
      return _fail('no_pin', '还没设置取件码，请到店让店员设置', status: 409);
    }

    final lockedUntil = m['pin_locked_until'] as String?;
    if (lockedUntil != null && lockedUntil.compareTo(_ts()) > 0) {
      return _fail('locked', '密码错误次数过多，请 $_lockMinutes 分钟后再试', status: 429);
    }

    if (!verifyPassword(pin, pinHash)) {
      final failed = ((m['pin_failed'] as int?) ?? 0) + 1;
      if (failed >= _maxFailed) {
        db.execute(
          'UPDATE member SET pin_failed=0, pin_locked_until=? WHERE id=?',
          [DateTime.now().add(const Duration(minutes: _lockMinutes))
              .toIso8601String().replaceFirst('T', ' ').substring(0, 19), m['id']],
        );
        return _fail('locked', '密码错误次数过多，请 $_lockMinutes 分钟后再试', status: 429);
      }
      db.execute('UPDATE member SET pin_failed=? WHERE id=?', [failed, m['id']]);
      return _fail('login_failed', '手机号或取件码不正确', status: 401);
    }

    db.execute('UPDATE member SET pin_failed=0, pin_locked_until=NULL WHERE id=?', [m['id']]);
    // 会员会话独立存 member_session，绝不能写进店员的 app_session
    final token = base64Url
        .encode(List<int>.generate(32, (_) => Random.secure().nextInt(256)))
        .replaceAll('=', '');
    final now = DateTime.now();
    db.execute(
      'INSERT INTO member_session (token, member_id, ip, created_at, expires_at) '
      'VALUES (?,?,?,?,?)',
      [
        token,
        m['id'],
        req.headers['x-forwarded-for'] ?? 'member',
        now.toIso8601String().replaceFirst('T', ' ').substring(0, 19),
        now.add(const Duration(days: 30)).toIso8601String().replaceFirst('T', ' ').substring(0, 19),
      ],
    );
    return Response.ok(
      jsonEncode({'ok': true, 'data': {'name': m['name']}}),
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'set-cookie': buildSetCookie(token,
            name: _cookieName,
            ttl: const Duration(days: 30),
            secure: (configOf(db, 'cookie_secure') ?? '0') == '1'),
      },
    );
  });

  router.post('/api/v1/member/logout', (Request req) {
    final t = tokenOf(req);
    if (t != null) {
      db.execute('DELETE FROM member_session WHERE token=?', [t]);
    }
    return _ok(true);
  });

  // ---------------- 我的账户 ----------------
  router.get('/api/v1/member/me', (Request req) {
    final m = memberOf(req);
    if (m == null) return _fail('unauthorized', '未登录', status: 401);

    final batches = db.select(
      "SELECT * FROM times_batch WHERE member_id=? AND status='active' AND remaining_times>0 "
      'ORDER BY expiry_date',
      [m['id']],
    );
    final totalLeft = batches.fold<int>(0, (a, b) =>
        a + (((b['remaining_times'] as int?) ?? 0) - ((b['held_times'] as int?) ?? 0)));
    final recharges = db.select(
      'SELECT * FROM recharge_order WHERE member_id=? ORDER BY created_at DESC LIMIT 30',
      [m['id']],
    );

    return _ok({
      'id': m['id'],
      'name': m['name'],
      'phone': m['phone'],
      'status': m['status'],
      'timesBalance': totalLeft,
      'nearestExpiry': batches.isEmpty ? null : batches.first['expiry_date'],
      'batches': batches
          .map((b) => {
                'id': b['id'],
                'totalTimes': b['total_times'],
                'remainingTimes': ((b['remaining_times'] as int?) ?? 0) - ((b['held_times'] as int?) ?? 0),
                'unitValueCents': b['unit_value_cents'],
                'expiryDate': b['expiry_date'],
              })
          .toList(),
      'recharges': recharges
          .map((r) => {
                'id': r['id'],
                'orderNo': r['order_no'],
                'payCents': r['pay_cents'],
                'totalTimes': r['total_times'],
                'status': r['status'],
                'createdAt': r['created_at'],
              })
          .toList(),
    });
  });

  // ---------------- 我的预约（影棚 / 正片 / 场照） ----------------
  router.get('/api/v1/member/bookings', (Request req) {
    final m = memberOf(req);
    if (m == null) return _fail('unauthorized', '未登录', status: 401);
    final memberId = m['id'] as String;
    final phone = m['phone'] as String;

    final studio = db.select(
      'SELECT b.*, s.name AS studio_name FROM booking b '
      'JOIN studio s ON s.id=b.studio_id '
      'WHERE b.store_id=? AND (b.member_id=? OR b.customer_phone=?) '
      'ORDER BY b.start_at DESC LIMIT 50',
      [ctx.storeId, memberId, phone],
    );
    final photo = db.select(
      'SELECT * FROM photo_order WHERE store_id=? AND phone=? '
      'ORDER BY created_at DESC LIMIT 50',
      [ctx.storeId, phone],
    );
    final event = db.select(
      'SELECT o.*, e.name AS event_name, s.time_range FROM event_order o '
      'JOIN show_event e ON e.id=o.event_id JOIN show_slot s ON s.id=o.slot_id '
      'WHERE o.store_id=? AND o.phone=? ORDER BY o.created_at DESC LIMIT 50',
      [ctx.storeId, phone],
    );

    int i(Object? v) => (v is int) ? v : int.tryParse('${v ?? 0}') ?? 0;

    return _ok({
      'studio': studio
          .map((r) => {
                'id': r['id'],
                'orderNo': r['order_no'],
                'studioName': r['studio_name'],
                'startAt': r['start_at'],
                'endAt': r['end_at'],
                'amountCents': i(r['total_amount_cents']),
                'depositPaidCents': i(r['deposit_paid_cents']),
                'status': r['status'],
              })
          .toList(),
      'photo': photo
          .map((r) => {
                'id': r['id'],
                'orderNo': r['order_no'],
                'serviceName': r['service_name'] ?? '',
                'theme': r['theme'] ?? '',
                'date': r['shoot_date'] ?? '',
                'period': r['period'] ?? '',
                'amountCents': i(r['amount_cents']),
                'status': r['status'],
              })
          .toList(),
      'event': event
          .map((r) => {
                'id': r['id'],
                'orderNo': r['order_no'],
                'voucherCode': r['voucher_code'],
                'eventName': r['event_name'],
                'slotTime': r['time_range'],
                'cosName': r['cos_name'] ?? '',
                'expectedShots': i(r['expected_shots']),
                'amountCents': i(r['amount_cents']),
                'status': r['status'],
              })
          .toList(),
    });
  });

  // ---------------- 店员设置/重置取件码 ----------------
  router.post('/api/v1/members/<id>/pin', (Request req, String id) async {
    final staff = store.validate(tokenFromCookies(req.headers['cookie']));
    if (staff == null) return _fail('unauthorized', '未登录', status: 401);

    final f = await readForm(req);
    final pin = (f['pin'] ?? '').trim();
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      return _fail('bad_pin', '取件码必须是 4 位数字');
    }
    final rows = db.select('SELECT id FROM member WHERE id=? AND store_id=?', [id, ctx.storeId]);
    if (rows.isEmpty) return _fail('not_found', '会员不存在', status: 404);

    db.execute(
      // 必须同步 pin_plain：下单回执与订单查询读的都是 pin_plain，只写 pin_hash
      // 会让「重置后的新码」永远登录不上、而旧码继续对外展示。
      'UPDATE member SET pin_hash=?, pin_plain=?, pin_failed=0, pin_locked_until=NULL, '
      'updated_at=? WHERE id=?',
      [hashPassword(pin), pin, _ts(), id],
    );
    // 重置取件码后，让该会员已登录的设备全部下线
    db.execute('DELETE FROM member_session WHERE member_id=?', [id]);
    return _ok({'id': id, 'hasPin': true});
  });
}
