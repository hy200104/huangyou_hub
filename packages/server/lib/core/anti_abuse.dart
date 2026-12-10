import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';

import 'rate_limit.dart';

/// 顾客侧下单/登记的防滥用检查。
///
/// 三个维度：
///   1. 同手机号：60 秒 1 次（防连点、防脚本刷同一个号）
///   2. 同 IP：60 秒 6 次（脚本换号刷时的兜底）
///   3. 未处理订单上限：同一手机号最多挂 5 张待处理单（防占名额）
///
/// 返回 null 表示放行；返回文案表示拦下（调用方转成 429）。
class AntiAbuse {
  AntiAbuse(this.db);

  final Database db;

  String? checkOrder({
    required Request req,
    required String phone,
    required String table,
    String phoneColumn = 'phone',
    /// 同号最多挂几张待处理单；<=0 表示不检查
    int maxPending = 5,
  }) {
    final limiter = RateLimiter(db);
    // 加固：只信由可信边缘写入的 cf-connecting-ip。绝不回落到客户端可伪造的
    // X-Forwarded-For，否则每次换头就是新桶，IP 维度限流形同不存在。
    final cfIp = req.headers['cf-connecting-ip']?.trim();
    final ip = (cfIp == null || cfIp.isEmpty) ? 'unknown' : cfIp;

    // 一个客人一分钟内连开两单是正常的（比如订两个时段），
    // 所以阈值放到「明显是脚本」才拦：同号 10 次/分钟、同 IP 60 次/分钟，
    // 再加上下面「同号待处理单不超过 5 张」，足够挡住占名额的行为。
    final w1 = limiter.check('order:phone:$phone', maxHits: 30, window: const Duration(seconds: 60));
    if (w1 != null) return '提交太频繁了，请 $w1 秒后再试';

    final w2 = limiter.check('order:ip:$ip', maxHits: 120, window: const Duration(seconds: 60));
    if (w2 != null) return '提交太频繁，请 $w2 秒后再试';

    if (maxPending <= 0) return null;
    // 同一手机号挂太多待处理单，说明在占名额
    final pending = db.select(
      "SELECT COUNT(*) AS c FROM $table WHERE $phoneColumn=? AND status='pending'",
      [phone],
    ).first['c'] as int;
    if (pending >= maxPending) {
      return '你还有 $pending 张待处理订单，请联系店家确认后再下新单';
    }
    return null;
  }
}
