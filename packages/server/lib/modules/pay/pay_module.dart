import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../src/audit.dart';
import '../../src/secret_box.dart';
import '../../src/qr_svg.dart' show qrSvg;
import '../../src/auth.dart';
import 'alipay_channel.dart';
import 'channel.dart';
import 'credit.dart';
import 'mock_channel.dart';
import 'wechat_channel.dart';

/// 支付：下单出二维码 → 回调/轮询确认 → 自动入账。
///
/// 支持三个通道：
///   wechat 微信 Native 扫码
///   alipay 支付宝当面付
///   mock   本地联调（后台开关控制，不产生真钱）
void mountPayModule(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final storeId = ctx.storeId;

  /// 敏感配置（私钥、密钥）落库前加密，读出时解密；老的明文值也能读
  const secretKeys = {
    'wechat_api_v3_key', 'wechat_private_key', 'alipay_private_key', 'alipay_public_key',
  };
  String cfg(String key) {
    final raw = (configOf(db, key) ?? '').trim();
    if (raw.isEmpty) return raw;
    return secretKeys.contains(key) ? SecretBox.instance.open(raw).trim() : raw;
  }
  String nowStr() => DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);
  String? staffOf(Request req) => store.validate(tokenFromCookies(req.headers['cookie']));

  Response ok(Object? data) => Response.ok(
        jsonEncode({'ok': true, 'data': data}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
  Response fail(String code, String msg, {int status = 400}) => Response(
        status,
        body: jsonEncode({'ok': false, 'error': {'code': code, 'message': msg}}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  /// 在线支付总开关（默认关闭）。
  /// 关着的时候：顾客端拿不到二维码、下单接口直接拒绝，
  /// 流程回到「提交预约 → 店家确认收款」。
  bool payEnabled() => cfg('pay_enabled') == '1';

  MockChannel mockCh() => MockChannel(
        enabled: cfg('pay_mock_enabled') == '1',
        baseUrl: cfg('public_base_url').isEmpty ? 'https://huangyou.win' : cfg('public_base_url'),
        billProvider: (day) => _mockBill(db, day.toIso8601String().substring(0, 10)),
      );
  WechatChannel wechatCh() => WechatChannel(
        mchId: cfg('wechat_mch_id'),
        appId: cfg('wechat_app_id'),
        apiV3Key: cfg('wechat_api_v3_key'),
        serialNo: cfg('wechat_serial_no'),
        privateKeyPem: cfg('wechat_private_key'),
      );
  AlipayChannel alipayCh() => AlipayChannel(
        appId: cfg('alipay_app_id'),
        privateKeyPem: cfg('alipay_private_key'),
        publicKeyPem: cfg('alipay_public_key'),
      );

  PayChannel? channelOf(String code) => switch (code) {
        'wechat' => wechatCh(),
        'alipay' => alipayCh(),
        'mock' => mockCh(),
        _ => null,
      };

  /// 订单金额与业务校验，返回 (金额, 主题) 或 null
  ({int amount, String subject})? orderInfo(String kind, String orderId) {
    if (kind == 'event') {
      final r = db.select(
        'SELECT amount_cents, is_mutual, customer_name FROM event_order WHERE id=? AND store_id=?',
        [orderId, storeId],
      );
      if (r.isEmpty) return null;
      if ((r.first['is_mutual'] as int? ?? 0) == 1) return null; // 互勉免费，不用付款
      return (amount: r.first['amount_cents'] as int, subject: '场照拍摄 · ${r.first['customer_name']}');
    }
    if (kind == 'photo') {
      final r = db.select(
        'SELECT amount_cents, customer_name FROM photo_order WHERE id=? AND store_id=?',
        [orderId, storeId],
      );
      if (r.isEmpty) return null;
      return (amount: r.first['amount_cents'] as int, subject: '正片拍摄 · ${r.first['customer_name']}');
    }
    return null;
  }

  /// 记一条「钱到了但单据不认」的异常，后台要能看到并退款
  void _recordAnomaly(String outTradeNo, String orderKind, String orderId, int amountCents,
      String channel, String txnId, String reason) {
    db.execute(
      "UPDATE pay_intent SET status='paid', transaction_id=?, paid_at=?, anomaly=? "
      'WHERE out_trade_no=?',
      [txnId, nowStr(), reason, outTradeNo],
    );
    writeAudit(db,
        storeId: storeId,
        operatorId: null,
        action: 'pay.anomaly',
        entityType: 'pay_intent',
        entityId: outTradeNo,
        after: {
          'reason': reason,
          'orderKind': orderKind,
          'orderId': orderId,
          'amountCents': amountCents,
          'channel': channel,
        },
        terminal: 'api');
  }

  /// 收款成功后的统一入账：走 Track2Credit（和手工确认收款共用同一套逻辑）
  bool settleOrder(String kind, String orderId, int amountCents, String channel, String txnId,
      {String outTradeNo = ''}) {
    final credit = Track2Credit(db, storeId: storeId);

    // 订单已取消时，钱到了也不能算收款：记成异常单，等店家退款
    if (credit.orderCancelled(kind, orderId)) {
      _recordAnomaly(outTradeNo, kind, orderId, amountCents, channel, txnId, 'paid_after_cancel');
      return false;
    }
    if (credit.alreadyPaid(kind, orderId)) return false;

    final ok = credit.credit(
      kind: kind,
      orderId: orderId,
      amountCents: amountCents,
      channel: channel,
      transactionId: txnId,
    );
    if (ok) {
      db.execute(
        'UPDATE pay_intent SET status=?, transaction_id=?, paid_at=? '
        'WHERE order_kind=? AND order_id=?',
        ['paid', txnId, nowStr(), kind, orderId],
      );
    }
    return ok;
  }

  // ---------------- 可用通道 ----------------
  router.get('/api/v1/pay/channels', (Request req) {
    final on = payEnabled();
    return ok({
      'enabled': on,
      'channels': [
        {'code': 'wechat', 'name': '微信支付', 'ready': on && wechatCh().ready},
        {'code': 'alipay', 'name': '支付宝', 'ready': on && alipayCh().ready},
        {'code': 'mock', 'name': '模拟支付（联调）', 'ready': on && mockCh().ready},
      ],
    });
  });

  // ---------------- 下单出二维码 ----------------
  router.post('/api/v1/pay/intent', (Request req) async {
    final f = await readForm(req);
    final kind = (f['orderKind'] ?? '').trim();
    final orderId = (f['orderId'] ?? '').trim();
    final channelCode = (f['channel'] ?? 'wechat').trim();

    if (!payEnabled()) {
      return fail('pay_disabled', '在线支付未开启，下单请走后台确认收款', status: 409);
    }
    if (!['event', 'photo'].contains(kind)) return fail('bad_kind', '订单类型不合法');
    final info = orderInfo(kind, orderId);
    if (info == null) return fail('not_found', '订单不存在，或这单不需要付款', status: 404);
    if (info.amount <= 0) return fail('no_amount', '订单金额为 0，不需要付款');

    final ch = channelOf(channelCode);
    if (ch == null) return fail('bad_channel', '不支持的支付渠道');
    if (!ch.ready) {
      return fail('channel_not_ready', '${ch.code} 通道还没配置好，请先在后台填密钥', status: 409);
    }

    final outTradeNo = newOutTradeNo(kind == 'event' ? 'EV' : 'PH');
    final base = cfg('public_base_url').isEmpty ? '' : cfg('public_base_url');
    final notifyUrl = '$base/api/v1/pay/callback/$channelCode';

    try {
      final intent = await ch.create(
        outTradeNo: outTradeNo,
        amountCents: info.amount,
        subject: info.subject,
        notifyUrl: notifyUrl,
      );
      db.execute(
        'INSERT INTO pay_intent (id, store_id, order_kind, order_id, out_trade_no, channel, '
        'amount_cents, qr_content, status, expire_at, created_at) '
        "VALUES (?,?,?,?,?,?,?,?,'pending',?,?)",
        [
          'pi${DateTime.now().microsecondsSinceEpoch}', storeId, kind, orderId,
          outTradeNo, channelCode, info.amount, intent.qrContent,
          intent.expireAt.toIso8601String().replaceFirst('T', ' ').substring(0, 19),
          nowStr(),
        ],
      );
      return ok({
        'outTradeNo': outTradeNo,
        'channel': channelCode,
        'amountCents': info.amount,
        'qrContent': intent.qrContent,
        'expireAt': intent.expireAt.toIso8601String(),
      });
    } on PayChannelException catch (e) {
      return fail(e.code, e.message, status: 409);
    } catch (e) {
      return fail('pay_create_failed', '$e', status: 500);
    }
  });

  // ---------------- 查单（前端轮询 + 掉单补偿）----------------
  router.get('/api/v1/pay/intent/<outTradeNo>', (Request req, String outTradeNo) async {
    final rows = db.select(
      'SELECT * FROM pay_intent WHERE out_trade_no=? AND store_id=?', [outTradeNo, storeId],
    );
    if (rows.isEmpty) return fail('not_found', '支付单不存在', status: 404);
    final row = rows.first;

    if (row['status'] == 'pending') {
      // 主动查单：用户付了但回调丢了的情况靠这里补
      final ch = channelOf(row['channel'] as String);
      if (ch != null && ch.ready) {
        try {
          final q = await ch.query(outTradeNo);
          if (q.state == PayState.paid && q.paidAmountCents >= (row['amount_cents'] as int)) {
            settleOrder(row['order_kind'] as String, row['order_id'] as String,
                q.paidAmountCents, row['channel'] as String, q.transactionId ?? '',
                outTradeNo: outTradeNo);
            db.execute('UPDATE pay_intent SET status=? WHERE out_trade_no=?', ['paid', outTradeNo]);
            return ok({'status': 'paid', 'orderKind': row['order_kind'], 'orderId': row['order_id']});
          }
        } catch (_) {
          // 查单失败不影响前端继续轮询
        }
      }
    }

    final fresh = db.select('SELECT status FROM pay_intent WHERE out_trade_no=?', [outTradeNo]).first;
    return ok({
      'status': fresh['status'],
      'orderKind': row['order_kind'],
      'orderId': row['order_id'],
      'amountCents': row['amount_cents'],
      'channel': row['channel'],
    });
  });

  // ---------------- 微信回调 ----------------
  router.post('/api/v1/pay/callback/wechat', (Request req) async {
    final body = await req.readAsString();
    final ch = wechatCh();
    if (!ch.ready) return Response(500, body: 'channel not configured');
    final cb = await ch.verifyCallback(headers: req.headers, body: body);
    if (cb == null) return Response(400, body: jsonEncode({'code': 'FAIL', 'message': '验签失败'}));
    final row = db.select('SELECT * FROM pay_intent WHERE out_trade_no=?', [cb.outTradeNo]);
    if (row.isEmpty) return Response(404, body: jsonEncode({'code': 'FAIL'}));
    settleOrder(row.first['order_kind'] as String, row.first['order_id'] as String,
        cb.paidAmountCents, 'wechat', cb.transactionId, outTradeNo: cb.outTradeNo);
    return Response.ok(jsonEncode({'code': 'SUCCESS', 'message': '成功'}),
        headers: {'content-type': 'application/json'});
  });

  // ---------------- 支付宝回调 ----------------
  router.post('/api/v1/pay/callback/alipay', (Request req) async {
    final body = await req.readAsString();
    final ch = alipayCh();
    if (!ch.ready) return Response(500, body: 'fail');
    final cb = await ch.verifyCallback(headers: req.headers, body: body);
    if (cb == null) return Response.ok('fail');
    final row = db.select('SELECT * FROM pay_intent WHERE out_trade_no=?', [cb.outTradeNo]);
    if (row.isEmpty) return Response.ok('fail');
    settleOrder(row.first['order_kind'] as String, row.first['order_id'] as String,
        cb.paidAmountCents, 'alipay', cb.transactionId, outTradeNo: cb.outTradeNo);
    return Response.ok('success');
  });

  // ---------------- 把二维码内容渲染成 SVG（前端 <img> 直接用）----------------
  router.get('/api/v1/pay/qr', (Request req) {
    final text = (req.url.queryParameters['text'] ?? '').trim();
    if (text.isEmpty) return fail('bad_text', '缺少二维码内容');
    if (text.length > 1024) return fail('too_long', '内容太长');
    try {
      final svg = qrSvg(text, scale: 6, quiet: 2);
      return Response.ok(svg, headers: {
        'content-type': 'image/svg+xml; charset=utf-8',
        'cache-control': 'public, max-age=300',
      });
    } catch (e) {
      return fail('qr_failed', '$e', status: 500);
    }
  });

  // ---------------- 模拟支付：手机扫码打开就"付款成功" ----------------
  router.get('/api/v1/pay/mock/<outTradeNo>', (Request req, String outTradeNo) async {
    if (!payEnabled() || cfg('pay_mock_enabled') != '1') {
      return fail('mock_disabled', '模拟支付未开启', status: 404);
    }
    final row = db.select('SELECT * FROM pay_intent WHERE out_trade_no=?', [outTradeNo]);
    if (row.isEmpty) return fail('not_found', '支付单不存在', status: 404);
    if (row.first['status'] == 'pending') {
      settleOrder(row.first['order_kind'] as String, row.first['order_id'] as String,
          row.first['amount_cents'] as int, 'mock', 'MOCK${DateTime.now().millisecondsSinceEpoch}',
          outTradeNo: outTradeNo);
      db.execute('UPDATE pay_intent SET status=? WHERE out_trade_no=?', ['paid', outTradeNo]);
    }
    return Response.ok(
      '<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
      '<div style="font:16px/1.7 -apple-system,sans-serif;padding:40px 20px;text-align:center">'
      '<div style="font-size:44px">✅</div><h2>模拟支付成功</h2>'
      '<p style="color:#666">这只是一次联调，没有真实扣款</p>'
      '<p style="color:#999;font-size:13px">订单号 $outTradeNo</p></div>',
      headers: {'content-type': 'text/html; charset=utf-8'},
    );
  });

  // ---------------- 后台：退款 ----------------
  router.post('/api/v1/admin/pay/refund', (Request req) async {
    final staff = staffOf(req);
    if (staff == null) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final outTradeNo = (f['outTradeNo'] ?? '').trim();
    final reason = (f['reason'] ?? '').trim();

    final rows = db.select('SELECT * FROM pay_intent WHERE out_trade_no=? AND store_id=?',
        [outTradeNo, storeId]);
    if (rows.isEmpty) return fail('not_found', '支付单不存在', status: 404);
    final row = rows.first;
    if (row['status'] == 'refunded') return fail('already_refunded', '这单已经退过款了', status: 409);
    if (row['status'] != 'paid') return fail('not_paid', '这单还没付款，不能退款', status: 409);

    final channelCode = row['channel'] as String;
    final ch = channelOf(channelCode);
    if (ch == null || !ch.ready) {
      return fail('channel_not_ready', '支付渠道不可用，请到商户平台手动退款', status: 409);
    }

    final total = row['amount_cents'] as int;
    final refundCents = int.tryParse((f['amountCents'] ?? '').trim()) ?? total;
    if (refundCents <= 0 || refundCents > total) {
      return fail('bad_amount', '退款金额不合法（1 分 ~ 订单金额）');
    }
    // 加固：当前只支持整单全额退款。部分退款也会把整单冲销为已退款并取消订单、
    // 归还名额，形成「只退 10 元但收入清零、名额释放」的账实不符。
    if (refundCents != total) {
      return fail('partial_not_supported',
          '当前只支持整单全额退款（须等于订单金额 ${total ~/ 100} 元）', status: 409);
    }

    final outRefundNo = 'RF${outTradeNo}';
    try {
      final r = await ch.refund(
        outTradeNo: outTradeNo,
        outRefundNo: outRefundNo,
        refundCents: refundCents,
        totalCents: total,
        reason: reason,
      );
      if (!r.ok) return fail('refund_failed', r.message ?? '渠道拒绝了退款', status: 409);

      final kind = row['order_kind'] as String;
      final orderId = row['order_id'] as String;
      db.execute('BEGIN IMMEDIATE');
      try {
        db.execute("UPDATE track2_payment SET status='refunded' WHERE order_kind=? AND order_id=?",
            [kind, orderId]);
        db.execute("UPDATE pay_intent SET status='refunded' WHERE out_trade_no=?", [outTradeNo]);
        // 退款即取消订单；场照要把名额还回去
        if (kind == 'event') {
          final ev = db.select('SELECT slot_id, status FROM event_order WHERE id=?', [orderId]);
          if (ev.isNotEmpty && ev.first['status'] != 'cancelled') {
            db.execute('UPDATE show_slot SET left_count = left_count + 1 WHERE id=?',
                [ev.first['slot_id']]);
          }
          db.execute("UPDATE event_order SET status='cancelled', updated_at=? WHERE id=?",
              [nowStr(), orderId]);
        } else {
          db.execute("UPDATE photo_order SET status='cancelled', updated_at=? WHERE id=?",
              [nowStr(), orderId]);
        }
        db.execute('COMMIT');
      } catch (e) {
        db.execute('ROLLBACK');
        return fail('refund_local_failed', '渠道已退但本地记账失败：$e', status: 500);
      }

      writeAudit(db,
          storeId: storeId,
          operatorId: staff,
          action: '$kind.refund',
          entityType: kind == 'event' ? 'event_order' : 'photo_order',
          entityId: orderId,
          after: {'refundCents': refundCents, 'channel': channelCode, 'refundId': r.refundId, 'reason': reason});

      return ok({
        'outTradeNo': outTradeNo,
        'refundCents': refundCents,
        'refundId': r.refundId,
        'message': r.message,
      });
    } on PayChannelException catch (e) {
      return fail(e.code, e.message, status: 409);
    } catch (e) {
      return fail('refund_failed', '$e', status: 500);
    }
  });

  // ---------------- 后台：对账 ----------------
  router.post('/api/v1/admin/pay/reconcile', (Request req) async {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final dateStr = (f['date'] ?? '').trim().isEmpty
        ? DateTime.now().toIso8601String().substring(0, 10)
        : (f['date'] as String).trim();
    final channelCode = (f['channel'] ?? 'wechat').trim();

    final ch = channelOf(channelCode);
    if (ch == null || !ch.ready) {
      return fail('channel_not_ready', '支付渠道不可用，无法对账', status: 409);
    }

    // 本地账：当天该渠道所有已支付的支付单
    final locals = db.select(
      "SELECT out_trade_no, amount_cents, transaction_id FROM pay_intent "
      "WHERE store_id=? AND channel=? AND status IN ('paid','refunded') "
      "AND substr(created_at,1,10)=?",
      [storeId, channelCode, dateStr],
    );
    final localMap = {
      for (final r in locals) r['out_trade_no'] as String: r['amount_cents'] as int,
    };

    List<BillRow> remote;
    try {
      remote = channelCode == 'mock'
          ? _mockBill(db, dateStr)
          : await ch.downloadBill(DateTime.parse(dateStr));
    } on PayChannelException catch (e) {
      return fail(e.code, e.message, status: 409);
    } catch (e) {
      return fail('bill_failed', '下载对账单失败：$e', status: 500);
    }

    final remoteMap = {for (final r in remote) r.outTradeNo: r.amountCents};
    final onlyLocal = localMap.keys.where((k) => !remoteMap.containsKey(k)).toList();
    final onlyRemote = remoteMap.keys.where((k) => !localMap.containsKey(k)).toList();
    final mismatch = <Map<String, Object>>[];
    for (final k in localMap.keys) {
      final r = remoteMap[k];
      if (r != null && r != localMap[k]) {
        mismatch.add({'outTradeNo': k, 'local': localMap[k]!, 'remote': r});
      }
    }

    final localTotal = localMap.values.fold<int>(0, (a, b) => a + b);
    final remoteTotal = remoteMap.values.fold<int>(0, (a, b) => a + b);
    final result = {
      'date': dateStr,
      'channel': channelCode,
      'localCount': localMap.length,
      'remoteCount': remoteMap.length,
      'localTotalCents': localTotal,
      'remoteTotalCents': remoteTotal,
      'diffCents': localTotal - remoteTotal,
      'balanced': onlyLocal.isEmpty && onlyRemote.isEmpty && mismatch.isEmpty,
      'onlyLocal': onlyLocal.take(50).toList(),
      'onlyRemote': onlyRemote.take(50).toList(),
      'amountMismatch': mismatch.take(50).toList(),
      'checkedAt': nowStr(),
    };

    db.execute(
      'INSERT INTO app_config (key, value, updated_at) VALUES (?,?,?) '
      'ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at',
      ['last_reconcile', jsonEncode(result), nowStr()],
    );
    writeAudit(db,
        storeId: storeId,
        operatorId: staffOf(req),
        action: 'pay.reconcile',
        entityType: 'pay_intent',
        entityId: dateStr,
        after: {'channel': channelCode, 'balanced': result['balanced'], 'diffCents': result['diffCents']});

    return ok(result);
  });

  router.get('/api/v1/admin/pay/reconcile', (Request req) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final raw = cfg('last_reconcile');
    if (raw.isEmpty) return ok(null);
    try {
      return ok(jsonDecode(raw));
    } catch (_) {
      return ok(null);
    }
  });

  // ---------------- 后台：支付配置 ----------------
  router.get('/api/v1/admin/pay-config', (Request req) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    return ok({
      'enabled': payEnabled(),
      'mockEnabled': cfg('pay_mock_enabled') == '1',
      'publicBaseUrl': cfg('public_base_url'),
      'wechat': {
        'mchId': cfg('wechat_mch_id'),
        'appId': cfg('wechat_app_id'),
        'serialNo': cfg('wechat_serial_no'),
        'apiV3KeySet': cfg('wechat_api_v3_key').isNotEmpty,
        'privateKeySet': cfg('wechat_private_key').isNotEmpty,
        'ready': wechatCh().ready,
      },
      'alipay': {
        'appId': cfg('alipay_app_id'),
        'privateKeySet': cfg('alipay_private_key').isNotEmpty,
        'publicKeySet': cfg('alipay_public_key').isNotEmpty,
        'ready': alipayCh().ready,
      },
    });
  });

  router.post('/api/v1/admin/pay-config', (Request req) async {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);

    void put(String key, String value) => db.execute(
          'INSERT INTO app_config (key, value, updated_at) VALUES (?,?,?) '
          'ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at',
          [
            key,
            secretKeys.contains(key) && value.isNotEmpty
                ? SecretBox.instance.seal(value)
                : value,
            nowStr(),
          ],
        );

    const map = {
      'publicBaseUrl': 'public_base_url',
      'wechatMchId': 'wechat_mch_id',
      'wechatAppId': 'wechat_app_id',
      'wechatSerialNo': 'wechat_serial_no',
      'wechatApiV3Key': 'wechat_api_v3_key',
      'wechatPrivateKey': 'wechat_private_key',
      'alipayAppId': 'alipay_app_id',
      'alipayPrivateKey': 'alipay_private_key',
      'alipayPublicKey': 'alipay_public_key',
    };
    for (final e in map.entries) {
      if (!f.containsKey(e.key)) continue;
      put(e.value, (f[e.key] ?? '').trim());
    }
    if (f.containsKey('payEnabled')) {
      put('pay_enabled', (f['payEnabled'] == '1' || f['payEnabled'] == 'true') ? '1' : '0');
    }
    if (f.containsKey('mockEnabled')) {
      put('pay_mock_enabled', (f['mockEnabled'] == '1' || f['mockEnabled'] == 'true') ? '1' : '0');
    }

    writeAudit(db,
        storeId: storeId,
        operatorId: staffOf(req),
        action: 'pay.config',
        entityType: 'app_config',
        entityId: 'pay',
        after: {'keys': f.keys.toList()});
    return ok({
      'enabled': payEnabled(),
      'wechatReady': wechatCh().ready,
      'alipayReady': alipayCh().ready,
      'mockEnabled': cfg('pay_mock_enabled') == '1',
    });
  });

  // ---------------- 后台：支付流水 ----------------
  router.get('/api/v1/admin/pay-intents', (Request req) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final rows = db.select(
      'SELECT * FROM pay_intent WHERE store_id=? ORDER BY created_at DESC LIMIT 50', [storeId],
    );
    return ok(rows
        .map((r) => {
              'outTradeNo': r['out_trade_no'],
              'orderKind': r['order_kind'],
              'orderId': r['order_id'],
              'channel': r['channel'],
              'amountCents': r['amount_cents'],
              'status': r['status'],
              'anomaly': r['anomaly'],
              'transactionId': r['transaction_id'],
              'createdAt': r['created_at'],
              'paidAt': r['paid_at'],
            })
        .toList());
  });
}

