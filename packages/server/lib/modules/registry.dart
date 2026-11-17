import 'package:shelf_router/shelf_router.dart';

import '../core/app_context.dart';
import 'api/api_module.dart';
import 'api/member_auth.dart';
import 'api/backup.dart';
import 'pay/pay_module.dart';
import 'api/member_admin.dart';
import 'api/member_config.dart';
import 'api/member_plans.dart';
import 'api/member_recharge.dart';
import 'api/admin_ops.dart';
import 'api/booking_api.dart';
import 'api/event_admin.dart';
import 'api/ops.dart';
import 'api/upload.dart';
import 'api/promotion.dart';
import 'api/track2.dart';
import 'intake/intake_module.dart';

/// 一个模块在导航里的样子
class ModuleNavItem {
  const ModuleNavItem(this.path, this.label);
  final String path;
  final String label;
}

/// 模块定义
class ModuleDef {
  const ModuleDef({
    required this.id,
    required this.title,
    required this.nav,
    required this.mount,
    this.publicPaths = const {},
  });

  final String id;

  /// 显示在模块切换器上的名字
  final String title;

  /// 模块内的子导航
  final List<ModuleNavItem> nav;

  /// 挂载路由：(router, ctx) => void
  final void Function(Router router, AppContext ctx) mount;

  /// 不需要登录就能访问的路径（比如客户自助登记）
  final Set<String> publicPaths;
}

/// 模块注册表。
///
/// 加一个新模块 = 在这里加一行 + 在 modules/ 下建一个目录。
/// 底座代码一行都不用改。
final List<ModuleDef> appModules = [
  ModuleDef(
    id: 'booking',
    title: '影棚预约登记',
    nav: const [
      ModuleNavItem('/', '今日'),
      ModuleNavItem('/members', '会员'),
      ModuleNavItem('/bookings', '预约'),
      ModuleNavItem('/intake-list', '客户登记'),
      ModuleNavItem('/day-close', '日结'),
    ],
    mount: mountIntakeModule,
    publicPaths: const {'/intake', '/qr.svg'},
  ),
  ModuleDef(
    id: 'api',
    title: 'API',
    nav: const [],
    // API 自己返回 JSON 401，不走外壳的登录跳转
    mount: (router, ctx) {
      mountApiModule(router, ctx);
      mountTrack2Api(router, ctx);
      mountMemberAuthApi(router, ctx);
      mountMemberPlansApi(router, ctx);
      mountMemberConfigApi(router, ctx);
      mountMemberRechargeApi(router, ctx);
      mountMemberAdminApi(router, ctx);
      mountBackupApi(router, ctx);
      mountPayModule(router, ctx);
      mountPromotionApi(router, ctx);
      mountAdminOpsApi(router, ctx);
      mountStudioAdminApi(router, ctx);
      mountStaffAdminApi(router, ctx);
      mountBookingApi(router, ctx);
      mountEventAdminApi(router, ctx);
      mountUploadApi(router, ctx);
      mountOpsApi(router, ctx);
    },
    publicPaths: const {
      // 支付：顾客下单出码、回调通知、扫码页都是无会话访问
      '/api/v1/pay',
      '/api/v1/health', '/api/v1/login', '/api/v1/logout',
      '/api/v1/me', '/api/v1/overview', '/api/v1/studios',
      '/api/v1/members', '/api/v1/bookings', '/api/v1/intakes',
      '/api/v1/dayclose',
      '/api/v1/track2/events',
      '/api/v1/track2/photo-orders',
      '/api/v1/track2/event-orders',
      // 顾客端声明「我已完成付款」（内部再校验手机号）
      '/api/v1/track2/photo-orders/',
      '/api/v1/track2/event-orders/',
      '/api/v1/member/login',
      '/api/v1/member/logout',
      '/api/v1/member/me',
      '/api/v1/member/bookings',
      '/api/v1/recharge-plans',
      '/api/v1/public/recharge',
      '/api/v1/public/config',
      '/api/v1/bookings/busy',
      '/api/v1/bookings/member-by-phone',
      '/api/v1/admin/events',
      '/api/v1/admin/studios',
      '/api/v1/admin/uploads',
      '/uploads',
      '/api/v1/admin/dayclose',
      '/api/v1/admin/audit',
      '/api/v1/orders/lookup',
      '/api/v1/public/studios',
      '/api/v1/public/recharge-order/status',
      '/api/v1/public/recharge-order',
      '/api/v1/admin/recharges',
      '/api/v1/admin/plans',
      '/api/v1/admin/member-stats',
      '/api/v1/admin/slots',
      '/api/v1/admin/config',
      '/api/v1/promotions',
      '/api/v1/admin/promotions',
    },
  ),
];

/// 所有模块的公开路径并集
Set<String> get allPublicPaths =>
    {for (final m in appModules) ...m.publicPaths};

/// 某个路径属于哪个模块（用于高亮当前模块）
ModuleDef? moduleForPath(String path) {
  for (final m in appModules) {
    for (final item in m.nav) {
      if (item.path == path) return m;
    }
  }
  return appModules.isEmpty ? null : appModules.first;
}
