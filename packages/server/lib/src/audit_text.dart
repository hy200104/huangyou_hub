import 'dart:convert';

/// 操作日志的人类可读格式化：后端统一输出中文对象名与动作描述，
/// 前端只负责展示，历史日志同样走这里转换，不直接吐 JSON。
/// 有些动作把子资源塞在同一行（如 show_event.show_slot），这里先归一到真正的对象
String _entityOf(String action, String entityType) {
  if (action.startsWith('show_event.show_slot')) return 'show_slot';
  return entityType;
}

String entityTypeLabel(String t) => switch (t) {
      'booking' => '预约订单',
      'photo_order' => '正片订单',
      'event_order' => '场照订单',
      'member' => '会员',
      'staff' => '员工账号',
      'recharge_order' => '充值订单',
      'recharge_plan' => '充值套餐',
      'studio' => '影棚',
      'show_event' => '展会',
      'show_slot' => '展位',
      'config' || 'setting' => '系统配置',
      'promotion' => '充值活动',
      'pay_intent' => '支付单',
      'track2_payment' => '收款流水',
      _ => '未知对象',
    };

String statusLabel(String v) => switch (v) {
      'pending' => '待确认',
      'pending_deposit' => '待付定金',
      'confirmed' => '已确认',
      'draft' => '草稿',
      'arrived' => '已到店',
      'scheduled' => '已排期',
      'served' => '已核销',
      'completed' => '已完成',
      'cancelled' => '已取消',
      'no_show' => '未到场',
      'expired' => '已过期',
      'paid' => '已收款',
      'refunded' => '已退款',
      'frozen' => '已冻结',
      'closed' => '已注销',
      'active' => '启用',
      'disabled' => '停用',
      'exhausted' => '已用完',
      'void' => '已作废',
      'revoked' => '已撤销',
      'normal' => '正常',
      'up' => '上架',
      'down' => '下架',
      _ => '未知',
    };

String fieldLabel(String k) => switch (k) {
      'status' => '状态',
      'amountCents' => '金额',
      'remark' => '备注',
      'name' => '名称',
      'pricePerHourCents' => '每小时单价',
      'orderNo' => '订单号',
      'paidAt' => '收款时间',
      'channel' => '支付渠道',
      'payChannel' => '支付渠道',
      'timesUsed' => '消耗次数',
      'totalAmountCents' => '营业额',
      'date' => '日期',
      'time' => '时段',
      'total' => '名额',
      'leftCount' => '剩余名额',
      'open' => '开放状态',
      'source' => '注册通道',
      'series' => '角色',
      'shots' => '张数',
      'phone' => '手机号',
      'entry' => '入口',
      'reason' => '原因',
      'decision' => '处理方式',
      'isMutual' => '互勉',
      'endDate' => '结束日期',
      'venue' => '场馆',
      'city' => '城市',
      'pricePerShotCents' => '每张单价',
      'capacity' => '容纳人数',
      'areaSqm' => '面积',
      'note' => '备注说明',
      'cost' => '费用',
      'depositCents' => '定金',
      'payCents' => '售价',
      'totalTimes' => '次数',
      'expiryMonths' => '有效期（月）',
      'startTime' => '开始时间',
      'endTime' => '结束时间',
      'serviceName' => '服务名称',
      'customerName' => '客户',
      'slotDate' => '日期',
      'timeRange' => '时段',

      'active' => '启用状态',
      'title' => '标题',
      'content' => '内容',
      'discountPercent' => '折扣',
      'loginName' => '登录账号',
      'role' => '角色',
      'password' => '密码',
      _ => '其他字段',
    };

String channelLabel(String v) => switch (v) {
      'wechat' => '微信',
      'alipay' => '支付宝',
      'cash' => '现金',
      'mock' => '模拟支付',
      'member_times' => '会员次数',
      _ => '未知渠道',
    };

Map<String, dynamic> _map(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const {};
  try {
    final v = jsonDecode(raw);
    return v is Map<String, dynamic> ? v : const {};
  } catch (_) {
    return const {};
  }
}

String _value(String k, Object? v) {
  if (v == null) return '未知';
  if (k == 'channel' || k == 'payChannel') return channelLabel('$v');
  if (k == 'isMutual') return v == 1 || v == '1' || v == true ? '是' : '否';
  if (k == 'status') return statusLabel('$v');
  if (k.endsWith('Cents') && v is num) return '¥' + (v / 100).toStringAsFixed(2);
  if (v is Map || v is List) return '未知';
  final s = '$v'.trim();
  return s.isEmpty ? '未知' : s;
}

/// 对象：如「预约订单#B20250101-0001」「会员#张三」
String objectLabel({
  required String entityType,
  required String entityId,
  String? before,
  String? after,
  String action = '',
}) {
  final label = entityTypeLabel(_entityOf(action, entityType));
  final a = _map(after);
  final b = _map(before);
  final no = (a['orderNo'] ?? b['orderNo'] ?? a['name'] ?? b['name'] ?? '').toString().trim();
  final name = (a['name'] ?? b['name'] ?? a['customerName'] ?? b['customerName'] ?? '').toString().trim();
  final id = entityId.trim();
  if (no.isNotEmpty) return '$label#$no';
  if (name.isNotEmpty && entityType == 'member') return '$label#$name';
  if (name.isNotEmpty) return '$label·$name';
  if (id.isEmpty) return label;
  return '$label#${id.length > 8 ? id.substring(0, 8) : id}';
}

/// 详情：一句中文描述，不出现字段名、枚举、JSON
String detailText({
  required String action,
  required String entityType,
  String? before,
  String? after,
}) {
  final label = entityTypeLabel(_entityOf(action, entityType));
  final a = _map(after);
  final b = _map(before);
  final parts = <String>[];

  if (action.startsWith('show_event.show_slot')) {
    return parts.isEmpty ? '调整了$label的安排' : parts.join('；');
  }

  for (final k in a.keys) {
    if (!b.containsKey(k)) continue;
    final ov = _value(k, b[k]);
    final nv = _value(k, a[k]);
    if (ov == nv) continue;
    if (k == 'status') {
      parts.add('将$label状态从「$ov」改为「$nv」');
    } else {
      parts.add('把${fieldLabel(k)}从「$ov」改为「$nv」');
    }
  }

  if (parts.isNotEmpty) return parts.join('；');

  if (action.endsWith('.create')) return '新建了$label';
  if (action.endsWith('.delete')) return '删除了$label';
  if (action.endsWith('.settle')) return '核销了$label';
  if (action.endsWith('.refund')) return '为$label办理了退款';
  if (action.endsWith('.collect') || action.endsWith('.pay_success')) {
    return '确认$label已收款';
  }
  if (action == 'auth.login') return '登录了后台';
  if (action == 'auth.login_failed') return '登录后台失败';
  if (action == 'pay.anomaly') return '记录了笔异常支付，需人工退款';

  final keys = a.keys.where((k) => k != 'id').take(2).toList();
  if (keys.isNotEmpty) {
    return '更新了$label（' + keys.map((k) => fieldLabel(k)).join('、') + '）';
  }
  return '对$label执行了操作';
}
