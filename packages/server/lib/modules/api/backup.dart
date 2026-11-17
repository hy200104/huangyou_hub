import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../src/audit.dart';
import '../../src/auth.dart';

/// 数据库备份：后台一键生成 + 完整性校验 + 最近备份列表。
///
/// 备份文件放在 STUDIO_BACKUP_DIR（默认 /var/lib/studio/backups，生产上是数据盘的 bind mount）。
void mountBackupApi(Router router, AppContext ctx, {SessionStore? sessions}) {
  final db = ctx.db;
  final store = sessions ?? SessionStore(db);
  final storeId = ctx.storeId;
  // 生产：systemd 设了 STUDIO_DB=/var/lib/studio/studio.db → 备份在同目录的 backups/
  // 测试：内存库、没有环境变量 → 落到临时目录，不碰系统路径
  final envDir = Platform.environment['STUDIO_BACKUP_DIR']?.trim();
  final envDb = Platform.environment['STUDIO_DB']?.trim();
  final dir = (envDir != null && envDir.isNotEmpty)
      ? envDir
      : (envDb != null && envDb.contains('/'))
          ? '${File(envDb).parent.path}/backups'
          : '${Directory.systemTemp.path}/studio-backups';
  final dbPath = (envDb != null && envDb.isNotEmpty) ? envDb : '${dir}/studio.db';

  String? staffOf(Request req) => store.validate(tokenFromCookies(req.headers['cookie']));
  String nowStr() => DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 19);

  Response ok(Object? data) => Response.ok(
        jsonEncode({'ok': true, 'data': data}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
  Response fail(String code, String msg, {int status = 400}) => Response(
        status,
        body: jsonEncode({'ok': false, 'error': {'code': code, 'message': msg}}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  /// 关键表当前行数，用来校验备份是不是完整
  Map<String, int> liveCounts() {
    final out = <String, int>{};
    for (final t in [
      'member', 'booking', 'settlement', 'payment_record', 'times_batch',
      'card_txn', 'staff', 'app_config', 'audit_log', 'studio', 'recharge_plan',
    ]) {
      try {
        out[t] = db.select('SELECT COUNT(*) AS c FROM $t').first['c'] as int;
      } catch (_) {
        out[t] = -1;
      }
    }
    return out;
  }

  List<Map<String, Object?>> listBackups() {
    final d = Directory(dir);
    if (!d.existsSync()) return [];
    final files = d
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.db.gz'))
        .toList()
      ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    return files
        .map((f) => {
              'file': f.uri.pathSegments.last,
              'sizeBytes': f.statSync().size,
              'at': f.statSync().modified.toIso8601String().replaceFirst('T', ' ').substring(0, 19),
            })
        .toList();
  }

  Map<String, dynamic> readCheck() {
    final raw = configOf(db, 'last_backup_check');
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  // ---------------- 查看备份状态 ----------------
  router.get('/api/v1/admin/backup', (Request req) {
    if (staffOf(req) == null) return fail('unauthorized', '未登录', status: 401);
    final list = listBackups();
    final recent = list.take(5).toList();
    int dbSize = 0;
    final f = File(dbPath);
    if (f.existsSync()) dbSize = f.lengthSync();

    return ok({
      'lastBackupAt': configOf(db, 'last_backup_at') ?? (list.isEmpty ? null : list.first['at']),
      'lastBackupFile': list.isEmpty ? null : list.first['file'],
      'lastBackupSizeBytes': list.isEmpty ? null : list.first['sizeBytes'],
      'count': list.length,
      'totalBytes': list.fold<int>(0, (a, x) => a + (x['sizeBytes'] as int)),
      'dbSizeBytes': dbSize,
      'dir': dir,
      'recent': recent,
      'lastCheck': readCheck(),
    });
  });

  // ---------------- 一键备份（含校验）----------------
  router.post('/api/v1/admin/backup', (Request req) async {
    final staff = staffOf(req);
    if (staff == null) return fail('unauthorized', '未登录', status: 401);

    final sw = Stopwatch()..start();
    final ts = DateTime.now();
    final stamp = '${ts.year}'
        '${ts.month.toString().padLeft(2, '0')}'
        '${ts.day.toString().padLeft(2, '0')}-'
        '${ts.hour.toString().padLeft(2, '0')}'
        '${ts.minute.toString().padLeft(2, '0')}'
        '${ts.second.toString().padLeft(2, '0')}';
    final name = 'studio-$stamp.db.gz';
    final tmp = '$dir/.snapshot-$stamp.db';

    try {
      Directory(dir).createSync(recursive: true);

      // 1) 一致性快照（VACUUM INTO 会等写入结束，不会拿到半截数据）
      if (File(tmp).existsSync()) File(tmp).deleteSync();
      db.execute('VACUUM INTO ?', [tmp]);

      // 2) 打开快照做完整性校验，并与线上行数比对
      final check = <String, dynamic>{};
      final snap = sqlite3.open(tmp);
      try {
        final integrity = (snap.select('PRAGMA integrity_check').first.values.first ?? '').toString();
        final tables = snap
            .select("SELECT COUNT(*) AS c FROM sqlite_master WHERE type='table'")
            .first['c'] as int;
        final rows = <String, int>{};
        for (final t in liveCounts().keys) {
          try {
            rows[t] = snap.select('SELECT COUNT(*) AS c FROM $t').first['c'] as int;
          } catch (_) {
            rows[t] = -1;
          }
        }
        final live = liveCounts();
        final mismatch = <String, Object>{};
        for (final e in rows.entries) {
          if (live[e.key] != e.value && live[e.key] != -1) {
            mismatch[e.key] = {'live': live[e.key], 'backup': e.value};
          }
        }
        check
          ..['integrity'] = integrity
          ..['integrityOk'] = integrity.toLowerCase() == 'ok'
          ..['tables'] = tables
          ..['rows'] = rows
          ..['mismatch'] = mismatch
          ..['matchLive'] = mismatch.isEmpty;
      } finally {
        snap.dispose();
      }

      // 3) 压缩落盘
      final gz = File('$dir/$name');
      gz.writeAsBytesSync(gzip.encode(File(tmp).readAsBytesSync()));
      File(tmp).deleteSync();

      // 4) 只留最近 30 份
      final all = listBackups();
      for (final old in all.skip(30)) {
        final p = '$dir/${old['file']}';
        if (File(p).existsSync()) File(p).deleteSync();
      }

      sw.stop();
      final sizeBytes = gz.lengthSync();
      final result = {
        'file': name,
        'sizeBytes': sizeBytes,
        'dbSizeBytes': File(dbPath).existsSync() ? File(dbPath).lengthSync() : 0,
        'durationMs': sw.elapsedMilliseconds,
        'at': nowStr(),
        'validation': check,
      };

      // 5) 记录到配置，首页/设置页直接读
      void put(String k, String v) => db.execute(
            'INSERT INTO app_config (key, value, updated_at) VALUES (?,?,?) '
            'ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at',
            [k, v, nowStr()],
          );
      put('last_backup_at', nowStr());
      put('last_backup_check', jsonEncode({
        'file': name,
        'at': nowStr(),
        'sizeBytes': sizeBytes,
        'integrityOk': check['integrityOk'],
        'tables': check['tables'],
        'matchLive': check['matchLive'],
        'mismatch': check['mismatch'],
      }));

      writeAudit(db,
          storeId: storeId,
          operatorId: staff,
          action: 'backup.create',
          entityType: 'backup',
          entityId: name,
          after: {'sizeBytes': sizeBytes, 'matchLive': check['matchLive']});

      return ok(result);
    } catch (e) {
      if (File(tmp).existsSync()) {
        try {
          File(tmp).deleteSync();
        } catch (_) {}
      }
      return fail('backup_failed', '备份失败：$e', status: 500);
    }
  });
}
