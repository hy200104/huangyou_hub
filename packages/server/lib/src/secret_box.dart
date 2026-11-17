import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// 支付密钥等敏感配置的落库加密。
///
/// 密钥来自 STUDIO_SECRET_KEY 环境变量，没有就读/建一个 0600 的本地文件。
/// 加密后的值带 `enc:v1:` 前缀，读的时候自动解开；老的明文值原样可用（平滑升级）。
class SecretBox {
  SecretBox._(this._key);

  final Uint8List? _key;
  static SecretBox? _instance;

  static const _prefix = 'enc:v1:';

  static SecretBox get instance => _instance ??= SecretBox._(_loadKey());

  static Uint8List? _loadKey() {
    try {
      final env = Platform.environment['STUDIO_SECRET_KEY'];
      if (env != null && env.trim().length >= 32) {
        return Uint8List.fromList(utf8.encode(env.trim().substring(0, 32)));
      }
      final path = Platform.environment['STUDIO_SECRET_KEY_FILE'] ??
          '/var/lib/studio/.secret.key';
      final f = File(path);
      if (f.existsSync()) {
        final raw = base64Decode(f.readAsStringSync().trim());
        if (raw.length >= 32) return Uint8List.fromList(raw.sublist(0, 32));
      }
      // 首次运行：生成 32 字节密钥，权限 600
      final rnd = Random.secure();
      final key = Uint8List.fromList(List.generate(32, (_) => rnd.nextInt(256)));
      final parent = f.parent;
      if (!parent.existsSync()) parent.createSync(recursive: true);
      f.writeAsStringSync(base64Encode(key));
      if (!Platform.isWindows) {
        Process.runSync('chmod', ['600', path]);
      }
      stderr.writeln('[密钥] 已生成 $path（权限 600），请勿提交到仓库');
      return key;
    } catch (e) {
      stderr.writeln('[密钥] 读取失败，敏感配置将明文存储: $e');
      return null;
    }
  }

  bool get enabled => _key != null;

  String seal(String plain) {
    if (plain.isEmpty) return plain;
    if (plain.startsWith(_prefix)) return plain;
    final key = _key;
    if (key == null) return plain;
    try {
      final nonce = Uint8List.fromList(
          List.generate(12, (_) => Random.secure().nextInt(256)));
      final cipher = GCMBlockCipher(AESEngine())
        ..init(true, AEADParameters(KeyParameter(key), 128, nonce, Uint8List(0)));
      final out = cipher.process(Uint8List.fromList(utf8.encode(plain)));
      // out = 密文 + 16 字节 tag
      final body = Uint8List.fromList([...nonce, ...out]);
      return '$_prefix${base64Encode(body)}';
    } catch (e) {
      stderr.writeln('[加密失败] $e');
      return plain;
    }
  }

  String open(String stored) {
    if (!stored.startsWith(_prefix)) return stored; // 旧明文，直接可用
    final key = _key;
    if (key == null) return '';
    try {
      final raw = base64Decode(stored.substring(_prefix.length));
      final nonce = raw.sublist(0, 12);
      final body = raw.sublist(12);
      final cipher = GCMBlockCipher(AESEngine())
        ..init(false, AEADParameters(KeyParameter(key), 128, nonce, Uint8List(0)));
      return utf8.decode(cipher.process(Uint8List.fromList(body)));
    } catch (e) {
      stderr.writeln('[解密失败] $e');
      return '';
    }
  }
}
