import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:studio_domain/studio_domain.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../src/audit.dart';
import '../../src/ua.dart';
import '../../src/auth.dart';
import 'times_hold.dart';

/// 【模块】JSON API —— 给 React / 小程序 / 第三方用的数据接口。
///
/// 只做两件事：把已有数据读出来、把写操作转给现有业务模块。
/// **不重复实现业务规则**：核销、充值、退定金仍然走 domain + LocalRepository。
Response _json(Object? data, {int status = 200}) => Response(
      status,
      body: jsonEncode({'ok': true, 'data': data}),
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'cache-control': 'no-store',
      },
    );

Response _err(String code, String message, {int status = 400}) => Response(
      status,
      body: jsonEncode({'ok': false, 'error': {'code': code, 'message': message}}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

int _int(Object? v) => (v is int) ? v : int.tryParse('${v ?? 0}') ?? 0;

void mountApiModule(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final storeId = ctx.storeId;

  String? staffOf(Request req) =>
      store.validate(tokenFromCookies(req.headers['cookie']));

  Response guard(Request req, Response Function() body) {
    if (staffOf(req) == null) {
      return _err('unauthorized', '未登录或会话已过期', status: 401);
    }
    return body();
  }

  // ---------------- 健康检查（公开） ----------------
  router.get('/api/v1/health', (Request req) => _json({
        'service': 'studio-booking',
        'time': DateTime.now().toIso8601String(),
        'timezone': DateTime.now().timeZoneName,
      }));

  // ---------------- 登录 ----------------
  router.post('/api/v1/login', (Request req) async {
    final f = await readForm(req);
    // 登录失败审计 + 连续失败锁定（以前错了不留痕，可以无限试）
    final loginIp = req.headers['cf-connecting-ip'] ??
        (req.headers['x-forwarded-for']?.split(',').first.trim()) ?? 'unknown';
    final failUa = parseUserAgent(req.headers['user-agent']);
    void auditFail(String account, String reason) => writeAudit(db,
          storeId: storeId,
          operatorId: null,
          action: 'auth.login_failed',
          entityType: 'staff',
          entityId: account.isEmpty ? '-' : account,
          after: {'reason': reason, 'ip': loginIp},
          terminal: 'web',
          device: failUa.device,
          os: failUa.os,
          model: failUa.model);
    // 中文输入法常把数字打成全角，账号统一归一化成半角再去空格
    final loginName = normalizeLoginName(f['loginName'] ?? '');
    final pw = f['password'] ?? '';

    // 白名单模式：账号 + 密码
    final hasWhitelist = db.select(
      "SELECT 1 FROM staff WHERE login_name IS NOT NULL AND login_name != '' "
      "AND status='active' LIMIT 1",
    ).isNotEmpty;

    if (hasWhitelist) {
      if (loginName.isEmpty || pw.isEmpty) {
        return _err('bad_input', '请输入账号和密码', status: 401);
      }
      final rows = db.select(
        'SELECT id, pin_hash, status, failed_count, locked_until FROM staff '
        'WHERE login_name=? LIMIT 1',
        [loginName],
      );
      if (rows.isEmpty || rows.first['status'] != 'active') {
        auditFail(loginName, 'account_not_found');
        return _err('bad_credentials', '账号或密码不正确', status: 401);
      }
      // 连续失败 5 次锁 15 分钟
      final lockedUntil = rows.first['locked_until'] as String?;
      if (lockedUntil != null && lockedUntil.isNotEmpty) {
        final until = DateTime.tryParse(lockedUntil.replaceFirst(' ', 'T'));
        if (until != null && until.isAfter(ctx.now())) {
          final mins = until.difference(ctx.now()).inMinutes + 1;
          auditFail(loginName, 'locked');
          return _err('locked', '连续输错太多次，请 $mins 分钟后再试', status: 429);
        }
      }
      final staffId0 = rows.first['id'] as String;
      final stored = rows.first['pin_hash'] as String?;

      // 首次登录：由本人设置密码（两次输入必须一致）
      if (stored == null || stored.isEmpty) {
        final pw2 = (f['password2'] ?? '').trim();
        if (pw.length < 6) {
          return _err('need_setup_password', '首次登录请设置密码（至少 6 位）', status: 409);
        }
        if (pw2.isEmpty) {
          return _err('need_setup_password', '请再输入一次密码', status: 409);
        }
        if (pw != pw2) {
          return _err('password_mismatch', '两次输入的密码不一致', status: 400);
        }
        db.execute('UPDATE staff SET pin_hash=? WHERE id=?', [hashPassword(pw), staffId0]);
        final token0 = SessionStore(db).create(
          staffId: staffId0,
          ttl: const Duration(hours: 12),
          ip: req.headers['cf-connecting-ip'] ?? 'api',
          userAgent: req.headers['user-agent'],
        );
        return Response.ok(
          jsonEncode({'ok': true, 'data': {'id': staffId0, 'firstLogin': true}}),
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'set-cookie': buildSetCookie(token0,
              ttl: const Duration(hours: 12),
              secure: (configOf(db, 'cookie_secure') ?? '0') == '1'),
          },
        );
      }

      if (!verifyPassword(pw, stored)) {
        final fails = _int(rows.first['failed_count']) + 1;
        final lock = fails >= 5
            ? ctx.now().add(const Duration(minutes: 15)).toIso8601String().replaceFirst('T', ' ').substring(0, 19)
            : null;
        db.execute('UPDATE staff SET failed_count=?, locked_until=? WHERE id=?',
            [fails, lock, rows.first['id']]);
        auditFail(loginName, fails >= 5 ? 'wrong_password_locked' : 'wrong_password');
        return _err('bad_credentials', '账号或密码不正确', status: 401);
      }
      // 登录成功：清掉失败计数
      db.execute('UPDATE staff SET failed_count=0, locked_until=NULL WHERE id=?', [rows.first['id']]);
      final staffId = staffId0;
      final token = SessionStore(db).create(
        staffId: staffId,
        ttl: const Duration(hours: 12),
        ip: req.headers['cf-connecting-ip'] ?? 'api',
        userAgent: req.headers['user-agent'],
      );
      return Response.ok(
        jsonEncode({'ok': true, 'data': {'id': staffId}}),
        headers: {
          'content-type': 'application/json; charset=utf-8',
          'set-cookie': buildSetCookie(token,
              ttl: const Duration(hours: 12),
              secure: (configOf(db, 'cookie_secure') ?? '0') == '1'),
        },
      );
    }

    // 迁移期兜底：还没配白名单账号时用老板密码
    final owner = db.select(
        "SELECT id, pin_hash FROM staff WHERE role='owner' ORDER BY created_at LIMIT 1");
    if (owner.isEmpty) return _err('no_account', '没有可用账号', status: 500);
    final stored = owner.first['pin_hash'] as String?;
    if (stored == null || stored.isEmpty) {
      return _err('need_setup', '管理员密码尚未设置，请先在网页端设置', status: 409);
    }
    if (!verifyPassword(pw, stored)) {
      return _err('bad_password', '密码不正确', status: 401);
    }
    final token = store.create(
      staffId: owner.first['id'] as String,
      ttl: const Duration(hours: 12),
      ip: req.headers['x-forwarded-for'] ?? 'api',
      userAgent: req.headers['user-agent'],
    );
    return Response.ok(
      jsonEncode({'ok': true, 'data': {'name': '管理员'}}),
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'set-cookie': buildSetCookie(token,
            ttl: const Duration(hours: 12),
            secure: (configOf(db, 'cookie_secure') ?? '0') == '1'),
      },
    );
  });

  router.post('/api/v1/logout', (Request req) {
    final t = tokenFromCookies(req.headers['cookie']);
    if (t != null) store.destroy(t);
    return _json(true);
  });

  router.get('/api/v1/me', (Request req) => guard(req, () {
        final id = staffOf(req);
        final r = db.select('SELECT id, name, role FROM staff WHERE id=?', [id]);
        return _json(r.isEmpty ? null : {
          'id': r.first['id'],
          'name': r.first['name'],
          'role': r.first['role'],
        });
      }));

  // ---------------- 数据看板 ----------------
  router.get('/api/v1/overview', (Request req) => guard(req, () {
        final today = DateTime.now();
        final d = today.toIso8601String().substring(0, 10);
        final month = d.substring(0, 7);

        // 已取消的预约不算业务量，否则看板数字虚高
        final todayBookings = _int(db.select(
          "SELECT COUNT(*) AS c FROM booking WHERE status!='cancelled' AND substr(created_at,1,10)=?", [d],
        ).first['c']);
        final pending = _int(db.select(
          "SELECT COUNT(*) AS c FROM booking WHERE status IN ('pending_deposit','confirmed','arrived')",
        ).first['c']);
        // 营业额 = 已核销 且 预约没被取消（历史脏数据也不会虚高）
        final monthRevenue = _int(db.select(
          "SELECT COALESCE(SUM(s.total_amount_cents),0) AS s FROM settlement s "
          "JOIN booking b ON b.id=s.booking_id "
          "WHERE s.status='settled' AND b.status!='cancelled' "
          "AND substr(s.settled_at,1,10) LIKE ?", ['$month%'],
        ).first['s']);
        // 现金流入 = 收款流水净额。定金退款会写一条负数流水，取消的单自动抵消；
        // 取消但没收定的单保留正数（钱确实进账了）。所以这里不需要额外过滤状态。
        final monthCash = _int(db.select(
          'SELECT COALESCE(SUM(amount_cents),0) AS s FROM payment_record '
          'WHERE is_external=1 AND substr(created_at,1,10) LIKE ?', ['$month%'],
        ).first['s']);
        // 今日登录失败次数：异常时看板会标红，提示有人试密码
        final loginFails = _int(db.select(
          "SELECT COUNT(*) AS c FROM audit_log WHERE action='auth.login_failed' "
          'AND substr(created_at,1,10)=?', [d],
        ).first['c']);
        final liab = db.select(
          "SELECT COALESCE(SUM(remaining_times - held_times),0) AS t, "
          'COALESCE(SUM(remaining_times * unit_value_cents),0) AS c '
          "FROM times_batch WHERE status='active'",
        ).first;

        // 近 7 天
        final trend = <Map<String, Object>>[];
        for (var i = 6; i >= 0; i--) {
          final day = today.subtract(Duration(days: i)).toIso8601String().substring(0, 10);
          // 趋势：对应显示影棚预约开始日期(start_at)，且排除已被取消的单据（正片/场照本身属于 track2 不在 booking 表中）
          final cnt = _int(db.select(
            "SELECT COUNT(*) AS c FROM booking WHERE status!='cancelled' AND substr(start_at,1,10)=?", [day],
          ).first['c']);
          final cash = _int(db.select(
            'SELECT COALESCE(SUM(amount_cents),0) AS s FROM payment_record '
            'WHERE is_external=1 AND substr(created_at,1,10)=?', [day],
          ).first['s']);
          trend.add({'date': day, 'bookings': cnt, 'cashCents': cash});
        }

        final recent = db.select(
          'SELECT b.order_no, b.customer_name, b.start_at, b.status, '
          'b.total_amount_cents, s.name AS studio_name FROM booking b '
          'JOIN studio s ON s.id=b.studio_id ORDER BY b.created_at DESC LIMIT 5',
        );

        return _json({
          'todayBookings': todayBookings,
          'pending': pending,
          'monthRevenueCents': monthRevenue,
          'monthCashCents': monthCash,
          'loginFailuresToday': loginFails,
          'liabilityTimes': _int(liab['t']),
          'liabilityCents': _int(liab['c']),
          'trend': trend,
          'recentBookings': recent
              .map((r) => {
                    'orderNo': r['order_no'],
                    'customer': r['customer_name'],
                    'studio': r['studio_name'],
                    'startAt': r['start_at'],
                    'status': r['status'],
                    'amountCents': _int(r['total_amount_cents']),
                  })
              .toList(),
        });
      }));

  // ---------------- 影棚 ----------------
  // 影棚列表：用户端要公开可见，后台也用同一个（含全部状态）
  List<Map<String, Object?>> studioRows({required bool onlyActive}) {
    final rows = db.select(
      'SELECT * FROM studio WHERE store_id=? ' +
          (onlyActive ? "AND status='active' " : '') +
          'ORDER BY sort_no',
      [storeId],
    );

    return rows.map((r) {
      return <String, Object?>{
        'id': r['id'],
        'name': r['name'],
        'capacity': _int(r['capacity']),
        'status': r['status'],
        'styles': (r['styles'] as String? ?? '')
            .split(',')
            .where((x) => x.isNotEmpty)
            .toList(),
        'areaSqm': _int(r['area_sqm']),
        'description': r['description'] ?? '',
        'coverFrom': r['cover_from'] ?? '#2A2F3A',
        'coverTo': r['cover_to'] ?? '#12151C',
        'imageUrl': (r['cover_image'] as String?)?.isNotEmpty == true
            ? '/uploads/${r['cover_image']}'
            : null,
        'pricePerHourCents': _int(r['price_per_hour_cents']),
      };
    }).toList();
  }

  // 公开：用户端影棚列表（只要上架的）
  router.get('/api/v1/public/studios', (Request req) => _json(studioRows(onlyActive: true)));

  // 后台：含下架的
  router.get('/api/v1/studios', (Request req) {
    if (staffOf(req) == null) {
      return _err('unauthorized', '未登录或会话已过期', status: 401);
    }
    return _json(studioRows(onlyActive: false));
  });

  // ---------------- 会员（次卡模型） ----------------
  router.get('/api/v1/members', (Request req) {
    final q = req.url.queryParameters;
    final keyword = (q['keyword'] ?? '').trim();
    final page = int.tryParse(q['page'] ?? '1') ?? 1;
    final size = int.tryParse(q['pageSize'] ?? '20') ?? 20;

    return guard(req, () {
      final where = StringBuffer('m.store_id = ?');
      final args = <Object>[storeId];
      if (keyword.isNotEmpty) {
        where.write(' AND (m.name LIKE ? OR m.phone LIKE ?)');
        args..add('%$keyword%')..add('%$keyword%');
      }
      final total = _int(db.select(
        'SELECT COUNT(*) AS c FROM member m WHERE $where', args,
      ).first['c']);

      final rows = db.select(
        'SELECT m.*, COALESCE(c.times_balance,0) AS times, '
        '(SELECT MIN(expiry_date) FROM times_batch tb WHERE tb.member_id=m.id '
        "AND tb.status='active' AND tb.remaining_times>tb.held_times) AS nearest "
        'FROM member m LEFT JOIN member_card c ON c.member_id=m.id '
        'WHERE $where ORDER BY m.created_at DESC LIMIT ? OFFSET ?',
        [...args, size, (page - 1) * size],
      );

      return _json({
        'total': total,
        'page': page,
        'pageSize': size,
        'items': rows
            .map((r) => {
                  'id': r['id'],
                  'name': r['name'],
                  'phone': r['phone'],
                  'note': r['note'],
                  'status': r['status'],
                  'timesBalance': _int(r['times']),
                  'nearestExpiry': r['nearest'],
                  // 注册通道：track2=场照/正片，studio=预约影棚，其余=未知
                  'source': (r['source'] ?? '').toString().isEmpty ? null : r['source'],
                  'sourceLabel': switch ((r['source'] ?? '').toString()) {
                    'track2' => '场照/正片',
                    'studio' => '预约影棚',
                    _ => '未知',
                  },
                  'createdAt': r['created_at'],
                })
            .toList(),
      });
    });
  });

  // 新建会员（旧后台下线后，这是唯一的建会员入口）
  router.post('/api/v1/members', (Request req) async {
    if (staffOf(req) == null) return _err('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final name = (f['name'] ?? '').trim();
    final phone = (f['phone'] ?? '').trim();
    if (name.isEmpty) return _err('bad_name', '请填写会员姓名');
    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) {
      return _err('bad_phone', '手机号格式不正确');
    }
    final dup = db.select(
      'SELECT id FROM member WHERE store_id=? AND phone=?', [storeId, phone],
    );
    if (dup.isNotEmpty) {
      return _err('duplicate', '该手机号已是会员', status: 409);
    }

    final id = 'm${DateTime.now().microsecondsSinceEpoch}';
    final now = DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);
    db.execute(
      'INSERT INTO member (id, store_id, name, phone, note, status, created_at, updated_at) '
      "VALUES (?,?,?,?,?,'normal',?,?)",
      [id, storeId, name, phone, f['note'] ?? '', now, now],
    );
    // member_card 以 member_id 作主键，没有独立 id 列
    db.execute(
      'INSERT INTO member_card (member_id, times_balance, lifetime_recharge_cents, updated_at) '
      'VALUES (?,0,0,?)',
      [id, now],
    );

    // 可选：同时设置取件码
    final pin = (f['pin'] ?? '').trim();
    if (RegExp(r'^\d{4}$').hasMatch(pin)) {
      db.execute('UPDATE member SET pin_hash=? WHERE id=?', [hashPassword(pin), id]);
    }

    return _json({'id': id, 'name': name, 'phone': phone, 'hasPin': pin.isNotEmpty});
  });

  router.get('/api/v1/members/<id>', (Request req, String id) => guard(req, () {
        final m = db.select('SELECT * FROM member WHERE id=?', [id]);
        if (m.isEmpty) return _err('not_found', '会员不存在', status: 404);
        final batches = db.select(
          'SELECT * FROM times_batch WHERE member_id=? ORDER BY expiry_date', [id],
        );
        final orders = db.select(
          'SELECT * FROM recharge_order WHERE member_id=? ORDER BY created_at DESC LIMIT 20',
          [id],
        );
        return _json({
          'id': id,
          'name': m.first['name'],
          'phone': m.first['phone'],
          'status': m.first['status'],
          'batches': batches
              .map((b) => {
                    'id': b['id'],
                    'totalTimes': _int(b['total_times']),
                    'remainingTimes': _int(b['remaining_times']),
                    'unitValueCents': _int(b['unit_value_cents']),
                    'expiryDate': b['expiry_date'],
                    'status': b['status'],
                  })
              .toList(),
          'recharges': orders
              .map((o) => {
                    'id': o['id'],
                    'orderNo': o['order_no'],
                    'payCents': _int(o['pay_cents']),
                    'totalTimes': _int(o['total_times']),
                    'status': o['status'],
                    'createdAt': o['created_at'],
                  })
              .toList(),
        });
      }));

  // ---------------- 预约 ----------------
  router.get('/api/v1/bookings', (Request req) {
    final q = req.url.queryParameters;
    final status = q['status'] ?? '';
    final keyword = (q['keyword'] ?? '').trim();
    final from = (q['from'] ?? '').trim();
    final to = (q['to'] ?? '').trim();
    final page = int.tryParse(q['page'] ?? '1') ?? 1;
    final size = int.tryParse(q['pageSize'] ?? '20') ?? 20;

    return guard(req, () {
      final where = StringBuffer('b.store_id = ?');
      final args = <Object>[storeId];
      if (status.isNotEmpty) {
        where.write(' AND b.status = ?');
        args.add(status);
      }
      if (from.isNotEmpty) {
        where.write(' AND substr(b.start_at,1,10) >= ?');
        args.add(from);
      }
      if (to.isNotEmpty) {
        where.write(' AND substr(b.start_at,1,10) <= ?');
        args.add(to);
      }
      if (keyword.isNotEmpty) {
        where.write(' AND (b.order_no LIKE ? OR b.customer_name LIKE ? OR b.customer_phone LIKE ?)');
        args..add('%$keyword%')..add('%$keyword%')..add('%$keyword%');
      }
      final total = _int(db.select(
        'SELECT COUNT(*) AS c FROM booking b WHERE $where', args,
      ).first['c']);

      final rows = db.select(
        'SELECT b.*, s.name AS studio_name, '
        'm.name AS member_name '
        'FROM booking b JOIN studio s ON s.id=b.studio_id '
        'LEFT JOIN member m ON m.id=b.member_id '
        'WHERE $where ORDER BY b.start_at DESC LIMIT ? OFFSET ?',
        [...args, size, (page - 1) * size],
      );

      return _json({
        'total': total,
        'page': page,
        'pageSize': size,
        'items': rows
            .map((r) => {
                  'id': r['id'],
                  'orderNo': r['order_no'],
                  'studioName': r['studio_name'],
                  'serviceName': r['service_name'],
                  'memberName': r['member_name'],
                  'customerName': r['customer_name'],
                  'customerPhone': r['customer_phone'],
                  'startAt': r['start_at'],
                  'endAt': r['end_at'],
                  'settleMode': r['settle_mode'],
                  'totalCents': _int(r['total_amount_cents']),
                  'depositPaidCents': _int(r['deposit_paid_cents']),
                  'status': r['status'],
                  'remark': r['remark'],
                  'createdAt': r['created_at'],
                })
            .toList(),
      });
    });
  });

  router.post('/api/v1/bookings/<id>/deposit', (Request req, String id) async {
    if (staffOf(req) == null) return _err('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    try {
      await ctx.repoOf(req).collectDeposit(
            bookingId: id,
            amountCents: int.tryParse(f['amountCents'] ?? '') ?? 0,
            channel: PayChannel.fromDb(f['channel'] ?? 'wechat'),
            operatorId: staffOf(req)!,
          );
      return _json({'ok': true});
    } catch (e) {
      return _err('deposit_failed', '$e');
    }
  });

  // 单条状态流转（批量操作在前端循环调用，保证每条都走同样的校验）
  router.post('/api/v1/bookings/<id>/status', (Request req, String id) async {
    if (staffOf(req) == null) return _err('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final status = f['status'] ?? '';
    // 加固：served 只能由 /api/v1/bookings/<id>/settle 产生（会写 settlement、扣次数）。
    // 直接置 served 等于绕过核销：营业额少记、次数白送，且该单会从待办里消失。
    const allowed = {'confirmed', 'arrived', 'cancelled'};
    if (!allowed.contains(status)) {
      return _err('bad_status', '状态不合法：$status');
    }
    final rows = db.select('SELECT * FROM booking WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return _err('not_found', '预约不存在', status: 404);
    final b = rows.first;

    if (status == 'cancelled') {
      if (_int(b['deposit_paid_cents']) > 0) {
        return _err('has_deposit', '已收定金，请先退款或没收后再取消', status: 409);
      }
      final settled = db
          .select('SELECT 1 FROM settlement WHERE booking_id=? LIMIT 1', [id]).isNotEmpty;
      if (settled) return _err('settled', '已核销的预约不能取消', status: 409);
    }

    final nowStr2 = DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);
    db.execute(
      'UPDATE booking SET status=?, updated_at=? WHERE id=?',
      [status, nowStr2, id],
    );
    if (status == 'cancelled') {
      TimesHold(db).release(id, now: nowStr2);
    }
    db.execute(
      'INSERT INTO booking_status_log (id, booking_id, from_status, to_status, operator_id, note, created_at) '
      'VALUES (?,?,?,?,?,?,?)',
      [
        'bsl${DateTime.now().microsecondsSinceEpoch}',
        id, b['status'], status, staffOf(req), 'API 批量操作',
        DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19),
      ],
    );
    return _json({'id': id, 'status': status});
  });

  router.post('/api/v1/bookings/<id>/cancel', (Request req, String id) async {
    if (staffOf(req) == null) return _err('unauthorized', '未登录', status: 401);
    final b = db.select('SELECT * FROM booking WHERE id=?', [id]);
    if (b.isEmpty) return _err('not_found', '预约不存在', status: 404);
    if (_int(b.first['deposit_paid_cents']) > 0) {
      return _err('has_deposit', '已收定金，请先退款或没收', status: 409);
    }
    // 已经核销（钱已经确认成营业额）的单不能取消，否则收入还在、单子却取消了
    final settled = db.select(
      "SELECT 1 FROM settlement WHERE booking_id=? AND status='settled' LIMIT 1", [id],
    ).isNotEmpty;
    if (settled) {
      return _err('already_settled', '这单已经核销入账，不能取消；如需退钱请走到店退款流程', status: 409);
    }
    final now = DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);
    db.execute(
      "UPDATE booking SET status='cancelled', updated_at=? WHERE id=?",
      [now, id],
    );
    // 会员卡冻结的次数要还回去
    TimesHold(db).release(id, now: now);
    return _json({'ok': true});
  });

  // ---------------- 客户登记 ----------------
  router.get('/api/v1/intakes', (Request req) => guard(req, () {
        final rows = db.select(
          "SELECT * FROM customer_intake WHERE store_id=? AND status='pending' "
          'ORDER BY created_at DESC LIMIT 100', [storeId],
        );
        return _json(rows
            .map((r) => {
                  'id': r['id'],
                  'code': r['code'],
                  'name': r['name'],
                  'phone': r['phone'],
                  'wechat': r['wechat'],
                  'preferDate': r['prefer_date'],
                  'note': r['note'],
                  'createdAt': r['created_at'],
                })
            .toList());
      }));

  // ---------------- 日结 ----------------
  router.get('/api/v1/dayclose', (Request req) => guard(req, () {
        final date = req.url.queryParameters['date'] ??
            DateTime.now().toIso8601String().substring(0, 10);
        final cash = _int(db.select(
          'SELECT COALESCE(SUM(amount_cents),0) AS s FROM payment_record '
          'WHERE store_id=? AND is_external=1 AND substr(created_at,1,10)=?',
          [storeId, date],
        ).first['s']);
        final revenue = _int(db.select(
          'SELECT COALESCE(SUM(total_amount_cents),0) AS s, '
          "COALESCE(SUM(times_used),0) AS t FROM settlement "
          "WHERE store_id=? AND status='settled' AND substr(settled_at,1,10)=?",
          [storeId, date],
        ).first['s']);
        final byChannel = db.select(
          'SELECT channel, SUM(amount_cents) AS s FROM payment_record '
          'WHERE store_id=? AND is_external=1 AND substr(created_at,1,10)=? '
          'GROUP BY channel', [storeId, date],
        );
        return _json({
          'date': date,
          'cashCents': cash,
          'revenueCents': revenue,
          'byChannel': byChannel
              .map((r) => {'channel': r['channel'], 'amountCents': _int(r['s'])})
              .toList(),
        });
      }));
}

/// CORS：允许前端跨域调用（Vite dev server 是 5173）
Middleware corsMiddleware(String allowedOrigin) {
  return (Handler inner) {
    return (Request req) async {
      if (req.method == 'OPTIONS') {
        return Response.ok('', headers: {
          'access-control-allow-origin': allowedOrigin,
          'access-control-allow-credentials': 'true',
          'access-control-allow-methods': 'GET, POST, OPTIONS',
          'access-control-allow-headers': 'content-type',
          'access-control-max-age': '86400',
        });
      }
      final res = await inner(req);
      return res.change(headers: {
        'access-control-allow-origin': allowedOrigin,
        'access-control-allow-credentials': 'true',
      });
    };
  };
}
