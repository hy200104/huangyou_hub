import 'package:qr/qr.dart';

/// 生成二维码 SVG。
///
/// 为什么用 SVG 而不是 PNG：
///   * 矢量，打印任意尺寸都清晰（贴在店门口的立牌上要放大）
///   * 不需要图片编码库，浏览器和打印都原生支持
///   * 文件小（一个 path 就够）
///
/// [scale] 每个模块的像素边长，[quiet] 四周留白（模块数，规范要求 ≥4）。
String qrSvg(
  String data, {
  int scale = 8,
  int quiet = 4,
  QrErrorCorrectLevel level = QrErrorCorrectLevel.medium,
}) {
  final code = QrCode(
    payload: QrPayload.fromString(data),
    errorCorrectLevel: level,
  );
  final image = QrImage(code);
  final n = image.moduleCount;
  final total = (n + quiet * 2) * scale;

  final path = StringBuffer();
  for (var row = 0; row < n; row++) {
    for (var col = 0; col < n; col++) {
      if (!image.isDark(row, col)) continue;
      final x = (col + quiet) * scale;
      final y = (row + quiet) * scale;
      // 每个黑块一个正方形子路径，同一路径填充更快
      path.write('M$x ${y}h${scale}v${scale}h-${scale}z');
    }
  }

  return '''<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="$total" height="$total"
 viewBox="0 0 $total $total" shape-rendering="crispEdges">
<rect width="$total" height="$total" fill="#ffffff"/>
<path d="$path" fill="#000000"/>
</svg>
''';
}

/// 二维码里装的是不是我们能接受的地址（只允许 http/https，限长度）
bool isEncodableUrl(String value) =>
    (value.startsWith('http://') || value.startsWith('https://')) &&
    value.length <= 200;
