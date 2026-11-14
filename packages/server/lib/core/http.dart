import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';


/// 表单解析
Future<Map<String, String>> readForm(Request req) async {
  final body = await req.readAsString();
  return parseFormBody(body);
}

/// 解析 application/x-www-form-urlencoded。
///
/// 不用 Uri.splitQueryString：它对未编码的 UTF-8 字节会抛
/// "Illegal percent encoding in URI"。浏览器会编码，但 curl、脚本、
/// 老客户端不一定，收银台不能被这种事卡住。
Map<String, String> parseFormBody(String body) {
  final out = <String, String>{};
  if (body.isEmpty) return out;
  for (final pair in body.split('&')) {
    if (pair.isEmpty) continue;
    final i = pair.indexOf('=');
    final rawK = i < 0 ? pair : pair.substring(0, i);
    final rawV = i < 0 ? '' : pair.substring(i + 1);
    out[_decode(rawK)] = _decode(rawV);
  }
  return out;
}

String _decode(String s) {
  try {
    return Uri.decodeQueryComponent(s);
  } on ArgumentError {
    return s;
  }
}

Response renameRedirect(String to) => Response.seeOther(to);

Response htmlResponse(String body, {int status = 200}) => Response(
      status,
      body: body,
      headers: {'content-type': 'text/html; charset=utf-8'},
    );

/// 读 app_config
String? configOf(Database db, String key) {
  final r = db.select('SELECT value FROM app_config WHERE key=?', [key]);
  return r.isEmpty ? null : r.first['value'] as String?;
}

void logError(String message) => stderr.writeln(message);
