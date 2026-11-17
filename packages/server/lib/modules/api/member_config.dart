import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/app_context.dart';
import '../../src/auth.dart';
import '../../core/http.dart';
import 'member_common.dart';

/// 公开配置（收款码 / 正片价 / Turnstile siteKey）与后台配置读写
void mountMemberConfigApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;

  final a = MemberApi(ctx, sessions: sessions);
  Response ok(Object? d) => a.ok(d);
  Response fail(String code, String msg, {int status = 400}) => a.fail(code, msg, status: status);
  String? staffOf(Request req) => a.staffOf(req);
  String nowStr() => a.nowStr();
  String? _qrUrl(String key) => a.qrUrl(key);

  // ---------------- 前端需要的公开配置 ----------------
  router.get('/api/v1/public/config', (Request req) {
    return ok({
      'turnstileSiteKey': configOf(db, 'turnstile_site_key') ?? '',
      'photoPriceCents': int.tryParse(configOf(db, 'photo_price_cents') ?? '') ?? 8000,
      'photoServiceName': configOf(db, 'photo_service_name') ?? '正片拍摄',
      'shopName': configOf(db, 'shop_name') ?? '',
      'shopAddress': configOf(db, 'shop_address') ?? '',
      'shopLat': configOf(db, 'shop_lat') ?? '',
      'shopLng': configOf(db, 'shop_lng') ?? '',
      'shopPhone': configOf(db, 'shop_phone') ?? '',
      'payQrWechat': _qrUrl('pay_qr_wechat'),
      'payQrAlipay': _qrUrl('pay_qr_alipay'),
      // 正片/场照专用收款码，和会员充值那张分开
      'photoQrWechat': _qrUrl('pay_qr_photo_wechat'),
      'photoQrAlipay': _qrUrl('pay_qr_photo_alipay'),
      'payNotice': configOf(db, 'pay_notice') ?? '',
    });
  });


  // ---------------- 后台：Turnstile 密钥配置 ----------------
  router.get('/api/v1/admin/config', (Request req) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final secret = configOf(db, 'turnstile_secret') ?? '';
    return ok({
      'turnstileSiteKey': configOf(db, 'turnstile_site_key') ?? '',
      // 不回传明文密钥，只告诉前端配没配
      'turnstileSecretSet': secret.isNotEmpty,
      'turnstileEnabled': (configOf(db, 'turnstile_enabled') ?? '0') == '1',
      'gatePassHours': int.tryParse(configOf(db, 'gate_pass_hours') ?? '') ?? 12,
      'photoPriceCents': int.tryParse(configOf(db, 'photo_price_cents') ?? '') ?? 8000,
      'photoServiceName': configOf(db, 'photo_service_name') ?? '正片拍摄',
      'payQrWechat': _qrUrl('pay_qr_wechat'),
      'payQrAlipay': _qrUrl('pay_qr_alipay'),
      // 正片/场照专用收款码，和会员充值那张分开
      'photoQrWechat': _qrUrl('pay_qr_photo_wechat'),
      'photoQrAlipay': _qrUrl('pay_qr_photo_alipay'),
      'payNotice': configOf(db, 'pay_notice') ?? '',
      'shopName': configOf(db, 'shop_name') ?? '',
      'shopAddress': configOf(db, 'shop_address') ?? '',
      'shopLat': configOf(db, 'shop_lat') ?? '',
      'shopLng': configOf(db, 'shop_lng') ?? '',
      'shopPhone': configOf(db, 'shop_phone') ?? '',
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

    for (final key in ['shopName', 'shopAddress', 'shopLat', 'shopLng', 'shopPhone']) {
      if (!f.containsKey(key)) continue;
      final raw = (f[key] ?? '').trim();
      final cfgKey = switch (key) {
        'shopName' => 'shop_name',
        'shopAddress' => 'shop_address',
        'shopLat' => 'shop_lat',
        'shopLng' => 'shop_lng',
        _ => 'shop_phone',
      };
      put(cfgKey, raw);
    }

    if (f.containsKey('payNotice')) {
      put('pay_notice', (f['payNotice'] ?? '').trim());
    }

    if (f.containsKey('turnstileSiteKey')) {
      put('turnstile_site_key', (f['turnstileSiteKey'] ?? '').trim());
    }
    final secret = (f['turnstileSecret'] ?? '').trim();
    if (secret.isNotEmpty) put('turnstile_secret', secret);

    // 人机验证总开关（默认关）：开店前由店家自己打开
    if (f.containsKey('turnstileEnabled')) {
      put('turnstile_enabled', (f['turnstileEnabled'] ?? '') == '1' ? '1' : '0');
    }
    // 通过一次管多久（小时）
    if (f.containsKey('gatePassHours')) {
      final h = int.tryParse((f['gatePassHours'] ?? '').trim());
      if (h != null && h > 0) put('gate_pass_hours', (h.clamp(1, 720)).toString());
    }

    // 允许一键关闭
    if ((f['disable'] ?? '') == '1') {
      put('turnstile_secret', '');
    }

    final s2 = configOf(db, 'turnstile_secret') ?? '';
    return ok({
      'turnstileSiteKey': configOf(db, 'turnstile_site_key') ?? '',
      'turnstileSecretSet': s2.isNotEmpty,
      'turnstileEnabled': (configOf(db, 'turnstile_enabled') ?? '0') == '1',
      'gatePassHours': int.tryParse(configOf(db, 'gate_pass_hours') ?? '') ?? 12,
      'photoPriceCents': int.tryParse(configOf(db, 'photo_price_cents') ?? '') ?? 8000,
      'photoServiceName': configOf(db, 'photo_service_name') ?? '正片拍摄',
      'shopName': configOf(db, 'shop_name') ?? '',
      'shopAddress': configOf(db, 'shop_address') ?? '',
      'shopLat': configOf(db, 'shop_lat') ?? '',
      'shopLng': configOf(db, 'shop_lng') ?? '',
      'shopPhone': configOf(db, 'shop_phone') ?? '',
    });
  });

}
