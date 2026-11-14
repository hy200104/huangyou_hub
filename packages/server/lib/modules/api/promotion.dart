import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../src/auth.dart';

/// 首页「充值活动」：内容由后台维护，公开可读，没活动时前端显示默认提醒。
Response _ok(Object? data, {int status = 200}) => Response(
      status,
      body: jsonEncode({'ok': true, 'data': data}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Response _fail(String code, String msg, {int status = 400}) => Response(
      status,
      body: jsonEncode({'ok': false, 'error': {'code': code, 'message': msg}}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void mountPromotionApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final storeId = ctx.storeId;
  String nowStr() => DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);
  bool isStaff(Request r) => store.validate(tokenFromCookies(r.headers['cookie'])) != null;

  Map<String, Object?> row2json(dynamic r, {bool admin = false}) => {
        'id': r['id'],
        'title': r['title'],
        'subtitle': r['subtitle'] ?? '',
        'detail': r['detail'] ?? '',
        'badge': r['badge'] ?? '',
        'ctaLabel': r['cta_label'] ?? '',
        'ctaLink': r['cta_link'] ?? '/member',
        if (admin) 'active': (r['active'] as int) == 1,
        if (admin) 'sortNo': r['sort_no'],
      };

  // ---------------- 公开：首页展示用 ----------------
  router.get('/api/v1/promotions', (Request req) {
    final rows = db.select(
      'SELECT * FROM promotion WHERE store_id=? AND active=1 ORDER BY sort_no, created_at DESC',
      [storeId],
    );
    return _ok(rows.map((r) => row2json(r)).toList());
  });

  // ---------------- 后台：列表 ----------------
  router.get('/api/v1/admin/promotions', (Request req) {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final rows = db.select(
      'SELECT * FROM promotion WHERE store_id=? ORDER BY sort_no, created_at DESC',
      [storeId],
    );
    return _ok(rows.map((r) => row2json(r, admin: true)).toList());
  });

  // ---------------- 后台：新增 / 编辑 ----------------
  router.post('/api/v1/admin/promotions', (Request req) async {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final f = await readForm(req);
    final title = (f['title'] ?? '').trim();
    if (title.isEmpty) return _fail('bad_title', '请填写活动标题');

    final id = (f['id'] ?? '').trim();
    final ts = nowStr();
    final sortNo = int.tryParse(f['sortNo'] ?? '0') ?? 0;

    if (id.isEmpty) {
      final newId = 'pm${DateTime.now().microsecondsSinceEpoch}';
      db.execute(
        'INSERT INTO promotion (id, store_id, title, subtitle, detail, badge, cta_label, '
        'cta_link, active, sort_no, created_at, updated_at) VALUES (?,?,?,?,?,?,?,?,1,?,?,?)',
        [
          newId, storeId, title, f['subtitle'] ?? '', f['detail'] ?? '', f['badge'] ?? '',
          f['ctaLabel'] ?? '', f['ctaLink'] ?? '/member', sortNo, ts, ts,
        ],
      );
      return _ok({'id': newId});
    }

    final exists = db.select('SELECT id FROM promotion WHERE id=? AND store_id=?', [id, storeId]);
    if (exists.isEmpty) return _fail('not_found', '活动不存在', status: 404);
    db.execute(
      'UPDATE promotion SET title=?, subtitle=?, detail=?, badge=?, cta_label=?, cta_link=?, '
      'sort_no=?, updated_at=? WHERE id=?',
      [
        title, f['subtitle'] ?? '', f['detail'] ?? '', f['badge'] ?? '',
        f['ctaLabel'] ?? '', f['ctaLink'] ?? '/member', sortNo, ts, id,
      ],
    );
    return _ok({'id': id});
  });

  // ---------------- 后台：上下架 / 删除 ----------------
  router.post('/api/v1/admin/promotions/<id>/toggle', (Request req, String id) {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    final rows = db.select('SELECT active FROM promotion WHERE id=? AND store_id=?', [id, storeId]);
    if (rows.isEmpty) return _fail('not_found', '活动不存在', status: 404);
    final next = (rows.first['active'] as int) == 1 ? 0 : 1;
    db.execute('UPDATE promotion SET active=?, updated_at=? WHERE id=?', [next, nowStr(), id]);
    return _ok({'id': id, 'active': next == 1});
  });

  router.post('/api/v1/admin/promotions/<id>/delete', (Request req, String id) {
    if (!isStaff(req)) return _fail('unauthorized', '未登录', status: 401);
    db.execute('DELETE FROM promotion WHERE id=? AND store_id=?', [id, storeId]);
    return _ok({'id': id});
  });
}
