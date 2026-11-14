import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../src/auth.dart';

/// 会员/充值相关接口共用的底座：会话校验、JSON 包装、常用统计。
class MemberApi {
  MemberApi(this.ctx, {SessionStore? sessions})
      : db = ctx.db,
        store = sessions ?? SessionStore(ctx.db);

  final AppContext ctx;
  final Database db;
  final SessionStore store;

  String get storeId => ctx.storeId;

  /// 当前登录店员 id；未登录返回 null
  String? staffOf(Request req) => store.validate(tokenFromCookies(req.headers['cookie']));

  String nowStr() =>
      DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);

  Response ok(Object? data) => Response.ok(
        jsonEncode({'ok': true, 'data': data}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Response fail(String code, String msg, {int status = 400}) => Response(
        status,
        body: jsonEncode({'ok': false, 'error': {'code': code, 'message': msg}}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  int intOf(Object? v) => (v is int) ? v : int.tryParse('${v ?? 0}') ?? 0;

  /// 会员卡缓存余额（权威仍是 times_batch，这里只作展示）
  int cardTimes(String memberId) {
    final r = db.select('SELECT times_balance FROM member_card WHERE member_id=?', [memberId]);
    return r.isEmpty ? 0 : (r.first['times_balance'] as int);
  }

  /// 配置文件里存的图片相对路径 → 可访问 URL
  String? qrUrl(String key) {
    final v = configOf(db, key);
    if (v == null || v.trim().isEmpty) return null;
    return '/uploads/${v.trim()}';
  }
}
