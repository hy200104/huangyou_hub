/// 影棚预约营业登记 · 业务规则层
///
/// 这一层是纯 Dart，没有任何 Flutter / 数据库 / 网络依赖。
/// 桌面端、移动端、将来的后端都 import 同一份代码，
/// 所以「定金几天内可退」「核销怎么扣次」只存在一处实现。
library studio_domain;

export 'src/errors.dart';
export 'src/pay_channel.dart';
export 'src/recharge.dart';
export 'src/times_batch.dart';
export 'src/settle.dart';
export 'src/deposit.dart';
export 'src/repository.dart';
