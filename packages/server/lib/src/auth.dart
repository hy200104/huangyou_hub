import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import 'package:studio_data_local/studio_data_local.dart';

/// 密码哈希：PBKDF2-HMAC-SHA256，12 万轮。
/// 存成 `pbkdf2$迭代数$盐$哈希`，便于以后平滑升级强度。
/// 账号归一化：全角转半角、去空格、转小写。
/// 中文输入法容易把数字打成全角（１２３），这里统一成 ASCII 再比对。
String normalizeLoginName(String raw) {
  final sb = StringBuffer();
  for (final r in raw.runes) {
    if (r == 0x3000) continue; // 全角空格
    if (r >= 0xFF01 && r <= 0xFF5E) {
      sb.writeCharCode(r - 0xFEE0);
    } else {
      sb.writeCharCode(r);
    }
  }
  return sb.toString().replaceAll(RegExp(r'\s+'), '').toLowerCase();
}

String hashPassword(String password, {String? salt, int iterations = 120000}) {
  final s = salt ?? _randomB64(16);
  final h = _pbkdf2(utf8.encode(password), base64Url.decode('$s=='), iterations);
  return 'pbkdf2\$$iterations\$$s\$${base64Url.encode(h).replaceAll('=', '')}';
}

bool verifyPassword(String password, String stored) {
  final parts = stored.split(r'$');
  if (parts.length != 4 || parts[0] != 'pbkdf2') return false;
  final iterations = int.tryParse(parts[1]) ?? 0;
  if (iterations <= 0) return false;
  final candidate = hashPassword(password, salt: parts[2], iterations: iterations);
  return _constantTimeEquals(candidate, stored);
}

List<int> _pbkdf2(List<int> password, List<int> salt, int iterations) {
  final hmac = Hmac(sha256, password);
  final block = <int>[...salt, 0, 0, 0, 1];
  var u = hmac.convert(block).bytes;
  final out = List<int>.from(u);
  for (var i = 1; i < iterations; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < out.length; j++) {
      out[j] ^= u[j];
    }
  }
  return out;
}

bool _constantTimeEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

String _randomB64(int bytes) {
  final r = Random.secure();
  final b = List<int>.generate(bytes, (_) => r.nextInt(256));
  return base64Url.encode(b).replaceAll('=', '');
}

/// 会话管理
class SessionStore {
  SessionStore(this.db);

  final Database db;

  static const cookieName = 'studio_sid';

  String create({
    required String staffId,
    required Duration ttl,
    String? ip,
    String? userAgent,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final token = _randomB64(32);
    db.execute(
      'INSERT INTO app_session (token, staff_id, ip, user_agent, created_at, expires_at) '
      'VALUES (?,?,?,?,?,?)',
      [token, staffId, ip, userAgent, fmtDateTime(at), fmtDateTime(at.add(ttl))],
    );
    return token;
  }

  /// 返回 staff_id，无效则 null
  String? validate(String? token, {DateTime? now}) {
    if (token == null || token.isEmpty) return null;
    final at = fmtDateTime(now ?? DateTime.now());
    final rows = db.select(
      'SELECT staff_id, expires_at FROM app_session WHERE token=?',
      [token],
    );
    if (rows.isEmpty) return null;
    if ((rows.first['expires_at'] as String).compareTo(at) <= 0) {
      destroy(token);
      return null;
    }
    return rows.first['staff_id'] as String;
  }

  void destroy(String token) {
    db.execute('DELETE FROM app_session WHERE token=?', [token]);
  }

  void purgeExpired({DateTime? now}) {
    db.execute('DELETE FROM app_session WHERE expires_at <= ?',
        [fmtDateTime(now ?? DateTime.now())]);
  }
}

/// 从 Cookie 头里取当前会话。
/// 店员用 studio_sid，会员用 member_sid，两套会话互不影响。
String? tokenFromCookies(String? header, {String name = SessionStore.cookieName}) {
  if (header == null) return null;
  for (final part in header.split(';')) {
    final kv = part.trim().split('=');
    if (kv.length == 2 && kv[0] == name) return kv[1];
  }
  return null;
}

String buildSetCookie(String token, {
  required Duration ttl,
  required bool secure,
  String name = SessionStore.cookieName,
}) {
  final parts = [
    '$name=$token',
    'Path=/',
    'HttpOnly',
    'SameSite=Lax',
    'Max-Age=${ttl.inSeconds}',
  ];
  if (secure) parts.add('Secure');
  return parts.join('; ');
}
