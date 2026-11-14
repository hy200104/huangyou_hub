/// 服务端渲染的 HTML 片段与页面骨架。
/// 没有模板引擎、没有前端构建步骤——收银台的机器往往很旧，页面越简单越好。
library;

String esc(Object? v) => (v ?? '')
    .toString()
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// 分 → "1,234.00"
String yuan(int cents) {
  final neg = cents < 0;
  final v = cents.abs();
  final s = (v ~/ 100).toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  final frac = (v % 100).toString().padLeft(2, '0');
  return '${neg ? '-' : ''}$buf.$frac';
}

/// 用户输入的元 → 分。支持 "2000"、"2000.5"、"2,000.50"
int parseYuan(String? raw) {
  if (raw == null || raw.trim().isEmpty) return 0;
  final s = raw.replaceAll(',', '').trim();
  final neg = s.startsWith('-');
  final clean = neg ? s.substring(1) : s;
  final parts = clean.split('.');
  final whole = int.tryParse(parts[0].isEmpty ? '0' : parts[0]) ?? 0;
  var frac = 0;
  if (parts.length > 1) {
    final f = (parts[1] + '00').substring(0, 2);
    frac = int.tryParse(f) ?? 0;
  }
  final cents = whole * 100 + frac;
  return neg ? -cents : cents;
}

const _css = r'''
:root{--ink:#1a1a1a;--muted:#6b7280;--line:#e5e7eb;--bg:#f7f7f8;
--brand:#1f6feb;--ok:#0f7b3f;--warn:#b45309;--danger:#b91c1c}
*{box-sizing:border-box}
body{margin:0;font:14px/1.6 "HarmonyOS Sans SC",-apple-system,"PingFang SC","Microsoft YaHei",sans-serif;
color:var(--ink);background:var(--bg)}
header{background:#fff;border-bottom:1px solid var(--line);padding:0 20px;
display:flex;align-items:center;gap:24px;height:52px;position:sticky;top:0;z-index:9}
header .brand{font-weight:600;font-size:15px}
header nav a{color:var(--muted);text-decoration:none;padding:4px 0;margin-right:4px;
border-bottom:2px solid transparent}
header nav a.on,header nav a:hover{color:var(--ink);border-color:var(--brand)}
main{padding:20px;max-width:1180px;margin:0 auto}
h1{font-size:19px;margin:0 0 4px;font-weight:600}
h2{font-size:15px;margin:26px 0 10px;font-weight:600}
.sub{color:var(--muted);font-size:13px;margin:0 0 18px}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:12px;margin:14px 0 4px}
.card{background:#fff;border:1px solid var(--line);border-radius:8px;padding:14px 16px}
.card .k{color:var(--muted);font-size:12px}
.card .v{font-size:22px;font-weight:600;margin-top:2px;font-variant-numeric:tabular-nums}
.card .n{color:var(--muted);font-size:12px;margin-top:2px}
.panel{background:#fff;border:1px solid var(--line);border-radius:8px;padding:16px;margin-bottom:16px}
table{width:100%;border-collapse:collapse;background:#fff;font-size:13px}
th,td{text-align:left;padding:8px 10px;border-bottom:1px solid var(--line)}
th{color:var(--muted);font-weight:500;font-size:12px;background:#fafafa}
td.num,th.num{text-align:right;font-variant-numeric:tabular-nums}
tr:hover td{background:#fafbff}
form.inline{display:flex;gap:8px;flex-wrap:wrap;align-items:flex-end}
label{display:flex;flex-direction:column;gap:4px;font-size:12px;color:var(--muted)}
input,select,button{font:inherit}
input,select{padding:7px 9px;border:1px solid var(--line);border-radius:6px;background:#fff;min-width:110px}
input:focus,select:focus{outline:2px solid #cfe0ff;border-color:var(--brand)}
button{padding:7px 14px;border-radius:6px;border:1px solid var(--brand);background:var(--brand);
color:#fff;cursor:pointer}
button.ghost{background:#fff;color:var(--ink);border-color:var(--line)}
button.danger{background:#fff;color:var(--danger);border-color:#f3c9c9}
button:hover{filter:brightness(.96)}
.msg{padding:10px 14px;border-radius:6px;margin-bottom:14px;font-size:13px}
.msg.err{background:#fef2f2;color:var(--danger);border:1px solid #f3c9c9}
.msg.ok{background:#f0fdf4;color:var(--ok);border:1px solid #c9f0d5}
.tag{display:inline-block;padding:1px 7px;border-radius:10px;font-size:11px;
background:#eef2ff;color:#3730a3}
.tag.warn{background:#fff7ed;color:var(--warn)}
.tag.mute{background:#f3f4f6;color:var(--muted)}
.empty{color:var(--muted);text-align:center;padding:26px;background:#fff;
border:1px dashed var(--line);border-radius:8px}
.big{font-size:26px;font-weight:600;font-variant-numeric:tabular-nums}
.row{display:flex;gap:12px;flex-wrap:wrap}
.grow{flex:1}
a{color:var(--brand)}
.modtabs{display:flex;gap:2px;background:#f3f4f6;border-radius:8px;padding:3px}
.modtabs a{padding:5px 12px;border-radius:6px;color:var(--muted);text-decoration:none;font-size:13px}
.modtabs a.on{background:#fff;color:var(--ink);font-weight:500;box-shadow:0 1px 2px rgba(0,0,0,.06)}
.modtabs a:hover{color:var(--ink)}
@media print{
  header,form,button{display:none!important}
  body{background:#fff}
  main{max-width:none;padding:0}
  .card{border:0;padding:4px 0}
  table{font-size:12px}
  h2{page-break-after:avoid}
}
''';

