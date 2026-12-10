import 'dart:convert';

import 'ua.dart';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';

import 'auth.dart';

/// 写一条审计记录。失败不影响主流程（日志不能拖垮业务）。
void writeAudit(
  Database db, {
  required String? storeId,
  required String? operatorId,
  required String action,
  required String entityType,
  required String entityId,
  Object? before,
  Object? after,
  String terminal = 'web',
  DateTime? at,
  /// 登录类日志的设备信息（设备名 / 操作系统 / 机型），解析不出传「未知」
  String? device,
  String? os,
  String? model,
}) {
  try {
    final ts = (at ?? DateTime.now()).toIso8601String().replaceFirst('T', ' ').substring(0, 19);
    db.execute(
      'INSERT INTO audit_log (id, store_id, operator_id, action, entity_type, '
      'entity_id, before_json, after_json, terminal, created_at, '
      'device_name, os_name, device_model) '
      'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        'au${DateTime.now().microsecondsSinceEpoch}',
        storeId,
        operatorId,
        action,
        entityType,
        entityId,
        before == null ? null : jsonEncode(before),
        after == null ? null : jsonEncode(after),
        terminal,
        ts,
        device ?? '未知',
        os ?? '未知',
        model ?? '未知',
      ],
    );
  } catch (e) {
    stderr.writeln('[审计写入失败] $action $entityId: $e');
  }
}

/// 这些动作在各自的业务处理里已经写了带上下文的审计，中间件不要重复记。
const _explicitlyLogged = {
  'booking.settle',
  'booking.deposit_refund',
  'booking.deposit_forfeit',
  'member.adjust_times',
  'member.delete',
  'member.freeze',
  'member.unfreeze',
  'member.self_recharge',
};

bool _looksLikeId(String s) =>
    s.length >= 16 ||
    RegExp(r'^[0-9a-f-]{8,}$').hasMatch(s) ||
    RegExp(r'^\d+$').hasMatch(s) ||
    // studio-a、plan-2 这类短后缀 id；photo-orders 这种资源名不匹配（后缀超过 3 位）
    RegExp(r'^[a-z]{2,}-[a-z0-9]{1,3}$').hasMatch(s);

/// 把 /api/v1/members/<id>/recharge 之类转成 (member.recharge, member, <id>)
({String action, String entityType, String entityId})? describeMutation(
    String path, String method) {
  if (!path.startsWith('/api/v1/')) return null;
  final segs = path.substring('/api/v1/'.length).split('/').where((s) => s.isNotEmpty).toList();
  if (segs.isEmpty) return null;

  final ids = <String>[];
  final words = <String>[];
  for (final s in segs) {
    if (_looksLikeId(s)) {
      ids.add(s);
    } else {
      words.add(s);
    }
  }
  if (words.isEmpty) return null;

  // 这些前缀只是路由分组，去掉；资源名统一成规范名
  const rename = {
    'event-orders': 'event_order',
    'photo-orders': 'photo_order',
    'events': 'show_event',
    'slots': 'show_slot',
  };
  var list = words
      .where((w) => w != 'admin' && w != 'public' && w != 'track2')
      .map((w) => rename[w] ?? w)
      .toList();
  if (list.isEmpty) return null;
  final first = list.first;
  final entity = first.endsWith('ies')
      ? '${first.substring(0, first.length - 3)}y'
      : first.endsWith('s')
          ? first.substring(0, first.length - 1)
          : first;
  list = [entity, ...list.skip(1)];

  // 路径里没有动词段时补一个：设置类接口 POST 也是「改」，集合类才是「建」
  if (list.length == 1) {
    const settingsEntities = {
      'config', 'setting', 'notice', 'qrcode',
    };
    final isSettings = settingsEntities.contains(entity);
    list.add(switch (method) {
      'POST' => isSettings ? 'update' : 'create',
      'PUT' || 'PATCH' => 'update',
      'DELETE' => 'delete',
      _ => 'change',
    });
  }

  return (
    action: list.join('.'),
    entityType: entity,
    entityId: ids.isEmpty ? '-' : ids.last,
  );
}

/// 记录所有后台写操作：POST/PUT/PATCH/DELETE 且返回 2xx 才记。
Future<Response> auditMutation(
  Database db,
  Request req,
  Response res, {
  String? storeId,
  SessionStore? sessions,
}) async {
  final method = req.method.toUpperCase();
  if (method != 'POST' && method != 'PUT' && method != 'PATCH' && method != 'DELETE') return res;
  if (res.statusCode >= 400) return res;

  final path = '/${req.url.path}';
  // 登录单独记（那时还没有会话）
  if (path == '/api/v1/login') {
    final staffId = res.headers['set-cookie'] == null
        ? null
        : (sessions ?? SessionStore(db)).validate(res.headers['set-cookie']!.split(';').first.split('=').last);
    final ua = parseUserAgent(req.headers['user-agent']);
    writeAudit(db,
        storeId: storeId,
        operatorId: staffId,
        action: 'auth.login',
        entityType: 'staff',
        entityId: staffId ?? '-',
        after: {'path': path},
        device: ua.device,
        os: ua.os,
        model: ua.model);
    return res;
  }

  final info = describeMutation(path, method);
  if (info == null) return res;
  if (_explicitlyLogged.contains(info.action)) return res;
  // 收款在 collectPayment 里已经写了带金额的审计
  if (info.action.endsWith('.collect')) return res;

  final staffId = (req.context['staffId'] as String?) ??
      (sessions ?? SessionStore(db)).validate(tokenFromCookies(req.headers['cookie']));

  // 新建类操作路径里没有 id，从响应 JSON 里捞回来，日志才点得进去
  var entityId = info.entityId;
  Response? rebuilt;
  if (entityId == '-' && (res.headers['content-type'] ?? '').contains('json')) {
    try {
      final bytes = await res.read().expand((c) => c).toList();
      final text = utf8.decode(bytes);
      final json = jsonDecode(text);
      final data = (json is Map) ? json['data'] : null;
      if (data is Map) {
        for (final k in ['id', 'memberId', 'bookingId', 'orderId', 'orderNo']) {
          final v = data[k];
          if (v is String && v.isNotEmpty) {
            entityId = v;
            break;
          }
        }
      }
      // 响应体已经被消费，必须重建一份交回给调用方
      rebuilt = Response(res.statusCode, body: bytes, headers: res.headers, context: res.context);
    } catch (_) {
      // 读不出来就算了，用 '-' 兜底
    }
  }

  writeAudit(db,
      storeId: storeId,
      operatorId: staffId,
      action: info.action,
      entityType: info.entityType,
      entityId: entityId,
      after: {'path': path, 'method': method});
  return rebuilt ?? res;
}
