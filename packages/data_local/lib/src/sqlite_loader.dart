import 'dart:ffi';
import 'dart:io';

import 'package:sqlite3/open.dart';

/// Linux 上 sqlite3 的动态库文件名不一致：
///   Debian/Ubuntu 的运行时包只提供 libsqlite3.so.0
///   -dev 包才提供 libsqlite3.so
/// 而 package:sqlite3 默认只找 libsqlite3.so，结果是服务在服务器上起不来、
/// 在开发机上却一切正常——典型的「我这儿能跑」事故。
///
/// 这里两个名字都试，谁先找到用谁。
bool _ready = false;

void ensureSqliteLoaded() {
  if (_ready) return;
  if (Platform.isLinux) {
    open.overrideFor(OperatingSystem.linux, () {
      final candidates = <String>['libsqlite3.so.0', 'libsqlite3.so'];
      for (final name in candidates) {
        try {
          return DynamicLibrary.open(name);
        } on ArgumentError {
          continue;
        }
      }
      throw StateError(
        '找不到 SQLite 动态库（试过 ${candidates.join('、')}）。\n'
        '请安装：apt-get install -y libsqlite3-0',
      );
    });
  }
  _ready = true;
}