/// 店名。单店系统，启动时由 buildApp 从 store 表读出来设置一次。
/// 多店场景再换成按请求传参。
String appBrand = '影棚营业';

void setBrand(String name) {
  if (name.trim().isNotEmpty) appBrand = name.trim();
}

/// 一个模块在导航栏里的样子：模块切换器上的一个 tab + 它自己的子导航
class NavGroup {
  const NavGroup({
    required this.id,
    required this.title,
    required this.entry,
    required this.items,
  });

  final String id;
  final String title;

  /// 点模块 tab 时进哪里
  final String entry;

  /// (路径, 名称)
  final List<(String, String)> items;
}

List<NavGroup> appNavGroups = [];

void setNavGroups(List<NavGroup> groups) => appNavGroups = groups;

String page({
  required String title,
  required String body,
  String active = '',
  String? flash,
  String? error,
}) {
  // 当前路径属于哪个模块
  NavGroup? current;
  for (final g in appNavGroups) {
    if (g.items.any((i) => i.$1 == active)) {
      current = g;
      break;
    }
  }
  current ??= appNavGroups.isEmpty ? null : appNavGroups.first;

  // 模块切换器：只有一个模块时不显示，别占地方
  final tabs = appNavGroups.length <= 1
      ? ''
      : '<div class="modtabs">${appNavGroups.map((g) {
          final on = g.id == current?.id;
          return '<a href="${esc(g.entry)}"'
              '${on ? ' class="on"' : ''}>${esc(g.title)}</a>';
        }).join()}</div>';

  final nav = (current?.items ?? const <(String, String)>[]).map((e) {
    final cls = e.$1 == active ? ' class="on"' : '';
    return '<a href="${e.$1}"$cls>${e.$2}</a>';
  }).join();

  final banner = [
    if (error != null) '<div class="msg err">${esc(error)}</div>',
    if (flash != null) '<div class="msg ok">${esc(flash)}</div>',
  ].join();

  return '''<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<link rel="icon" href="/favicon.ico" sizes="any">
<link rel="icon" href="/favicon-32.png" type="image/png" sizes="32x32">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<meta name="theme-color" content="#EB8732">
<link rel="stylesheet" href="/fonts/harmonyos.css?v=2">
<title>${esc(title)} · 影棚营业</title>
<style>$_css</style>
</head>
<body>
<header>
  <span class="brand">${esc(appBrand)}</span>
  $tabs
  <nav>$nav</nav>
  <form method="post" action="/logout" style="margin-left:auto">
    <button class="ghost" type="submit">退出</button>
  </form>
</header>
<main>
$banner
$body
</main>
</body>
</html>''';
}

/// 从 query string 里取参数（表单和 URL 通用）
Map<String, String> formOf(Map<String, dynamic> q) =>
    {for (final e in q.entries) e.key: e.value.toString()};

String selectOf(String name, Map<String, String> options, String? selected) {
  final opts = options.entries
      .map((e) => '<option value="${esc(e.key)}"'
          '${e.key == selected ? ' selected' : ''}>${esc(e.value)}</option>')
      .join();
  return '<select name="${esc(name)}">$opts</select>';
}

