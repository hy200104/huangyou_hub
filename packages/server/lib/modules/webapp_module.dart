import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

/// 托管 React 单页应用（挂在 /app/ 下，避免和现有服务端渲染页面冲突）。
///
/// 关键点：
///   * 所有未知路径回退到 index.html，交给前端路由处理（SPA fallback）
///   * 严格防目录穿越：解析后的绝对路径必须仍在 webapp 根目录内
/// 直接把某个路径当静态资源解析（找不到就回退 index.html）。
/// 外壳在 SPA 模式下会用它接管所有非 API 请求。
Response serveSpa(String root, String path) {
  final dir = Directory(root);
  if (!dir.existsSync()) {
    return Response.notFound(
      '<h1>前端未部署</h1><p>目录不存在：$root</p>',
      headers: {'content-type': 'text/html; charset=utf-8'},
    );
  }
  final rootPath = dir.resolveSymbolicLinksSync();
  var target = path == '/' ? 'index.html' : path.replaceFirst('/', '');
  var file = File('${dir.path}/$target');
  if (!file.existsSync()) {
    // 带扩展名的请求（/main.js、/app.abc123.js）说明在找一个具体资源，
    // 不能回退成 index.html —— 否则浏览器会把 HTML 当 JS 执行，页面直接黑屏。
    final looksLikeAsset = path.contains('.') && !path.endsWith('.html');
    if (looksLikeAsset) {
      return Response.notFound('asset not found: $path',
          headers: {'content-type': 'text/plain; charset=utf-8'});
    }
    file = File('${dir.path}/index.html');
    target = 'index.html';
  }
  if (!file.existsSync()) {
    return Response.notFound('前端未构建', headers: {'content-type': 'text/plain; charset=utf-8'});
  }
  final resolved = file.resolveSymbolicLinksSync();
  if (!resolved.startsWith(rootPath)) return Response.forbidden('forbidden');

  final isAsset = target.startsWith('main.');
  return Response.ok(
    file.openRead(),
    headers: {
      'content-type': _contentType(target),
      'cache-control': isAsset ? 'public, max-age=31536000, immutable' : 'no-cache',
    },
  );
}

String _contentType(String p) {
  if (p.endsWith('.js')) return 'text/javascript; charset=utf-8';
  if (p.endsWith('.css')) return 'text/css; charset=utf-8';
  if (p.endsWith('.svg')) return 'image/svg+xml';
  if (p.endsWith('.png')) return 'image/png';
  if (p.endsWith('.ico')) return 'image/x-icon';
  if (p.endsWith('.json')) return 'application/json; charset=utf-8';
  if (p.endsWith('.html')) return 'text/html; charset=utf-8';
  if (p.endsWith('.woff2')) return 'font/woff2';
  if (p.endsWith('.woff')) return 'font/woff';
  if (p.endsWith('.ttf')) return 'font/ttf';
  return 'application/octet-stream';
}

void mountWebapp(
  Router router, {
  required String root,
  String basePath = '/app',
  /// 返回非空字符串时，该路径直接重定向过去（用于下线旧后台页面）
  String? Function(String path)? redirectIf,
}) {
  final dir = Directory(root);

  Response notBuilt() => Response.notFound(
        '<h1>前端未部署</h1><p>目录不存在：$root</p>',
        headers: {'content-type': 'text/html; charset=utf-8'},
      );

  String? contentType(String p) {
    if (p.endsWith('.js')) return 'text/javascript; charset=utf-8';
    if (p.endsWith('.css')) return 'text/css; charset=utf-8';
    if (p.endsWith('.svg')) return 'image/svg+xml';
    if (p.endsWith('.png')) return 'image/png';
    if (p.endsWith('.ico')) return 'image/x-icon';
    if (p.endsWith('.json')) return 'application/json; charset=utf-8';
    if (p.endsWith('.html')) return 'text/html; charset=utf-8';
  if (p.endsWith('.woff2')) return 'font/woff2';
  if (p.endsWith('.woff')) return 'font/woff';
  if (p.endsWith('.ttf')) return 'font/ttf';
    return null;
  }

  // 挂到根路径时：'/' 直接出 index.html，其余走通配回退
  router.get(basePath == '/' ? '/' : basePath,
      (Request req) => Response.found(basePath == '/' ? '/' : '$basePath/'));

  router.get('${basePath == '/' ? '' : basePath}/<path|.*>', (Request req, String path) {
    final redirect = redirectIf?.call('/$path');
    if (redirect != null) return Response.found(redirect);
    if (!dir.existsSync()) return notBuilt();

    final rootPath = dir.resolveSymbolicLinksSync();
    String target = path.isEmpty ? 'index.html' : path;

    var file = File('${dir.path}/$target');
    if (!file.existsSync()) {
      // SPA 回退：非静态资源一律交给前端路由
      file = File('${dir.path}/index.html');
      target = 'index.html';
    }
    if (!file.existsSync()) return notBuilt();

    // 防穿越
    final resolved = file.resolveSymbolicLinksSync();
    if (!resolved.startsWith(rootPath)) {
      return Response.forbidden('forbidden');
    }

    final ct = contentType(target) ?? 'application/octet-stream';
    final isAsset = target.startsWith('main.') || target.contains('/main.');
    return Response.ok(
      file.openRead(),
      headers: {
        'content-type': ct,
        // 指纹文件名可长缓存；index.html 必须不缓存，否则发版后用户拿不到新版本
        'cache-control': isAsset ? 'public, max-age=31536000, immutable' : 'no-cache',
      },
    );
  });
}
