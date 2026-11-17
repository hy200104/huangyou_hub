import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../src/auth.dart';

/// 图片上传与访问。
///
/// 存磁盘不进数据库：图片体积大，塞进 SQLite 会让备份和查询都变慢。
/// 数据库里只存相对路径（如 studio/studio-a-1712345.jpg）。
Response _ok(Object? d) => Response.ok(
      jsonEncode({'ok': true, 'data': d}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Response _fail(String code, String msg, {int status = 400}) => Response(
      status,
      body: jsonEncode({'ok': false, 'error': {'code': code, 'message': msg}}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// 上传目录优先级：数据库配置 > 环境变量 > 默认路径
String uploadDir(Database db) =>
    (configOf(db, 'upload_dir')?.trim().isNotEmpty ?? false)
        ? configOf(db, 'upload_dir')!.trim()
        : (Platform.environment['STUDIO_UPLOAD_DIR'] ?? '/opt/studio/uploads');

void mountUploadApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final storeId = ctx.storeId;

  bool isStaff(Request r) => store.validate(tokenFromCookies(r.headers['cookie'])) != null;

  // ---------------- 上传影棚封面 ----------------
  router.post('/api/v1/admin/uploads/studio', (Request req) async {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final raw = (f['image'] ?? '').trim();
    final studioId = (f['studioId'] ?? '').trim();

    if (raw.isEmpty) return _fail('empty', '没有收到图片');
    if (!raw.startsWith('data:image/')) return _fail('bad_format', '只支持图片文件');

    // data:image/png;base64,xxxx
    final comma = raw.indexOf(',');
    if (comma < 0) return _fail('bad_format', '图片数据不完整');
    final meta = raw.substring(5, comma);
    final payload = raw.substring(comma + 1);

    // meta 形如 image/png;base64
    final mime = meta.split(';').first.trim().toLowerCase();
    String ext;
    if (mime == 'image/png') {
      ext = 'png';
    } else if (mime == 'image/jpeg' || mime == 'image/jpg') {
      ext = 'jpg';
    } else if (mime == 'image/webp') {
      ext = 'webp';
    } else {
      return _fail('bad_format', '只支持 JPG / PNG / WebP');
    }

    List<int> bytes;
    try {
      bytes = base64Decode(payload);
    } catch (_) {
      return _fail('bad_format', '图片数据解析失败');
    }
    // 3MB 上限，避免一次上传把磁盘和内存都撑爆
    if (bytes.length > 3 * 1024 * 1024) {
      return _fail('too_large', '图片不能超过 3MB');
    }
    if (bytes.isEmpty) return _fail('empty', '图片内容为空');

    final dir = Directory('${uploadDir(db)}/studio');
    await dir.create(recursive: true);
    final name = '${studioId.isEmpty ? 'new' : studioId}-${DateTime.now().millisecondsSinceEpoch}.$ext';
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(bytes);

    final relPath = 'studio/$name';
    if (studioId.isNotEmpty) {
      final exists = db.select('SELECT id FROM studio WHERE id=? AND store_id=?', [studioId, storeId]);
      if (exists.isEmpty) return _fail('not_found', '影棚不存在', status: 404);
      db.execute('UPDATE studio SET cover_image=? WHERE id=?', [relPath, studioId]);
    }
    return _ok({'path': relPath, 'url': '/uploads/$relPath', 'bytes': bytes.length});
  });

  // ---------------- 上传收款码（微信 / 支付宝） ----------------
  router.post('/api/v1/admin/uploads/qrcode', (Request req) async {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final raw = (f['image'] ?? '').trim();
    // wechat | alipay（会员充值用）；photo-wechat | photo-alipay（正片/场照专用）
    final which = (f['which'] ?? '').trim();
    const allowed = {'wechat', 'alipay', 'photo-wechat', 'photo-alipay'};
    if (!allowed.contains(which)) {
      return _fail('bad_which', 'which 只能是 wechat / alipay / photo-wechat / photo-alipay');
    }
    if (raw.isEmpty) return _fail('empty', '没有收到图片');
    if (!raw.startsWith('data:image/')) return _fail('bad_format', '只支持图片文件');
    final comma = raw.indexOf(',');
    if (comma < 0) return _fail('bad_format', '图片数据不完整');
    final meta = raw.substring(5, comma);
    final mime = meta.split(';').first.trim().toLowerCase();
    String ext;
    if (mime == 'image/png') {
      ext = 'png';
    } else if (mime == 'image/jpeg' || mime == 'image/jpg') {
      ext = 'jpg';
    } else if (mime == 'image/webp') {
      ext = 'webp';
    } else {
      return _fail('bad_format', '只支持 JPG / PNG / WebP');
    }
    List<int> bytes;
    try {
      bytes = base64Decode(raw.substring(comma + 1));
    } catch (_) {
      return _fail('bad_format', '图片数据解析失败');
    }
    if (bytes.isEmpty) return _fail('empty', '图片内容为空');
    if (bytes.length > 3 * 1024 * 1024) return _fail('too_large', '图片不能超过 3MB');

    final dir = Directory('${uploadDir(db)}/pay');
    await dir.create(recursive: true);
    final name = 'pay-$which-${DateTime.now().millisecondsSinceEpoch}.$ext';
    await File('${dir.path}/$name').writeAsBytes(bytes);

    final rel = 'pay/$name';
    db.execute(
      'INSERT INTO app_config (key, value, updated_at) VALUES (?,?,?) '
      'ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at',
      ['pay_qr_${which.replaceAll('-', '_')}', rel, ctx.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19)],
    );
    return _ok({'path': rel, 'url': '/uploads/$rel', 'which': which});
  });

  // ---------------- 读图（公开，浏览器 <img> 直接访问） ----------------
  router.get('/uploads/<path|.*>', (Request req, String path) {
    if (path.isEmpty) return Response.notFound('not found');
    final root = Directory(uploadDir(db));
    if (!root.existsSync()) return Response.notFound('not found');

    final file = File('${root.path}/$path');
    if (!file.existsSync()) return Response.notFound('not found');

    // 防目录穿越
    final rootPath = root.resolveSymbolicLinksSync();
    final resolved = file.resolveSymbolicLinksSync();
    if (!resolved.startsWith(rootPath)) return Response.forbidden('forbidden');

    final lower = path.toLowerCase();
    final ct = lower.endsWith('.png')
        ? 'image/png'
        : lower.endsWith('.webp')
            ? 'image/webp'
            : 'image/jpeg';
    return Response.ok(
      file.openRead(),
      headers: {
        'content-type': ct,
        // 文件名带时间戳，可以长缓存
        'cache-control': 'public, max-age=31536000, immutable',
      },
    );
  });
}
