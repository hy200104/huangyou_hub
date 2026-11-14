import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_data_local/studio_data_local.dart';

/// 模块能拿到的全部能力。
///
/// 底座（登录、门店、员工、数据库）通过它注入，
/// 模块之间**互不可见**——A 模块拿不到 B 模块的仓储或表。
class AppContext {
  AppContext({
    required this.db,
    required this.storeId,
    required this.operatorId,
    required this.now,
  });

  final Database db;

  /// 当前门店（单店系统，固定一行）
  final String storeId;

  /// 默认经办人（未登录上下文时兜底）
  final String operatorId;

  /// 时间源，测试可注入
  final DateTime Function() now;

  /// 按「当前登录人」构造数据访问层，收银流水上的经办人取自登录会话
  LocalRepository repoOf(Request req) {
    final staffId = (req.context['staffId'] as String?) ?? operatorId;
    return LocalRepository(
      db,
      storeId: storeId,
      operatorId: staffId,
      clock: now,
    );
  }
}
