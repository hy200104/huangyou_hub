import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_domain/studio_domain.dart';

import '../core/app_context.dart';
import '../core/http.dart';
import '../modules/api/api_module.dart';
import '../modules/registry.dart';
import '../modules/webapp_module.dart';
import 'audit.dart';
import 'auth.dart';
import 'gate.dart';
import 'views.dart';

/// 应用外壳（Shell）
///
/// 只做四件事：
///   1. 组装上下文（数据库 / 门店 / 员工 / 时间）
///   2. 处理登录、登出、会话
///   3. 挂载各模块（模块自己注册路由）
///   4. 统一做 HTTPS 跳转、鉴权拦截、异常兜底
///
/// 业务代码一律不写在这里，全部放进 modules/<模块名>/。
Handler buildApp({
  required Database db,
  String storeId = 'store-1',
  String operatorId = 'staff-owner',
  DateTime Function()? clock,
  bool authEnabled = true,
}) {
  final now = clock ?? DateTime.now;
  final ctx = AppContext(
    db: db,
    storeId: storeId,
    operatorId: operatorId,
    now: now,
  );

  final storeRow = db.select('SELECT name FROM store WHERE id=?', [storeId]);
  if (storeRow.isNotEmpty) setBrand(storeRow.first['name'] as String);

  // 模块切换器 + 子导航
  setNavGroups([
    for (final m in appModules)
      NavGroup(
        id: m.id,
        title: m.title,
        entry: m.nav.isEmpty ? '/' : m.nav.first.path,
        items: [for (final i in m.nav) (i.path, i.label)],
      ),
  ]);

  final sessions = SessionStore(db);
  final sessionTtl = Duration(
      hours: int.tryParse(configOf(db, 'session_hours') ?? '12') ?? 12);
  final secureCookie = (configOf(db, 'cookie_secure') ?? '0') == '1';

  final router = Router();

  // ================= 登录（属于底座，不属于任何模块） =================
  bool needsSetup() {
    final r = db.select(
        "SELECT pin_hash FROM staff WHERE role='owner' ORDER BY created_at LIMIT 1");
    if (r.isEmpty) return true;
    final h = r.first['pin_hash'] as String?;
    return h == null || h.isEmpty;
  }

  final legacyUiEnabled = (Platform.environment['STUDIO_LEGACY_UI'] ?? '0') == '1';
  // 真的存在前端产物时才接管页面路由；否则回落到服务端渲染页面，
  // 避免「前端没部署 → 整站 404」这种雪崩。
  final spaMode = !legacyUiEnabled &&
      Directory(Platform.environment['STUDIO_WEBAPP_DIR'] ?? '/opt/studio/webapp')
          .existsSync();

  bool anyWhitelistAccount() => db.select(
        "SELECT 1 FROM staff WHERE login_name IS NOT NULL AND login_name != '' "
        "AND status='active' LIMIT 1",
      ).isNotEmpty;

  // 纯 HTML 登录页：即使前端脚本加载失败也能进后台
  router.get('/admin/login', (Request req) {
    if (!authEnabled) return Response.found('/');
    return htmlResponse(loginPage(
      setup: needsSetup(),
      needsAccount: anyWhitelistAccount(),
    ));
  });

  router.get('/login', (Request req) {
    if (!authEnabled) return Response.found('/');
    return htmlResponse(loginPage(
      setup: needsSetup(),
      needsAccount: anyWhitelistAccount(),
    ));
  });

  // 白名单登录：只有 staff 表里配了 login_name 且状态正常的账号才能进后台
  bool hasWhitelist() => db.select(
        "SELECT 1 FROM staff WHERE login_name IS NOT NULL AND login_name != '' "
        "AND status='active' LIMIT 1",
      ).isNotEmpty;

  router.post('/login', (Request req) async {
    final f = await readForm(req);
    final loginName = (f['loginName'] ?? '').trim();
    final pw = f['password'] ?? '';

    // 还没配白名单账号时，允许用「老板密码」初始化（首次安装/迁移用）
    if (!hasWhitelist()) {
      final owner = db.select(
          "SELECT id, pin_hash FROM staff WHERE role='owner' ORDER BY created_at LIMIT 1");
      if (owner.isEmpty) {
        return htmlResponse(loginPage(error: '没有可用账号，请检查 staff 表'), status: 500);
      }
      final staffId = owner.first['id'] as String;
      final stored = owner.first['pin_hash'] as String?;

      if (stored == null || stored.isEmpty) {
        if (pw.length < 6) {
          return htmlResponse(loginPage(setup: true, error: '密码至少 6 位'), status: 400);
        }
        if (pw != (f['password2'] ?? '')) {
          return htmlResponse(loginPage(setup: true, error: '两次输入不一致'), status: 400);
        }
        db.execute('UPDATE staff SET pin_hash=? WHERE id=?', [hashPassword(pw), staffId]);
      } else if (!verifyPassword(pw, stored)) {
        return htmlResponse(loginPage(error: '密码不正确'), status: 401);
      }
      sessions.purgeExpired();
      final token = sessions.create(
        staffId: staffId,
        ttl: sessionTtl,
        ip: req.headers['x-forwarded-for'] ?? 'local',
        userAgent: req.headers['user-agent'],
      );
      return Response.found('/admin', headers: {
        'set-cookie': buildSetCookie(token, ttl: sessionTtl, secure: secureCookie),
      });
    }

    // 白名单模式：账号 + 密码，缺一不可
    if (loginName.isEmpty || pw.isEmpty) {
      return htmlResponse(loginPage(error: '请输入账号和密码'), status: 401);
    }
    final rows = db.select(
      'SELECT id, pin_hash, status FROM staff WHERE login_name=? LIMIT 1', [loginName],
    );
    // 账号不存在和密码错误返回同样的提示，避免被试探出有哪些账号
    if (rows.isEmpty || rows.first['status'] != 'active') {
      return htmlResponse(loginPage(error: '账号或密码不正确'), status: 401);
    }
    final stored = rows.first['pin_hash'] as String?;
    if (stored == null || stored.isEmpty || !verifyPassword(pw, stored)) {
      return htmlResponse(loginPage(error: '账号或密码不正确'), status: 401);
    }
    final staffId = rows.first['id'] as String;

    sessions.purgeExpired();
    final token = sessions.create(
      staffId: staffId,
      ttl: sessionTtl,
      ip: req.headers['x-forwarded-for'] ?? 'local',
      userAgent: req.headers['user-agent'],
    );
    return Response.found('/admin', headers: {
      'set-cookie': buildSetCookie(token, ttl: sessionTtl, secure: secureCookie),
    });
  });

  router.post('/logout', (Request req) {
    final token = tokenFromCookies(req.headers['cookie']);
    if (token != null) sessions.destroy(token);
    return Response.found('/login', headers: {
      'set-cookie': '${SessionStore.cookieName}=; Path=/; Max-Age=0',
    });
  });

  // 没有前端产物时，首页给一句明确提示，而不是 404
  if (!spaMode) {
    router.get('/', (Request req) => htmlResponse(
          '<h1>前端未部署</h1><p>请先构建 webapp 并设置 STUDIO_WEBAPP_DIR。</p>',
          status: 200,
        ));
  }

  // ================= 挂载各模块 =================
  for (final m in appModules) {
    m.mount(router, ctx);
  }

  // ================= 旧的后台页面下线 =================
  // 保留客户登记表单与二维码（顾客扫码用，关掉就等于废掉已印的二维码）
  const keepPaths = {'/intake', '/qr.svg'};
  const legacyPaths = {
    '/members', '/bookings', '/settle', '/day-close', '/intake-list',
    '/login', '/logout',
  };
  bool isLegacyStaffPath(String path) {
    if (keepPaths.contains(path)) return false;
    if (legacyPaths.contains(path)) return true;
    if (path.startsWith('/member/')) return true;
    if (path.startsWith('/booking/')) return true;
    if (path.startsWith('/intake/') && !path.startsWith('/intake/ok/')) return true;
    return false;
  }


  // React 前端挂在根路径，同源调用 /api/v1 无跨域问题。
  // 旧后台路径通过 redirectIf 钩子统一跳回首页（放在回退处理里，避免抢走 '/'）。
  final webappRoot = Platform.environment['STUDIO_WEBAPP_DIR'] ?? '/opt/studio/webapp';
  mountWebapp(
    router,
    root: webappRoot,
    basePath: '/',
    redirectIf: spaMode ? (path) => isLegacyStaffPath(path) ? '/' : null : null,
  );

  // ================= 请求处理 =================
  final publicPaths = {...allPublicPaths, '/app'};

  Future<Response> dispatch(Request req) async {
    try {
      final res = await router.call(req);
      // 所有后台写操作都进审计日志（业务处理里已单独记录的不会重复）
      return await auditMutation(db, req, res,
          storeId: storeId, sessions: sessions);
    } on DomainException catch (e) {
      return htmlResponse(
        page(title: '出错了', body: '<div class="empty">${esc(e.message)}</div>'),
        status: 400,
      );
    }
  }

  // 同源部署不需要 CORS；只有显式配置了 cors_origin 才放行，避免默认 * 被滥用
  final corsOrigin = (configOf(db, 'cors_origin') ?? '').trim();
  final cors = corsOrigin.isEmpty ? null : corsMiddleware(corsOrigin);

  final core = (Request req) async {
    // 强制 HTTPS：Cookie 带 Secure 后，走 http 会"登录成功但立刻掉线"
    final proto = req.headers['x-forwarded-proto']?.split(',').first.trim();
    final host =
        (req.headers['host'] ?? req.requestedUri.authority).split(':').first;
    final isLocalHost = host == 'localhost' || host == '127.0.0.1';
    if (proto == 'http' && !isLocalHost) {
      final p = req.url.path.isEmpty ? '/' : '/${req.url.path}';
      final q = req.url.hasQuery ? '?${req.url.query}' : '';
      return Response(301, headers: {'location': 'https://$host$p$q'});
    }

    if (!authEnabled) return dispatch(req);

    final path = '/${req.url.path}';

    // ================= 全站人机验证闸门 =================
    // 未通过验证前：只放行验证页、验证接口、健康检查与必要静态资源；
    // API 返回统一 401 JSON，页面返回自包含验证页（不加载 SPA，避免绕过）。
    if (gateRequired(db) && !gateExemptPath(path) && !gatePassed(db, req)) {
      if (path.startsWith('/api/')) {
        return Response(401,
            body: jsonEncode({
              'ok': false,
              'error': {'code': 'gate_required', 'message': '请先完成人机验证'},
            }),
            headers: {
              'content-type': 'application/json; charset=utf-8',
              'cache-control': 'no-store',
            });
      }
      return gatePageHtml(siteKey: gateSiteKey(db), next: '${path}${req.url.hasQuery ? '?${req.url.query}' : ''}');
    }
    // 已通过验证的人再访问验证页 → 回首页
    if (gateRequired(db) && path == '/gate' && gatePassed(db, req)) {
      return Response.found('/');
    }

    // SPA 模式：除 API 与顾客公开页外，全部交给 React（含已下线的旧后台路径）。
    // 真正的鉴权由 /api/v1 返回 401 决定（前端已做统一处理）。
    if (spaMode) {
      final keep = path == '/admin/login' ||
          path == '/login' ||
          path == '/logout' ||
          path == '/intake' ||
          path.startsWith('/intake/ok/') ||
          path == '/qr.svg' ||
          path.startsWith('/uploads/');
      if (!path.startsWith('/api/') && !keep) {
        return serveSpa(webappRoot, path);
      }
    }
    final isPublic = path == '/login' ||
        path == '/admin/login' ||
        path == '/favicon.ico' ||
        publicPaths.contains(path) ||
        publicPaths.any((p) => p.endsWith('/') == false && path.startsWith('$p/'));
    if (isPublic) return dispatch(req);

    final staffId = sessions.validate(tokenFromCookies(req.headers['cookie']));
    if (staffId == null) {
      // 接口返回 401，前端据此弹登录；页面才做重定向
      if (path.startsWith('/api/')) {
        return Response(401,
            body: jsonEncode({
              'ok': false,
              'error': {'code': 'unauthorized', 'message': '未登录或会话已过期'},
            }),
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      final next = path == '/' ? '' : '?next=${Uri.encodeComponent(path)}';
      return Response.found('/login$next');
    }
    return dispatch(req.change(context: {'staffId': staffId}));
  };

  // API 路径带 CORS（浏览器跨域调用），其余走原逻辑
  return (Request req) {
    final isApi = req.url.path.startsWith('api/');
    return (isApi && cors != null) ? cors(core)(req) : core(req);
  };
}