/// 模拟渠道账单：拿本地已支付的支付单充当"渠道账单"，
/// 用来验证对账逻辑本身；真实渠道会去下载官方账单。
List<BillRow> _mockBill(Database db, String dateStr) {
  final rows = db.select(
    "SELECT out_trade_no, amount_cents, transaction_id FROM pay_intent "
    "WHERE channel='mock' AND status IN ('paid','refunded') AND substr(created_at,1,10)=?",
    [dateStr],
  );
  return rows
      .map((r) => BillRow(
            outTradeNo: r['out_trade_no'] as String,
            transactionId: (r['transaction_id'] as String?) ?? '',
            amountCents: r['amount_cents'] as int,
          ))
      .toList();
}

/// 建表（放这里，db.dart 启动时调用）
void ensurePayTables(Database db) {
  db.execute('''
    CREATE TABLE IF NOT EXISTS pay_intent (
      id             TEXT PRIMARY KEY,
      store_id       TEXT NOT NULL,
      order_kind     TEXT NOT NULL CHECK (order_kind IN ('event','photo')),
      order_id       TEXT NOT NULL,
      out_trade_no   TEXT NOT NULL UNIQUE,
      channel        TEXT NOT NULL,
      amount_cents   INTEGER NOT NULL,
      qr_content     TEXT NOT NULL,
      status         TEXT NOT NULL DEFAULT 'pending'
                     CHECK (status IN ('pending','paid','closed','refunded')),
      transaction_id TEXT,
      expire_at      TEXT,
      paid_at        TEXT,
      created_at     TEXT NOT NULL
    )
  ''');
  db.execute('CREATE INDEX IF NOT EXISTS idx_pay_intent_order ON pay_intent(order_kind, order_id)');
  db.execute('CREATE INDEX IF NOT EXISTS idx_pay_intent_status ON pay_intent(status, created_at)');
}
