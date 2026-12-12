import 'package:sqlite3/sqlite3.dart';

/// 固定窗口频率限制。
///
/// 用 SQLite 存窗口状态而不是内存：进程重启后限制不会失效，
/// 多实例部署也能共享（虽然单店用不到）。
class RateLimiter {
  RateLimiter(this.db);

  final Database db;

  /// 返回 null 表示允许；否则返回需要等待的秒数
  int? check(String bucket, {required int maxHits, required Duration window}) {
    final now = DateTime.now();
    final rows = db.select('SELECT * FROM rate_limit WHERE bucket=?', [bucket]);

    // 每次检查时统一清理 1 小时前的过期窗口，避免只更新已有桶时过期数据留存
    db.execute(
      'DELETE FROM rate_limit WHERE window_start < ?',
      [now.subtract(const Duration(hours: 1)).toIso8601String()],
    );

    if (rows.isEmpty) {
      db.execute(
        'INSERT INTO rate_limit (bucket, hits, window_start) VALUES (?,1,?)',
        [bucket, now.toIso8601String()],
      );
      return null;
    }

    final start = DateTime.tryParse(rows.first['window_start'] as String? ?? '');
    final hits = (rows.first['hits'] as int?) ?? 0;

    if (start == null || now.difference(start) >= window) {
      db.execute(
        'UPDATE rate_limit SET hits=1, window_start=? WHERE bucket=?',
        [now.toIso8601String(), bucket],
      );
      return null;
    }

    if (hits >= maxHits) {
      final elapsed = now.difference(start);
      final wait = window.inSeconds - elapsed.inSeconds;
      return wait <= 0 ? 1 : wait;
    }

    db.execute('UPDATE rate_limit SET hits=hits+1 WHERE bucket=?', [bucket]);
    return null;
  }
}
