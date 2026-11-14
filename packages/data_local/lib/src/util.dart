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

/// 单据号：前缀 + 日期 + 4 位流水，如 R20250301-0001
String orderNo(String prefix, DateTime at, int seq) =>
    '$prefix${fmtDate(at).replaceAll('-', '')}-${seq.toString().padLeft(4, '0')}';
