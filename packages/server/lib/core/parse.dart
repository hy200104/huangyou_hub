/// 解析工具：SQLite 取出来的值类型不固定（int / String / null），
/// 以前每个 api 文件各写一份 `_i` / `_s`，现在统一到这里。

/// 转整数。null、空串、非数字都当 0
int intOf(Object? v) =>
    v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0);

/// 转小数。用于小时数这类可能是 1.5 的字段
double doubleOf(Object? v) =>
    v is num ? v.toDouble() : (double.tryParse('${v ?? 0}') ?? 0);

/// 转字符串。null 当空串
String strOf(Object? v) => (v as String?) ?? '';
