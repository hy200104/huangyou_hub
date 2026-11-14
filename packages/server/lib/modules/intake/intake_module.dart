import 'dart:math';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../src/qr_svg.dart' show isEncodableUrl, qrSvg;
import '../../src/views.dart' show intakeForm, intakeSuccess;

String _two(int n) => n.toString().padLeft(2, '0');

/// 顾客自助登记（公开页）与登记二维码。
///   GET  /intake / POST /intake / GET /intake/ok/<code> / GET /qr.svg
void mountIntakeModule(Router router, AppContext ctx) {
  final db = ctx.db;
  final storeId = ctx.storeId;

  Future<Map<String, String>> _form(Request req) => readForm(req);
  Response _html(String body, {int status = 200}) => htmlResponse(body, status: status);
  String? _config(Database db, String key) => configOf(db, key);
  DateTime now() => DateTime.now();
  String fmtDateTime(DateTime t) =>
      '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
  String newId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(9999).toString().padLeft(4, '0')}';

  String publicBaseUrl(Request req) {
    final configured = _config(db, 'public_base_url');
    if (configured != null && configured.trim().isNotEmpty) {
      return configured.trim().replaceAll(RegExp(r'/\$'), '');
    }
    final proto = req.headers['x-forwarded-proto'] ?? 'http';
    final host = req.headers['host'] ?? 'localhost';
    return '$proto://$host';
  }

  String storeName() {
    final r = db.select('SELECT name FROM store WHERE id=?', [storeId]);
    return r.isEmpty ? '影棚' : r.first['name'] as String;
  }

  router.get('/qr.svg', (Request req) {
    final scale = int.tryParse(req.url.queryParameters['scale'] ?? '') ?? 8;
    final url = '${publicBaseUrl(req)}/intake';
    if (!isEncodableUrl(url)) {
      return Response.badRequest(body: '地址不合法（需要 http/https 且 ≤200 字符）');
    }
    return Response.ok(qrSvg(url, scale: scale.clamp(4, 40)), headers: {
      'content-type': 'image/svg+xml; charset=utf-8',
      'cache-control': 'no-store',
    });
  });
  // ================= 客户自助登记（公开，免登录） =================
  final intakeHits = <String, List<DateTime>>{};

  bool intakeEnabled() => (_config(db, 'intake_enabled') ?? '1') == '1';

  String newIntakeCode() {
    const alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
    final r = Random();
    for (var attempt = 0; attempt < 20; attempt++) {
      final code = List.generate(4, (_) => alphabet[r.nextInt(alphabet.length)]).join();
      final dup = db.select(
        'SELECT 1 FROM customer_intake WHERE store_id=? AND code=?',
        [storeId, code],
      );
      if (dup.isEmpty) return code;
    }
    return DateTime.now().millisecondsSinceEpoch.toString().substring(8);
  }

  /// 服务项目已退役，登记表不再选项目
  List<({String id, String name})> intakeServices() => const [];


  router.get('/intake', (Request req) {
    if (!intakeEnabled()) {
      return _html('<h1>暂未开放</h1><p>本店暂未开启自助登记。</p>', status: 404);
    }
    return _html(intakeForm(storeName: storeName(), services: intakeServices()));
  });

  router.post('/intake', (Request req) async {
    if (!intakeEnabled()) {
      return _html('<h1>暂未开放</h1>', status: 404);
    }
    final f = await _form(req);

    Map<String, String> keep() => {
          'name': f['name'] ?? '',
          'phone': f['phone'] ?? '',
          'wechat': f['wechat'] ?? '',
          'prefer_date': f['prefer_date'] ?? '',
          'note': f['note'] ?? '',
        };

    Response bad(String msg) =>
        _html(intakeForm(
          storeName: storeName(),
          services: intakeServices(),
          error: msg,
          values: keep(),
        ), status: 400);

    // 蜜罐：机器人会填隐藏字段。静默丢弃，但给它一个"成功"页面。
    if ((f['website'] ?? '').isNotEmpty) {
      return _html(intakeSuccess(code: '----', storeName: storeName()));
    }

    final ip = req.headers['x-forwarded-for']?.split(',').first.trim() ??
        req.headers['x-real-ip'] ??
        'local';

    // 同 IP 限频
    final limit = int.tryParse(_config(db, 'intake_rate_limit_per_hour') ?? '5') ?? 5;
    final t = now();
    final hits = (intakeHits[ip] ??= [])
      ..removeWhere((x) => t.difference(x).inHours >= 1);
    if (hits.length >= limit) {
      return bad('提交太频繁了，请过一会儿再试');
    }

    final name = (f['name'] ?? '').trim();
    final phone = (f['phone'] ?? '').trim();
    if (name.isEmpty || name.length > 20) return bad('请填写姓名（20 字以内）');
    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) return bad('手机号格式不对，请检查');
    if ((f['consent'] ?? '') != '1') return bad('请先同意信息收集说明');

    // 同一手机号 24 小时内最多 2 次，防止误触和刷单
    final recent = db.select(
      'SELECT COUNT(*) AS c FROM customer_intake WHERE store_id=? AND phone=? '
      "AND created_at >= datetime(?, '-1 day')",
      [storeId, phone, fmtDateTime(t)],
    ).first['c'] as int;
    if (recent >= 2) {
      return bad('这个手机号刚刚登记过了，我们很快就会联系你');
    }
    hits.add(t);

    final code = newIntakeCode();
    db.execute(
      'INSERT INTO customer_intake (id, store_id, code, name, phone, wechat, '
      'prefer_date, note, consent_at, consent_version, status, '
      'ip, user_agent, created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        newId(),
        storeId,
        code,
        name,
        phone,
        (f['wechat'] ?? '').trim().isEmpty ? null : f['wechat']!.trim(),
        (f['prefer_date'] ?? '').isEmpty ? null : f['prefer_date'],
        (f['note'] ?? '').trim().isEmpty ? null : f['note']!.trim(),
        fmtDateTime(t),
        _config(db, 'intake_notice_version') ?? 'v1',
        'pending',
        ip,
        req.headers['user-agent'],
        fmtDateTime(t),
      ],
    );
    return Response.found('/intake/ok/$code');
  });

  router.get('/intake/ok/<code>', (Request req, String code) {
    return _html(intakeSuccess(code: code, storeName: storeName()));
  });

}