/// 登录页（含首次设置密码的形态）
String loginPage({String? error, bool setup = false, bool needsAccount = false}) {
  final title = setup ? '设置管理员密码' : '登录管理后台';
  final confirm = setup
      ? '<label style="margin-bottom:14px">确认密码'
          '<input type="password" name="password2" autocomplete="new-password" required></label>'
      : '';
  // 白名单模式必须填账号；用户名输入框不带任何提示文字
  final account = needsAccount || setup
      ? '<label style="margin-bottom:10px">登录账号'
          '<input type="text" name="loginName" autocomplete="username" required></label>'
      : '';
  final hint = setup
      ? '首次使用：先设一个登录账号和密码，之后每次打开都要输入。'
      : (needsAccount ? '输入你的登录账号和密码。' : '输入店里统一的登录密码');

  return page(
    title: title,
    error: error,
    body: '''
<div class="panel" style="max-width:380px;margin:8vh auto 0">
  <img src="/brand/mark-gold.png" alt="" width="40" height="40" style="display:block;margin-bottom:10px">
  <h1>$title</h1>
  <p class="sub">$hint</p>
  <form method="post" action="/login">
    $account
    <label style="margin-bottom:10px">密码
      <input type="password" name="password" autofocus required
             autocomplete="${setup ? 'new-password' : 'current-password'}"></label>
    $confirm
    <button type="submit" style="width:100%">${setup ? '设置并进入' : '进入'}</button>
  </form>
  <p class="sub" style="margin-top:16px"><a href="/">← 返回首页</a></p>
</div>
''',
  );
}

// ============================================================
// 客户自助登记（公开页，手机优先）
// ============================================================

const _publicCss = r'''
:root{--ink:#111;--muted:#6b7280;--line:#e8e8ec;--brand:#0f62fe;--bg:#fafafa}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
body{margin:0;font:16px/1.65 "HarmonyOS Sans SC",-apple-system,"PingFang SC","Microsoft YaHei",sans-serif;
color:var(--ink);background:var(--bg)}
.wrap{max-width:520px;margin:0 auto;padding:0 18px 48px}
.top{padding:28px 0 18px}
.top h1{font-size:22px;margin:0 0 6px;font-weight:600}
.top p{margin:0;color:var(--muted);font-size:14px}
form{background:#fff;border:1px solid var(--line);border-radius:14px;padding:18px 16px}
label{display:block;margin-bottom:16px;font-size:14px;color:var(--muted)}
label b{color:var(--ink);font-weight:500}
label .req{color:#d92d20;margin-left:2px}
input,select,textarea{display:block;width:100%;margin-top:7px;padding:12px 13px;font-size:16px;
border:1px solid var(--line);border-radius:10px;background:#fff;color:var(--ink);font-family:inherit}
input:focus,select:focus,textarea:focus{outline:none;border-color:var(--brand);
box-shadow:0 0 0 3px rgba(15,98,254,.12)}
textarea{min-height:82px;resize:vertical}
button{width:100%;padding:14px;font-size:16px;font-weight:500;color:#fff;background:var(--brand);
border:0;border-radius:10px;cursor:pointer}
button:active{opacity:.9}
.err{background:#fef3f2;color:#b42318;border:1px solid #fecdca;border-radius:10px;
padding:12px 14px;margin-bottom:16px;font-size:14px}
.consent{display:flex;gap:10px;align-items:flex-start;font-size:13px;color:var(--muted);
margin:4px 0 18px;line-height:1.6}
.consent input{width:20px;height:20px;flex:none;margin:2px 0 0}
.hp{position:absolute;left:-9999px;width:1px;height:1px;overflow:hidden}
.ok{text-align:center;padding:44px 18px}
.ok .tick{width:62px;height:62px;border-radius:50%;background:#ecfdf3;color:#067647;
font-size:32px;line-height:62px;margin:0 auto 18px}
.ok h2{font-size:19px;margin:0 0 10px}
.ok p{color:var(--muted);font-size:14px;margin:0 0 22px}
.code{display:inline-block;font:600 26px/1 ui-monospace,Menlo,monospace;letter-spacing:3px;
padding:12px 20px;border:1px dashed #d0d5dd;border-radius:10px;color:var(--ink);background:#fff}
.foot{text-align:center;color:#9ca3af;font-size:12px;margin-top:22px}
''';

