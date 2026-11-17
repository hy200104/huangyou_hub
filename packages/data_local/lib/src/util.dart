import 'dart:math';

/// 时间格式：与 schema.sql 的约定一致（TEXT 'YYYY-MM-DD HH:MM:SS'）
String fmtDateTime(DateTime d) {
  final p = (int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${p(d.month)}-${p(d.day)} '
      '${p(d.hour)}:${p(d.minute)}:${p(d.second)}';
}

String fmtDate(DateTime d) {
  final p = (int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${p(d.month)}-${p(d.day)}';
}

DateTime parseDateTime(String s) =>
    DateTime.parse(s.replaceFirst(' ', 'T'));

final _rnd = Random.secure();

/// UUID v4（主键统一用 UUID，多端离线生成不冲突）
String newId() {
  final bytes = List<int>.generate(16, (_) => _rnd.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// 单据号：前缀 + 日期 + 4 位流水 + 4 位随机码，如 R20250301-0001-K7Q2
///
/// 流水号连续递增，只看它就能推出当天单量、也能挨个枚举；
/// 末尾加随机码后，必须知道完整单号才能查到（订单查询还要手机号匹配）。
String orderNo(String prefix, DateTime at, int seq) {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = DateTime.now().microsecondsSinceEpoch;
  final tail = List.generate(4, (i) => alphabet[(r >> (i * 5)) % alphabet.length]).join();
  return '$prefix${fmtDate(at).replaceAll('-', '')}-'
      '${seq.toString().padLeft(4, '0')}-$tail';
}
