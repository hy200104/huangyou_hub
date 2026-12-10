/// 从 User-Agent 解析设备名、操作系统、机型。
///
/// 解析不出来一律返回「未知」，不抛异常、不留空。
({String device, String os, String model}) parseUserAgent(String? raw) {
  const unknown = '未知';
  final ua = (raw ?? '').trim();
  if (ua.isEmpty) return (device: unknown, os: unknown, model: unknown);

  var os = unknown;
  var model = unknown;
  var device = unknown;

  // ---- 操作系统 ----
  final ios = RegExp(r'(iPhone|iPad|iPod).*?OS (\d+)[_.](\d+)').firstMatch(ua);
  final android = RegExp(r'Android (\d+)(?:\.(\d+))?').firstMatch(ua);
  final harmony = RegExp(r'HarmonyOS[ /]?(\d+(?:\.\d+)?)').firstMatch(ua);
  final win = RegExp(r'Windows NT (\d+\.\d+)').firstMatch(ua);
  final mac = RegExp(r'Mac OS X (\d+)[_.](\d+)').firstMatch(ua);

  if (ios != null) {
    os = 'iOS ' + ios.group(2)! + '.' + ios.group(3)!;
  } else if (harmony != null) {
    os = 'HarmonyOS ' + harmony.group(1)!;
  } else if (android != null) {
    os = 'Android ' + android.group(1)! +
        ((android.group(2) == null) ? '' : '.' + android.group(2)!);
  } else if (win != null) {
    const names = {'10.0': '10/11', '6.3': '8.1', '6.2': '8', '6.1': '7'};
    os = 'Windows ' + (names[win.group(1)!] ?? win.group(1)!);
  } else if (mac != null) {
    os = 'macOS ' + mac.group(1)! + '.' + mac.group(2)!;
  } else if (ua.contains('Linux')) {
    os = 'Linux';
  }

  // ---- 机型 ----
  if (ios != null) {
    model = ios.group(1)!; // iPhone / iPad / iPod
  } else {
    // Android 机型一般出现在 "Android x.y; <机型> Build/" 或 "; <机型>)"
    final m = RegExp(r'Android [^;]*;\s*([^;)]+?)(?:\s+Build/|\s*\))').firstMatch(ua);
    if (m != null) {
      final raw2 = m.group(1)!.trim();
      // 有些 UA 这里放的是 "zh-cn" 之类的语言标记，判一下
      model = RegExp(r'^[a-z]{2}(-[a-z]{2})?$', caseSensitive: false).hasMatch(raw2)
          ? (ios?.group(1) ?? unknown)
          : raw2;
    } else if (win != null) {
      model = '电脑';
    } else if (mac != null) {
      model = 'Mac';
    }
  }

  // ---- 设备名（浏览器/客户端 + 形态） ----
  String browser = unknown;
  for (final e in const [
    ('MicroMessenger', '微信'),
    ('QQ/', 'QQ'),
    ('Edg/', 'Edge'),
    ('Chrome/', 'Chrome'),
    ('Firefox/', 'Firefox'),
    ('Safari/', 'Safari'),
  ]) {
    if (ua.contains(e.$1)) {
      browser = e.$2;
      break;
    }
  }
  final form = ua.contains('Mobile') || ios != null
      ? '手机'
      : (ua.contains('iPad') || ua.contains('Tablet') ? '平板' : '电脑');
  if (browser != unknown) {
    device = form + '·' + browser;
  } else if (os != unknown) {
    device = form;
  }

  return (device: device, os: os, model: model);
}