/// 客户登记表单
String intakeForm({
  required String storeName,
  required List<({String id, String name})> services,
  String? error,
  Map<String, String> values = const {},
}) {
  final opts = services
      .map((s) => '<option value="${esc(s.id)}"'
          '${values['service_item_id'] == s.id ? ' selected' : ''}>${esc(s.name)}</option>')
      .join();

  final banner = error == null ? '' : '<div class="err">${esc(error)}</div>';

  return '''<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<meta name="robots" content="noindex,nofollow">
<title>到店登记 · ${esc(storeName)}</title>
<link rel="icon" href="/favicon.ico" sizes="any">
<link rel="icon" href="/favicon-32.png" type="image/png" sizes="32x32">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<meta name="theme-color" content="#EB8732">
<link rel="stylesheet" href="/fonts/harmonyos.css?v=2">
<style>$_publicCss</style>
</head>
<body>
<div class="wrap">
  <div class="top">
    <h1>到店登记</h1>
    <p>花一分钟填一下，到店直接开拍，不用排队等。</p>
  </div>
  $banner
  <form method="post" action="/intake" autocomplete="on">
    <label><b>姓名</b><span class="req">*</span>
      <input name="name" required maxlength="20" value="${esc(values['name'])}"
             placeholder="怎么称呼你" autocomplete="name"></label>

    <label><b>手机号</b><span class="req">*</span>
      <input name="phone" required maxlength="11" inputmode="numeric" pattern="1[3-9][0-9]{9}"
             value="${esc(values['phone'])}" placeholder="11 位手机号" autocomplete="tel"></label>

    <label>微信（选填）
      <input name="wechat" maxlength="30" value="${esc(values['wechat'])}"
             placeholder="方便发片时联系你"></label>

    <label>想拍什么
      <select name="service_item_id"><option value="">— 还没想好 —</option>$opts</select></label>

    <label>期望日期（选填）
      <input type="date" name="prefer_date" value="${esc(values['prefer_date'])}"></label>

    <label>还有什么要告诉我们的（选填）
      <textarea name="note" maxlength="200"
        placeholder="比如：带一只狗、想要黑白胶片感、拍摄当天有 3 个人">${esc(values['note'])}</textarea></label>

    <!-- 蜜罐：真人看不见，机器人会填 -->
    <div class="hp"><label>网站<input name="website" tabindex="-1" autocomplete="off"></label></div>

    <label class="consent">
      <input type="checkbox" name="consent" value="1" required>
      <span>我同意贵店为安排拍摄收集并使用我的姓名、手机号等信息。
      不会用于其他用途，也不会提供给第三方。</span>
    </label>

    <button type="submit">提交登记</button>
  </form>
  <div class="foot">${esc(storeName)}</div>
</div>
</body>
</html>''';
}

/// 提交成功页
String intakeSuccess({required String code, required String storeName}) {
  return '''<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex,nofollow">
<title>登记成功 · ${esc(storeName)}</title>
<link rel="icon" href="/favicon.ico" sizes="any">
<link rel="icon" href="/favicon-32.png" type="image/png" sizes="32x32">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<meta name="theme-color" content="#EB8732">
<link rel="stylesheet" href="/fonts/harmonyos.css?v=2">
<style>$_publicCss</style>
</head>
<body>
<div class="wrap">
  <div class="ok">
    <div class="tick">✓</div>
    <h2>登记好了</h2>
    <p>到店报手机号或下面的编号，我们就能找到你。</p>
    <div class="code">${esc(code)}</div>
    <p style="margin-top:26px">截图保存这个页面，或者直接来店里就行。</p>
  </div>
  <div class="foot">${esc(storeName)}</div>
</div>
</body>
</html>''';
}

/// 前台「待处理登记」列表
String intakeListPage({
  required String rowsHtml,
  required int pendingCount,
  String? flash,
  String? error,
}) {
  return page(
    title: '客户登记',
    active: '/intake-list',
    flash: flash,
    error: error,
    body: '''
<h1>客户登记</h1>
<p class="sub">客户自己在手机上填的，共 $pendingCount 条待处理。
把网址或二维码给客户扫，他们会直接打开登记页。</p>
$rowsHtml
<div class="row">
  <div class="panel" style="flex:0 0 300px;text-align:center">
    <h2 style="margin-top:0">客户扫码登记</h2>
    <img src="/qr.svg?scale=10" alt="客户登记二维码"
         style="width:100%;max-width:260px;border:1px solid #e5e7eb;border-radius:8px;background:#fff">
    <p class="sub" style="margin:12px 0 0">
      <a href="/qr.svg?scale=10" download="客户登记二维码.svg">下载 SVG</a>
      · 扫码后打开 <code>/intake</code>
    </p>
  </div>
  <div class="panel grow">
    <h2 style="margin-top:0">怎么用</h2>
    <ol class="sub" style="margin:0;padding-left:20px;line-height:2">
      <li>下载上面的 SVG，打印成店门口立牌 / 收银台贴纸</li>
      <li>也可以直接打印本页（Ctrl+P），二维码会一起打出来</li>
      <li>客户扫码 → 填 6 个字段 → 拿到 4 位编号</li>
      <li>客户到店报手机号或编号，前台在这里点「转成会员」</li>
    </ol>
    <p class="sub" style="margin:14px 0 0;color:#b45309">
      ⚠️ 二维码里写的是当前访问地址。用临时隧道地址打印，
      隧道一重启二维码就失效——正式印刷前请先换成固定域名。
    </p>
  </div>
</div>
''',
  );
}
