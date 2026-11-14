import 'dart:io';

import 'package:shelf/shelf_io.dart' as io;
import 'package:studio_server/src/app.dart';
import 'package:studio_server/src/db.dart';

/// 启动本地服务：
///   dart run bin/server.dart            # 默认 0.0.0.0:8080
///   PORT=9000 dart run bin/server.dart
///   STUDIO_DB=~/studio.db dart run bin/server.dart
Future<void> main(List<String> args) async {
  final port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 8080;
  final dbPath = Platform.environment['STUDIO_DB'];

  final db = openStudioDb(path: dbPath);
  final handler = buildApp(db: db);

  // BIND=127.0.0.1 时只监听本机，外网由 Caddy/Nginx 反代（推荐放到公网的用法）
  final bind = Platform.environment['BIND'];
  final address = (bind == null || bind.isEmpty)
      ? InternetAddress.anyIPv4
      : InternetAddress(bind);
  final server = await io.serve(handler, address, port);
  final ips = await _lanIps();

  final startupTime = DateTime.now();
  final tz = startupTime.timeZoneName;
  final offset = startupTime.timeZoneOffset;
  final offsetLabel =
      '${offset.isNegative ? '-' : '+'}${offset.inHours.abs().toString().padLeft(2, '0')}:'
      '${(offset.inMinutes.abs() % 60).toString().padLeft(2, '0')}';

  stdout
    ..writeln('影棚营业系统已启动')
    ..writeln('  监听：  ${server.address.address}:${server.port}')
    ..writeln('  本机：  http://localhost:${server.port}')
    ..writeln('  局域网：${ips.map((i) => 'http://$i:${server.port}').join('  ')}')
    ..writeln('  数据库：${dbPath ?? '(内存库，重启即清空)'}')
    ..writeln('  时区：  $tz (UTC$offsetLabel) —— 日结按这个时区切分');

  if (offset == Duration.zero) {
    stdout.writeln();
    stdout.writeln('  ⚠️  当前是 UTC 时区，晚场的单会被算到前一天。');
    stdout.writeln('     修正：sudo timedatectl set-timezone Asia/Shanghai');
    stdout.writeln('     或在 systemd 单元里加 Environment=TZ=Asia/Shanghai');
    stdout.writeln();
  }

  stdout.writeln('  Ctrl+C 停止');

  ProcessSignal.sigint.watch().listen((_) {
    server.close();
    exit(0);
  });
}

Future<List<String>> _lanIps() async {
  try {
    final list = <String>[];
    for (final ni in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in ni.addresses) {
        if (!a.isLoopback) list.add(a.address);
      }
    }
    return list;
  } catch (_) {
    return const [];
  }
}
