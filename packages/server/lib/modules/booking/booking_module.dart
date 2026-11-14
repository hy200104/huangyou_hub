import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:studio_data_local/studio_data_local.dart';
import 'package:studio_domain/studio_domain.dart';

import '../../core/app_context.dart';
import '../../core/http.dart';
import '../../src/qr_svg.dart';
import '../../src/views.dart';

/// 【模块】影棚预约登记
///
/// 包含：今日概览、会员与次卡、预约、核销结算、客户自助登记、日结。
///
/// 这个模块**自成一体**：
///   * 自己的数据表（member / times_batch / booking / settlement …）
///   * 自己的报表（日结只统计本模块的收款）
///   * 自己的导航（见 MODULE_NAV）
///
/// 与其他模块之间只共享底座（登录、门店、员工、数据库）。
void mountBookingModule(Router router, AppContext ctx) {
  final db = ctx.db;
  final storeId = ctx.storeId;
  final operatorId = ctx.operatorId;
  DateTime now() => ctx.now();
  LocalRepository repoOf(Request req) => ctx.repoOf(req);

  // 只读操作不关心经办人，用默认的即可（写操作一律走 repoOf(req)）
  final repo = LocalRepository(
    ctx.db,
    storeId: storeId,
    operatorId: operatorId,
    clock: now,
  );

  /// 写审计日志。删除 / 注销 / 取消这类不可逆操作必须留痕，
  /// 否则出了纠纷查不到是谁在什么时候干的。
  void _audit(String action, String entityType, String entityId,
      {Object? before, Object? after}) {
    db.execute(
      'INSERT INTO audit_log (id, store_id, operator_id, action, entity_type, '
      'entity_id, before_json, after_json, terminal, created_at) '
      'VALUES (?,?,?,?,?,?,?,?,?,?)',
      [
        newId(),
        storeId,
        operatorId,
        action,
        entityType,
        entityId,
        before == null ? null : jsonEncode(before),
        after == null ? null : jsonEncode(after),
        'web',
        fmtDateTime(now()),
      ],
    );
  }

  // ================= 今日 =================
  router.get('/', (Request req) async {
    final today = now();
    final rep = await repo.dailyReport(today);
    final d = fmtDate(today);

    final upcoming = db.select(
      'SELECT b.*, s.name AS studio_name FROM booking b '
      'JOIN studio s ON s.id = b.studio_id '
      "WHERE b.status IN ('pending_deposit','confirmed','arrived') "
      'ORDER BY b.start_at LIMIT 8',
    );
    final memberCount =
        db.select("SELECT COUNT(*) AS c FROM member WHERE status='normal'").first['c'];
    final pendingDeposit = db
        .select("SELECT COUNT(*) AS c FROM booking WHERE status='pending_deposit'")
        .first['c'];

    final upcomingHtml =
        upcoming.isEmpty ? '<div class="empty">暂无待进行的预约</div>' : _bookingTable(upcoming);

    final body = '''
<h1>今日</h1>
<p class="sub">$d</p>
<div class="cards">
  <div class="card"><div class="k">今日收款（现金流）</div>
    <div class="v">${yuan(rep.cashInCents)}</div>
    <div class="n">充值 + 定金 + 尾款 − 退款</div></div>
  <div class="card"><div class="k">今日营业收入</div>
    <div class="v">${yuan(rep.revenueCents)}</div>
    <div class="n">核销口径，不是充值额 · ${rep.timesUsed} 次核销</div></div>
  <div class="card"><div class="k">储值负债</div>
    <div class="v">${rep.liabilityTimes} 次</div>
    <div class="n">折合 ${yuan(rep.liabilityCents)} 元，是客人的钱</div></div>
  <div class="card"><div class="k">会员 / 待付定金</div>
    <div class="v">$memberCount 人</div>
    <div class="n">$pendingDeposit 单待收定金</div></div>
</div>
<h2>接下来</h2>
$upcomingHtml
''';

    return _html(page(
      title: '今日',
      body: body,
      active: '/',
      flash: req.url.queryParameters['ok'],
      error: req.url.queryParameters['err'],
    ));
  });

  // ================= 会员 =================
  router.get('/members', (Request req) {
    final q = req.url.queryParameters['q']?.trim() ?? '';
    final rows = db.select(
      'SELECT m.*, COALESCE(c.times_balance,0) AS times, '
      '(SELECT MIN(expiry_date) FROM times_batch tb WHERE tb.member_id=m.id '
      "AND tb.status='active' AND tb.remaining_times>0) AS nearest "
      'FROM member m LEFT JOIN member_card c ON c.member_id = m.id '
      '${q.isEmpty ? '' : "WHERE m.name LIKE ?1 OR m.phone LIKE ?1 "}'
      'ORDER BY m.created_at DESC LIMIT 200',
      q.isEmpty ? <Object>[] : <Object>['%$q%'],
    );

    final rowsHtml = rows.map((r) {
      final nearest = r['nearest'] as String?;
      final tag = nearest == null ? '<span class="tag mute">无可用</span>' : esc(nearest);
      final created = (r['created_at'] as String).substring(0, 10);
      return '<tr><td><a href="/member/${esc(r['id'])}">${esc(r['name'])}</a></td>'
          '<td>${esc(r['phone'])}</td>'
          '<td class="num">${r['times']} 次</td>'
          '<td>$tag</td><td>$created</td></tr>';
    }).join();

    final listHtml = rows.isEmpty
        ? '<div class="empty">没有匹配的会员</div>'
        : '<table><tr><th>姓名</th><th>手机号</th><th class="num">剩余次数</th>'
            '<th>最近到期</th><th>建档</th></tr>$rowsHtml</table>';

    final body = '''
<h1>会员</h1>
<p class="sub">按姓名或手机号搜索</p>
<form class="inline" method="get" action="/members" style="margin-bottom:16px">
  <label>搜索<input name="q" value="${esc(q)}" placeholder="姓名 / 手机号" autofocus></label>
  <button type="submit">搜索</button>
</form>
$listHtml
<h2>新建会员</h2>
<div class="panel">
<form class="inline" method="post" action="/members">
  <label>姓名<input name="name" required></label>
  <label>手机号<input name="phone" required></label>
  <label>生日<input name="birthday" type="date"></label>
  <label>备注<input name="note"></label>
  <button type="submit">建档</button>
</form>
</div>
''';

    return _html(page(
      title: '会员',
      body: body,
      active: '/members',
      error: req.url.queryParameters['err'],
    ));
  });

  router.post('/members', (Request req) async {
    final f = await _form(req);
    final name = (f['name'] ?? '').trim();
    final phone = (f['phone'] ?? '').trim();
    if (name.isEmpty || phone.isEmpty) {
      return _redirect('/members?err=${Uri.encodeComponent('姓名和手机号必填')}');
    }
    if (db
        .select('SELECT 1 FROM member WHERE store_id=? AND phone=?', [storeId, phone])
        .isNotEmpty) {
      return _redirect('/members?err=${Uri.encodeComponent('手机号 $phone 已存在')}');
    }
    final id = newId();
    final at = fmtDateTime(now());
    db.execute(
      'INSERT INTO member (id, store_id, name, phone, birthday, note, created_at, updated_at) '
      'VALUES (?,?,?,?,?,?,?,?)',
      [id, storeId, name, phone, f['birthday'], f['note'], at, at],
    );
    db.execute(
      'INSERT INTO member_card (member_id, times_balance, updated_at) VALUES (?,0,?)',
      [id, at],
    );
    return _redirect('/member/$id');
  });

  // ================= 会员详情 =================
  router.get('/member/<id>', (Request req, String id) async {
    final m = db.select('SELECT * FROM member WHERE id=?', [id]);
    if (m.isEmpty) {
      return _html(
        page(title: '会员', body: '<div class="empty">会员不存在</div>'),
        status: 404,
      );
    }
    final member = m.first;
    final card = await repo.loadCard(id);

    final batchRows = card.batches.isEmpty
        ? '<tr><td colspan="5" style="color:#6b7280">还没有次数</td></tr>'
        : card.batches.map((b) {
            var tag = '<span class="tag">可用</span>';
            if (b.status != BatchStatus.active) {
              tag = '<span class="tag mute">${b.status.name}</span>';
            } else if (b.isExpiredOn(now())) {
              tag = '<span class="tag warn">已过期</span>';
            }
            return '<tr>'
                '<td>${b.expiryDate.toIso8601String().substring(0, 10)}</td>'
                '<td class="num">${b.remainingTimes} / ${b.totalTimes}</td>'
                '<td class="num">${yuan(b.unitValueCents)}</td>'
                '<td class="num">${yuan(b.remainingTimes * b.unitValueCents)}</td>'
                '<td>$tag</td></tr>';
          }).join();

    final plans = db.select('SELECT * FROM recharge_plan WHERE active=1 ORDER BY sort_no');
    final planOpts = plans
        .map((p) => '<option value="${esc(p['id'])}">${esc(p['name'])}'
            '（${yuan(p['pay_cents'] as int)} / ${p['total_times']} 次）</option>')
        .join();

    final orders = db.select(
      'SELECT * FROM recharge_order WHERE member_id=? ORDER BY created_at DESC LIMIT 20',
      [id],
    );
    final orderRows = orders.isEmpty
        ? '<tr><td colspan="6" style="color:#6b7280">暂无充值记录</td></tr>'
        : orders.map((o) {
            final revoked = o['status'] == 'revoked';
            final statusTag = revoked
                ? '<span class="tag mute">已撤销</span>'
                : '<span class="tag">有效</span>';
            final action = revoked
                ? ''
                : '<form method="post" action="/member/$id/revoke/${esc(o['id'])}" '
                    'onsubmit="return confirm(&quot;确认撤销这笔充值？仅当次数一次没用过才能撤&quot;)">'
                    '<button class="danger" type="submit">撤销</button></form>';
            return '<tr>'
                '<td>${esc(o['order_no'])}</td>'
                '<td>${(o['created_at'] as String).substring(0, 16)}</td>'
                '<td class="num">${yuan(o['pay_cents'] as int)}</td>'
                '<td class="num">${o['total_times']} 次</td>'
                '<td>$statusTag</td><td>$action</td></tr>';
          }).join();

    final note = (member['note'] as String?) ?? '';
    final sub =
        note.isEmpty ? esc(member['phone']) : '${esc(member['phone'])} · ${esc(note)}';
    final expiryText = card.nearestExpiry == null
        ? '无可用批次'
        : '最近到期 ${card.nearestExpiry!.toIso8601String().substring(0, 10)}';

    final body = '''
<h1>${esc(member['name'])}</h1>
<p class="sub">$sub</p>
<div class="cards">
  <div class="card"><div class="k">剩余次数</div>
    <div class="v">${card.timesBalance} 次</div><div class="n">$expiryText</div></div>
  <div class="card"><div class="k">储值负债</div>
    <div class="v">${yuan(card.liabilityCents)}</div>
    <div class="n">未消耗次数的折算金额</div></div>
</div>

<h2>次数批次</h2>
<table>
<tr><th>到期日</th><th class="num">剩余 / 总数</th><th class="num">单价</th>
<th class="num">折合</th><th>状态</th></tr>
$batchRows
</table>

<h2>充值</h2>
<div class="panel">
<form class="inline" method="post" action="/member/$id/recharge">
  <label>档次<select name="planId">$planOpts<option value="">— 自定义 —</option></select></label>
  <label>实收（元）<input name="pay" placeholder="留空用档次" size="9"></label>
  <label>次数<input name="times" placeholder="留空用档次" size="5"></label>
  <label>有效期（月）<input name="months" value="12" size="4"></label>
  <label>收款方式${selectOf('channel', const {'wechat': '微信', 'alipay': '支付宝', 'cash': '现金', 'pos': '刷卡', 'transfer': '转账'}, 'wechat')}</label>
  <button type="submit">确认充值</button>
</form>
<p class="sub" style="margin:8px 0 0">单价 = 实收 ÷ 次数，充值当时算好，之后调价不影响老客户。</p>
</div>

<h2>充值记录</h2>
<table>
<tr><th>单号</th><th>时间</th><th class="num">实收</th><th class="num">次数</th>
<th>状态</th><th></th></tr>
$orderRows
</table>

<h2>危险操作</h2>
<div class="panel">
  <p class="sub" style="margin-top:0">
    「注销」保留档案和历史流水，只是不再出现在默认列表里，随时可追溯。<br>
    「删除」会彻底抹掉这条记录，<b>仅限录错的会员</b>；只要有过充值、核销或预约，系统会拒绝删除。
  </p>
  <div class="row">
    <form method="post" action="/member/$id/close"
          onsubmit="return confirm('确认注销该会员？档案会保留。')">
      <button class="ghost" type="submit">注销会员（保留档案）</button>
    </form>
    <form method="post" action="/member/$id/delete"
          onsubmit="return confirm('确认彻底删除？此操作不可恢复，且要求该会员没有任何充值、核销、预约记录。')">
      <button class="danger" type="submit">删除会员</button>
    </form>
  </div>
</div>
''';

    return _html(page(
      title: member['name'] as String,
      body: body,
      active: '/members',
      flash: req.url.queryParameters['ok'],
      error: req.url.queryParameters['err'],
    ));
  });

  router.post('/member/<id>/recharge', (Request req, String id) async {
    final f = await _form(req);
    try {
      final planId = f['planId'] ?? '';
      final pay = parseYuan(f['pay']);
      final times = int.tryParse(f['times'] ?? '') ?? 0;
      final months = int.tryParse(f['months'] ?? '') ?? 12;

      RechargePlan plan;
      if (planId.isNotEmpty) {
        final row = db.select('SELECT * FROM recharge_plan WHERE id=?', [planId]);
        if (row.isEmpty) throw const DomainException('plan_missing', '档次不存在');
        final p = row.first;
        plan = RechargePlan(
          id: planId,
          name: p['name'] as String,
          payCents: pay > 0 ? pay : p['pay_cents'] as int,
          times: times > 0 ? times : p['total_times'] as int,
          expiryMonths: months,
        );
      } else {
        plan = RechargePlan(
          id: 'custom',
          name: '自定义',
          payCents: pay,
          times: times,
          expiryMonths: months,
        );
      }

      final draft = await repoOf(req).recharge(
        memberId: id,
        plan: plan,
        channel: PayChannel.fromDb(f['channel'] ?? 'wechat'),
        operatorId: operatorId,
      );
      final msg = '充值成功：${draft.times} 次，到期 ${fmtDate(draft.expiryDate)}';
      return _redirect('/member/$id?ok=${Uri.encodeComponent(msg)}');
    } on DomainException catch (e) {
      return _redirect('/member/$id?err=${Uri.encodeComponent(e.message)}');
    }
  });

  router.post('/member/<id>/revoke/<orderId>',
      (Request req, String id, String orderId) async {
    try {
      await repoOf(req).revokeRecharge(
          rechargeOrderId: orderId, operatorId: operatorId, reason: '前台撤销');
      return _redirect('/member/$id?ok=${Uri.encodeComponent('已撤销并退款')}');
    } on DomainException catch (e) {
      return _redirect('/member/$id?err=${Uri.encodeComponent(e.message)}');
    }
  });

  // ================= 预约 =================
  router.get('/bookings', (Request req) {
    final rows = db.select(
      'SELECT b.*, s.name AS studio_name FROM booking b '
      'JOIN studio s ON s.id=b.studio_id '
      "WHERE b.status NOT IN ('completed','cancelled','no_show','expired') "
      'ORDER BY b.start_at LIMIT 200',
    );
    final studios =
        db.select("SELECT * FROM studio WHERE status='active' ORDER BY sort_no");

    final studioOpts = studios
        .map((s) => '<option value="${esc(s['id'])}">${esc(s['name'])}</option>')
        .join();
    final serviceOpts = '';

    final listHtml =
        rows.isEmpty ? '<div class="empty">暂无预约</div>' : _bookingTable(rows);

    final body = '''
<h1>预约</h1>
<p class="sub">按开始时间排序，只显示未完成的</p>
$listHtml

<h2>新建预约</h2>
<div class="panel">
<form class="inline" method="post" action="/bookings">
  <label>日期<input type="date" name="date" value="${fmtDate(now())}" required></label>
  <label>开始<input type="time" name="start" value="10:00" required></label>
  <label>时长(小时)<input name="hours" value="2" size="4" required></label>
  <label>影棚<select name="studioId">$studioOpts</select></label>
  <label>项目<select name="serviceItemId">$serviceOpts</select></label>
  <label>原价（元）<input name="amount" placeholder="留空用项目价" size="9"></label>
  <label>结算模式<select name="mode">
    <option value="deposit_balance">定尾（先收定金）</option>
    <option value="full">全款</option></select></label>
  <label>定金（元）<input name="deposit" value="200" size="7"></label>
  <label>客户<input name="customerName" required placeholder="姓名"></label>
  <label>手机<input name="customerPhone" placeholder="选填" size="12"></label>
  <label>会员ID<input name="memberId" placeholder="选填" size="10"></label>
  <button type="submit">创建</button>
</form>
</div>
''';

    return _html(page(
      title: '预约',
      body: body,
      active: '/bookings',
      flash: req.url.queryParameters['ok'],
      error: req.url.queryParameters['err'],
    ));
  });

  router.post('/bookings', (Request req) async {
    final f = await _form(req);
    try {
      final startAt = DateTime.parse('${f['date']} ${f['start']}:00');
      final hours = double.tryParse(f['hours'] ?? '2') ?? 2;
      final endAt = startAt.add(Duration(minutes: (hours * 60).round()));

      var amount = parseYuan(f['amount']);
      if (amount == 0) {
        final st = db.select(
          'SELECT price_per_hour_cents FROM studio WHERE id=?',
          [f['studioId']],
        );
        if (st.isNotEmpty) {
          final unit = st.first['price_per_hour_cents'] as int;
          amount = unit * (hours / 2).ceil();
        }
      }

      final mode = f['mode'] == 'full' ? SettleMode.full : SettleMode.depositBalance;
      final memberId = (f['memberId'] ?? '').trim();

      repoOf(req).createBooking(
        studioId: f['studioId']!,
        customerName: (f['customerName'] ?? '').trim(),
        customerPhone: f['customerPhone'],
        memberId: memberId.isEmpty ? null : memberId,
        startAt: startAt,
        endAt: endAt,
        listAmountCents: amount,
        mode: mode,
        depositRequiredCents: mode == SettleMode.full ? 0 : parseYuan(f['deposit']),
      );
      return _redirect('/bookings?ok=${Uri.encodeComponent('已创建预约')}');
    } on DomainException catch (e) {
      return _redirect('/bookings?err=${Uri.encodeComponent(e.message)}');
    } catch (e) {
      return _redirect('/bookings?err=${Uri.encodeComponent('创建失败：$e')}');
    }
  });

  router.post('/booking/<id>/deposit', (Request req, String id) async {
    final f = await _form(req);
    try {
      await repoOf(req).collectDeposit(
        bookingId: id,
        amountCents: parseYuan(f['amount']),
        channel: PayChannel.fromDb(f['channel'] ?? 'wechat'),
        operatorId: operatorId,
      );
      return _redirect('/bookings?ok=${Uri.encodeComponent('已收定金')}');
    } on DomainException catch (e) {
      return _redirect('/bookings?err=${Uri.encodeComponent(e.message)}');
    }
  });

  // ================= 核销 =================
  router.get('/booking/<id>/settle', (Request req, String id) async {
    final rows = db.select(
      'SELECT b.*, s.name AS studio_name FROM booking b '
      'JOIN studio s ON s.id=b.studio_id WHERE b.id=?',
      [id],
    );
    if (rows.isEmpty) {
      return _html(
        page(title: '核销', body: '<div class="empty">预约不存在</div>'),
        status: 404,
      );
    }
    final b = rows.first;
    final memberId = b['member_id'] as String?;

    var availableTimes = 0;
    if (memberId != null) {
      availableTimes = (await repo.loadCard(memberId)).timesBalance;
    }
    final unit = memberId == null ? 0 : await _avgUnit(db, memberId);

    final depositPaid = b['deposit_paid_cents'] as int;
    final total = b['total_amount_cents'] as int;
    final applied = depositPaid < total ? depositPaid : total;
    final dueCents = total - applied;
    final appliedStr = yuan(applied).replaceAll(',', '');
    final unitNote = memberId == null ? '非会员，只能现金收款' : '单次折抵 ${yuan(unit)}';

    final body = '''
<h1>核销 · ${esc(b['customer_name'])}</h1>
<p class="sub">${esc(b['studio_name'])} · ${(b['start_at'] as String).substring(0, 16)}</p>

<div class="cards">
  <div class="card"><div class="k">原价</div>
    <div class="v">${yuan(b['list_amount_cents'] as int)}</div></div>
  <div class="card"><div class="k">已收定金</div>
    <div class="v">${yuan(depositPaid)}</div></div>
  <div class="card"><div class="k">会员可用次数</div>
    <div class="v">$availableTimes 次</div><div class="n">$unitNote</div></div>
</div>

<div class="panel">
<form method="post" action="/settle">
  <input type="hidden" name="bookingId" value="${esc(id)}">
  <div class="inline">
    <label>抵扣定金（元）<input name="depositApplied" value="$appliedStr" size="9"></label>
    <label>扣次数<input name="times" id="times" value="0" size="5"></label>
    <label>次数折抵<input readonly id="tv" value="0.00" size="9"></label>
    <label>现金补差（元）<input name="cash" id="cash" value="${yuan(dueCents)}" size="9"></label>
    <label>收款方式${selectOf('channel', const {'cash': '现金', 'wechat': '微信', 'alipay': '支付宝', 'pos': '刷卡', 'transfer': '转账'}, 'cash')}</label>
    <button type="submit">确认核销</button>
  </div>
  <p class="sub" style="margin:10px 0 0">
    本次应收 <b>${yuan(dueCents)}</b> 元。次数折抵 + 现金补差必须正好相等，差一分都会被拒绝。
  </p>
</form>
</div>
<script>
var UNIT = $unit;
var DUE = $dueCents;
function recalc(){
  var t = parseInt(document.getElementById('times').value || '0', 10) || 0;
  var tv = t * UNIT;
  document.getElementById('tv').value = (tv/100).toFixed(2);
  document.getElementById('cash').value = ((DUE - tv)/100).toFixed(2);
}
document.getElementById('times').addEventListener('input', recalc);
recalc();
</script>
''';

    return _html(page(
      title: '核销',
      body: body,
      active: '/bookings',
      error: req.url.queryParameters['err'],
    ));
  });

  router.post('/settle', (Request req) async {
    final f = await _form(req);
    final bookingId = f['bookingId']!;
    final rows = db.select('SELECT * FROM booking WHERE id=?', [bookingId]);
    if (rows.isEmpty) {
      return _redirect('/bookings?err=${Uri.encodeComponent('预约不存在')}');
    }
    final b = rows.first;
    final memberId = b['member_id'] as String?;
    try {
      final card = memberId == null ? null : await repo.loadCard(memberId);
      final times = int.tryParse(f['times'] ?? '') ?? 0;
      final r = await repoOf(req).settle(SettlementRequest(
        listAmountCents: b['list_amount_cents'] as int,
        discountCents: b['discount_cents'] as int,
        mode: b['settle_mode'] == 'full' ? SettleMode.full : SettleMode.depositBalance,
        depositPaidCents: b['deposit_paid_cents'] as int,
        depositAppliedCents: parseYuan(f['depositApplied']),
        timesNeeded: times,
        cashAmountCents: parseYuan(f['cash']),
        payChannel: PayChannel.fromDb(f['channel'] ?? 'cash'),
        memberId: memberId,
        bookingId: bookingId,
        customerName: b['customer_name'] as String?,
        customerPhone: b['customer_phone'] as String?,
        batches: card?.batches ?? const [],
        today: now(),
        items: [
          SettlementLine(
            nameSnapshot: '影棚租赁',
            qty: 1,
            unitPriceCents: b['list_amount_cents'] as int,
            timesCost: times,
          ),
        ],
      ));
      final msg = '核销完成：营业收入 ${yuan(r.totalAmountCents)} 元';
      return _redirect('/?ok=${Uri.encodeComponent(msg)}');
    } on DomainException catch (e) {
      return _redirect('/booking/$bookingId/settle?err=${Uri.encodeComponent(e.message)}');
    }
  });

  // ================= 日结 =================
  router.get('/day-close', (Request req) async {
    final dateStr = req.url.queryParameters['date'] ?? fmtDate(now());
    final rep = await repo.dailyReport(DateTime.parse(dateStr));

    final byChannel = db.select(
      'SELECT channel, SUM(amount_cents) AS s FROM payment_record '
      "WHERE is_external=1 AND substr(created_at,1,10)=? GROUP BY channel ORDER BY s DESC",
      [dateStr],
    );
    final byStage = db.select(
      'SELECT stage, SUM(amount_cents) AS s FROM payment_record '
      "WHERE is_external=1 AND substr(created_at,1,10)=? GROUP BY stage ORDER BY stage",
      [dateStr],
    );
    final settles = db.select(
      'SELECT * FROM settlement WHERE substr(settled_at,1,10)=? AND status=? '
      'ORDER BY settled_at',
      [dateStr, 'settled'],
    );

    final channelRows = byChannel.isEmpty
        ? '<tr><td colspan="2" style="color:#6b7280">无</td></tr>'
        : byChannel
            .map((r) => '<tr><td>${esc(r['channel'])}</td>'
                '<td class="num">${yuan(r['s'] as int)}</td></tr>')
            .join();
    final stageRows = byStage.isEmpty
        ? '<tr><td colspan="2" style="color:#6b7280">无</td></tr>'
        : byStage
            .map((r) => '<tr><td>${esc(r['stage'])}</td>'
                '<td class="num">${yuan(r['s'] as int)}</td></tr>')
            .join();

    final settleRows = settles
        .map((s) => '<tr>'
            '<td>${esc(s['order_no'])}</td>'
            '<td>${esc(s['customer_name'])}</td>'
            '<td class="num">${yuan(s['list_amount_cents'] as int)}</td>'
            '<td class="num">${yuan(s['discount_cents'] as int)}</td>'
            '<td class="num">${yuan(s['times_value_cents'] as int)}</td>'
            '<td class="num">${yuan(s['cash_amount_cents'] as int)}</td>'
            '<td class="num">${yuan(s['total_amount_cents'] as int)}</td>'
            '</tr>')
        .join();
    final settleHtml = settles.isEmpty
        ? '<div class="empty">当日无核销</div>'
        : '<table><tr><th>单号</th><th>客户</th><th class="num">原价</th>'
            '<th class="num">折扣</th><th class="num">次数折抵</th>'
            '<th class="num">现金</th><th class="num">营业收入</th></tr>$settleRows</table>';

    final body = '''
<h1>日结 · $dateStr</h1>
<p class="sub">日结后应锁定当日单据（下一版实现）</p>
<div class="cards">
  <div class="card"><div class="k">现金流合计</div>
    <div class="v">${yuan(rep.cashInCents)}</div></div>
  <div class="card"><div class="k">营业收入</div>
    <div class="v">${yuan(rep.revenueCents)}</div></div>
  <div class="card"><div class="k">核销次数</div>
    <div class="v">${rep.timesUsed} 次</div></div>
  <div class="card"><div class="k">未消耗次数</div>
    <div class="v">${rep.liabilityTimes} 次</div>
    <div class="n">折合 ${yuan(rep.liabilityCents)} 元</div></div>
</div>
<div class="row">
  <div class="panel grow"><h2 style="margin-top:0">按通道</h2>
    <table><tr><th>通道</th><th class="num">金额</th></tr>$channelRows</table>
  </div>
  <div class="panel grow"><h2 style="margin-top:0">按阶段</h2>
    <table><tr><th>阶段</th><th class="num">金额</th></tr>$stageRows</table>
  </div>
</div>
<h2>核销明细</h2>
$settleHtml
<h2>切换日期</h2>
<form class="inline" method="get" action="/day-close">
  <label>日期<input type="date" name="date" value="$dateStr"></label>
  <button type="submit">查看</button>
</form>
''';

    return _html(page(
      title: '日结',
      body: body,
      active: '/day-close',
      flash: req.url.queryParameters['ok'],
      error: req.url.queryParameters['err'],
    ));
  });

  // ================= 删除：都带保护，避免删掉有账的单据 =================
  // 原则：有资金/次数流水的记录一律不删，只允许「注销 / 取消」。
  // 删除只针对录错的、还没产生任何账务影响的记录。

  router.post('/member/<id>/delete', (Request req, String id) {
    final m = db.select('SELECT * FROM member WHERE id=?', [id]);
    if (m.isEmpty) {
      return _redirect('/members?err=${Uri.encodeComponent('会员不存在')}');
    }
    final name = m.first['name'] as String;

    // 有资金或次数流动的一律不删，只允许注销。
    final blockers = <String>[];
    bool has(String table) => db
        .select('SELECT 1 FROM $table WHERE member_id=? LIMIT 1', [id]).isNotEmpty;
    if (has('recharge_order')) blockers.add('充值记录');
    if (has('settlement')) blockers.add('核销记录');
    if (has('booking')) blockers.add('预约记录');
    if (has('card_txn')) blockers.add('次数流水');
    if (has('times_batch')) blockers.add('次数批次');

    if (blockers.isNotEmpty) {
      final why = '该会员已有${blockers.join('、')}，不能删除。如需停用请改成「注销」。';
      return _redirect('/member/$id?err=${Uri.encodeComponent(why)}');
    }

    // 剩下的只有 member_card 和 customer_intake（客户登记转过来的）。
    // 登记是"来源凭证"，不能跟着会员一起消失——把它退回待处理，
    // 这样前台还能在登记列表里看到这个人，重新决定要不要建档。
    final intakes =
        db.select('SELECT id FROM customer_intake WHERE member_id=?', [id]);

    db.execute('BEGIN IMMEDIATE');
    try {
      for (final r in intakes) {
        db.execute(
          "UPDATE customer_intake SET member_id=NULL, status='pending', "
          'handled_at=NULL, handled_by=NULL WHERE id=?',
          [r['id']],
        );
      }
      db.execute('DELETE FROM member_card WHERE member_id=?', [id]);
      db.execute('DELETE FROM member WHERE id=?', [id]);
      db.execute('COMMIT');
    } catch (e) {
      db.execute('ROLLBACK');
      // 绝不把 SQL 原文抛给店员：他看不懂，也帮不上忙。
      stderr.writeln('[删除会员失败] id=$id name=$name err=$e');
      return _redirect('/member/$id?err=${Uri.encodeComponent(
          '删除失败：该会员仍被其他单据引用。请改用「注销」，或联系技术支持查看服务器日志。')}');
    }

    _audit('member.delete', 'member', id,
        before: {'name': name, 'revertedIntakes': intakes.length});

    final extra =
        intakes.isEmpty ? '' : '，其来源登记已退回待处理';
    return _redirect('/members?ok=${Uri.encodeComponent('已删除会员「$name」$extra')}');
  });

  router.post('/member/<id>/close', (Request req, String id) {
    db.execute(
      "UPDATE member SET status='closed', updated_at=? WHERE id=?",
      [fmtDateTime(now()), id],
    );
    _audit('member.close', 'member', id);
    return _redirect('/member/$id?ok=${Uri.encodeComponent('已注销（档案保留，可追溯）')}');
  });

  router.post('/booking/<id>/delete', (Request req, String id) {
    final b = db.select('SELECT * FROM booking WHERE id=?', [id]);
    if (b.isEmpty) {
      return _redirect('/bookings?err=${Uri.encodeComponent('预约不存在')}');
    }
    final row = b.first;
    final hasMoney = (row['deposit_paid_cents'] as int) > 0 ||
        (row['deposit_refunded_cents'] as int) > 0 ||
        (row['deposit_forfeited_cents'] as int) > 0;
    final hasSettle = db.select(
      'SELECT 1 FROM settlement WHERE booking_id=? LIMIT 1', [id]).isNotEmpty;

    if (hasMoney || hasSettle) {
      final why = hasSettle
          ? '该预约已核销，不能删除。要作废请用「取消」。'
          : '该预约已收过定金，不能删除。要作废请用「取消」。';
      return _redirect('/bookings?err=${Uri.encodeComponent(why)}');
    }

    _audit('booking.delete', 'booking', id,
        before: {'orderNo': row['order_no'], 'customer': row['customer_name']});

    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('DELETE FROM booking_status_log WHERE booking_id=?', [id]);
      db.execute('DELETE FROM booking WHERE id=?', [id]);
      db.execute('COMMIT');
    } catch (e) {
      db.execute('ROLLBACK');
      return _redirect('/bookings?err=${Uri.encodeComponent('删除失败：$e')}');
    }
    return _redirect('/bookings?ok=${Uri.encodeComponent('已删除预约')}');
  });

  router.post('/booking/<id>/cancel', (Request req, String id) async {
    final f = await _form(req);
    final reason = (f['reason'] ?? '').trim();
    final b = db.select('SELECT * FROM booking WHERE id=?', [id]);
    if (b.isEmpty) {
      return _redirect('/bookings?err=${Uri.encodeComponent('预约不存在')}');
    }
    final paid = b.first['deposit_paid_cents'] as int;
    if (paid > 0) {
      return _redirect('/bookings?err=${Uri.encodeComponent(
          '这单已收定金 ${yuan(paid)} 元，请先退定金或没收，再取消')}');
    }
    db.execute(
      "UPDATE booking SET status='cancelled', cancel_reason=?, updated_at=? WHERE id=?",
      [reason, fmtDateTime(now()), id],
    );
    _audit('booking.cancel', 'booking', id, after: {'reason': reason});
    return _redirect('/bookings?ok=${Uri.encodeComponent('已取消预约')}');
  });

  router.post('/intake/<id>/delete', (Request req, String id) {
    final r = db.select('SELECT * FROM customer_intake WHERE id=?', [id]);
    if (r.isEmpty) {
      return _redirect('/intake-list?err=${Uri.encodeComponent('登记不存在')}');
    }
    if (r.first['status'] == 'converted') {
      return _redirect('/intake-list?err=${Uri.encodeComponent(
          '这条登记已转成会员，不能删除（会员档案在会员列表里管理）')}');
    }
    _audit('intake.delete', 'customer_intake', id,
        before: {'code': r.first['code'], 'name': r.first['name']});
    db.execute('DELETE FROM customer_intake WHERE id=?', [id]);
    return _redirect('/intake-list?ok=${Uri.encodeComponent('已删除该条登记')}');
  });

  // ================= 二维码（客户登记页入口） =================
  // 只编码本服务自己的 /intake 地址，不接受任意外部 URL——
  // 否则就成了免费二维码生成服务，会被人拿去做坏事。
  String publicBaseUrl(Request req) {
    final proto = req.headers['x-forwarded-proto']?.split(',').first.trim() ??
        (req.requestedUri.scheme.isEmpty ? 'http' : req.requestedUri.scheme);
    final host = req.headers['x-forwarded-host']?.split(',').first.trim() ??
        req.headers['host'] ??
        req.requestedUri.authority;
    return '$proto://$host';
  }

  router.get('/qr.svg', (Request req) {
    final scale = int.tryParse(req.url.queryParameters['scale'] ?? '') ?? 8;
    final url = '${publicBaseUrl(req)}/intake';
    if (!isEncodableUrl(url)) {
      return Response.badRequest(body: '地址不合法（需要 http/https 且 ≤200 字符）');
    }
    return Response.ok(qrSvg(url, scale: scale.clamp(4, 40)), headers: {
      'content-type': 'image/svg+xml; charset=utf-8',
      'cache-control': 'no-store',
    });
  });

  // ================= 客户自助登记（公开，免登录） =================
  final intakeHits = <String, List<DateTime>>{};

  bool intakeEnabled() => (_config(db, 'intake_enabled') ?? '1') == '1';

  String newIntakeCode() {
    const alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
    final r = Random();
    for (var attempt = 0; attempt < 20; attempt++) {
      final code = List.generate(4, (_) => alphabet[r.nextInt(alphabet.length)]).join();
      final dup = db.select(
        'SELECT 1 FROM customer_intake WHERE store_id=? AND code=?',
        [storeId, code],
      );
      if (dup.isEmpty) return code;
    }
    return DateTime.now().millisecondsSinceEpoch.toString().substring(8);
  }

  /// 服务项目已退役，登记表不再选项目
  List<({String id, String name})> intakeServices() => const [];

  String storeName() {
    final r = db.select('SELECT name FROM store WHERE id=?', [storeId]);
    return r.isEmpty ? '影棚' : r.first['name'] as String;
  }

  router.get('/intake', (Request req) {
    if (!intakeEnabled()) {
      return _html('<h1>暂未开放</h1><p>本店暂未开启自助登记。</p>', status: 404);
    }
    return _html(intakeForm(storeName: storeName(), services: intakeServices()));
  });

  router.post('/intake', (Request req) async {
    if (!intakeEnabled()) {
      return _html('<h1>暂未开放</h1>', status: 404);
    }
    final f = await _form(req);

    Map<String, String> keep() => {
          'name': f['name'] ?? '',
          'phone': f['phone'] ?? '',
          'wechat': f['wechat'] ?? '',
          'prefer_date': f['prefer_date'] ?? '',
          'note': f['note'] ?? '',
        };

    Response bad(String msg) =>
        _html(intakeForm(
          storeName: storeName(),
          services: intakeServices(),
          error: msg,
          values: keep(),
        ), status: 400);

    // 蜜罐：机器人会填隐藏字段。静默丢弃，但给它一个"成功"页面。
    if ((f['website'] ?? '').isNotEmpty) {
      return _html(intakeSuccess(code: '----', storeName: storeName()));
    }

    final ip = req.headers['x-forwarded-for']?.split(',').first.trim() ??
        req.headers['x-real-ip'] ??
        'local';

    // 同 IP 限频
    final limit = int.tryParse(_config(db, 'intake_rate_limit_per_hour') ?? '5') ?? 5;
    final t = now();
    final hits = (intakeHits[ip] ??= [])
      ..removeWhere((x) => t.difference(x).inHours >= 1);
    if (hits.length >= limit) {
      return bad('提交太频繁了，请过一会儿再试');
    }

    final name = (f['name'] ?? '').trim();
    final phone = (f['phone'] ?? '').trim();
    if (name.isEmpty || name.length > 20) return bad('请填写姓名（20 字以内）');
    if (!RegExp(r'^1[3-9]\d{9}$').hasMatch(phone)) return bad('手机号格式不对，请检查');
    if ((f['consent'] ?? '') != '1') return bad('请先同意信息收集说明');

    // 同一手机号 24 小时内最多 2 次，防止误触和刷单
    final recent = db.select(
      'SELECT COUNT(*) AS c FROM customer_intake WHERE store_id=? AND phone=? '
      "AND created_at >= datetime(?, '-1 day')",
      [storeId, phone, fmtDateTime(t)],
    ).first['c'] as int;
    if (recent >= 2) {
      return bad('这个手机号刚刚登记过了，我们很快就会联系你');
    }
    hits.add(t);

    final code = newIntakeCode();
    db.execute(
      'INSERT INTO customer_intake (id, store_id, code, name, phone, wechat, '
      'prefer_date, note, consent_at, consent_version, status, '
      'ip, user_agent, created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        newId(),
        storeId,
        code,
        name,
        phone,
        (f['wechat'] ?? '').trim().isEmpty ? null : f['wechat']!.trim(),
        (f['prefer_date'] ?? '').isEmpty ? null : f['prefer_date'],
        (f['note'] ?? '').trim().isEmpty ? null : f['note']!.trim(),
        fmtDateTime(t),
        _config(db, 'intake_notice_version') ?? 'v1',
        'pending',
        ip,
        req.headers['user-agent'],
        fmtDateTime(t),
      ],
    );
    return Response.found('/intake/ok/$code');
  });

  router.get('/intake/ok/<code>', (Request req, String code) {
    return _html(intakeSuccess(code: code, storeName: storeName()));
  });

  // ================= 前台：处理客户登记 =================
  router.get('/intake-list', (Request req) {
    final rows = db.select(
      'SELECT i.* FROM customer_intake i '
      "WHERE i.store_id=? AND i.status='pending' "
      'ORDER BY i.created_at DESC LIMIT 100',
      [storeId],
    );
    final pending = rows.length;

    final rowsHtml = rows.isEmpty
        ? '<div class="empty">还没有客户登记</div>'
        : '<table><tr><th>编号</th><th>时间</th><th>姓名</th><th>手机</th>'
            '<th>想拍</th><th>期望日期</th><th>备注</th><th></th></tr>'
            '${rows.map((r) {
              final note = (r['note'] as String?) ?? '';
              return '<tr>'
                  '<td><b>${esc(r['code'])}</b></td>'
                  '<td>${(r['created_at'] as String).substring(5, 16)}</td>'
                  '<td>${esc(r['name'])}</td>'
                  '<td>${esc(r['phone'])}</td>'
                  '<td>${esc((r['service_name'] as String?) ?? '—')}</td>'
                  '<td>${esc((r['prefer_date'] as String?) ?? '—')}</td>'
                  '<td style="max-width:200px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap"'
                  ' title="${esc(note)}">${esc(note.isEmpty ? '—' : note)}</td>'
                  '<td style="white-space:nowrap">'
                  '<form method="post" action="/intake/${esc(r['id'])}/convert" '
                  'style="display:inline">'
                  '<button type="submit">转成会员</button></form> '
                  '<form method="post" action="/intake/${esc(r['id'])}/delete" '
                  'style="display:inline" '
                  'onsubmit="return confirm(\'确认删除这条登记？\')">'
                  '<button class="danger" type="submit">删除</button></form>'
                  '</td>'
                  '</tr>';
            }).join()}'
            '</table>';

    return _html(intakeListPage(
      rowsHtml: rowsHtml,
      pendingCount: pending,
      flash: req.url.queryParameters['ok'],
      error: req.url.queryParameters['err'],
    ));
  });

  router.post('/intake/<id>/convert', (Request req, String id) {
    final rows = db.select('SELECT * FROM customer_intake WHERE id=?', [id]);
    if (rows.isEmpty) {
      return _redirect('/intake-list?err=${Uri.encodeComponent('登记不存在')}');
    }
    final r = rows.first;
    if (r['status'] != 'pending') {
      return _redirect('/intake-list?err=${Uri.encodeComponent('这条已经处理过了')}');
    }
    final phone = r['phone'] as String;
    final existing = db.select(
      'SELECT id FROM member WHERE store_id=? AND phone=?',
      [storeId, phone],
    );
    final memberId = existing.isNotEmpty
        ? existing.first['id'] as String
        : newId();

    db.execute('BEGIN IMMEDIATE');
    try {
      if (existing.isEmpty) {
        final at = fmtDateTime(now());
        db.execute(
          'INSERT INTO member (id, store_id, name, phone, wechat, note, created_at, updated_at) '
          'VALUES (?,?,?,?,?,?,?,?)',
          [
            memberId,
            storeId,
            r['name'],
            phone,
            r['wechat'],
            r['note'],
            at,
            at,
          ],
        );
        db.execute(
          'INSERT INTO member_card (member_id, times_balance, updated_at) VALUES (?,0,?)',
          [memberId, at],
        );
      }
      db.execute(
        "UPDATE customer_intake SET status='converted', member_id=?, handled_at=?, "
        'handled_by=? WHERE id=?',
        [memberId, fmtDateTime(now()), (req.context['staffId'] as String?) ?? operatorId, id],
      );
      db.execute('COMMIT');
    } catch (e) {
      db.execute('ROLLBACK');
      return _redirect('/intake-list?err=${Uri.encodeComponent('转换失败：$e')}');
    }

    final msg = existing.isEmpty ? '已生成会员档案' : '该手机号已是会员，已关联登记';
    return _redirect('/member/$memberId?ok=${Uri.encodeComponent(msg)}');
  });


}

// ---------- 本模块内部工具 ----------
Future<Map<String, String>> _form(Request req) => readForm(req);

Response _redirect(String to) => renameRedirect(to);

Response _html(String body, {int status = 200}) => htmlResponse(body, status: status);

String? _config(Database db, String key) => configOf(db, key);



Future<int> _avgUnit(Database db, String memberId) async {
  final r = db.select(
    'SELECT unit_value_cents AS u FROM times_batch WHERE member_id=? '
    "AND status='active' AND remaining_times>0 ORDER BY expiry_date LIMIT 1",
    [memberId],
  );
  return r.isEmpty ? 0 : r.first['u'] as int;
}

String _bookingTable(ResultSet rows) {
  final tr = rows.map((r) {
    final status = switch (r['status']) {
      'pending_deposit' => '<span class="tag warn">待付定金</span>',
      'confirmed' => '<span class="tag">已确认</span>',
      'arrived' => '<span class="tag">已到店</span>',
      'served' => '<span class="tag mute">已核销</span>',
      _ => '<span class="tag mute">${esc(r['status'])}</span>',
    };
    final start = r['start_at'] as String;
    final id = esc(r['id']);
    final required = yuan(r['deposit_required_cents'] as int).replaceAll(',', '');

    final depositForm = r['status'] == 'pending_deposit'
        ? '<form class="inline" method="post" action="/booking/$id/deposit">'
            '<input type="hidden" name="amount" value="$required">'
            '<input type="hidden" name="channel" value="wechat">'
            '<button type="submit">收定金 ${yuan(r['deposit_required_cents'] as int)}</button>'
            '</form>'
        : '';
    final settleLink = (r['status'] == 'confirmed' || r['status'] == 'arrived')
        ? '<a href="/booking/$id/settle">核销 →</a>'
        : '';
    final cancelForm = '<form method="post" action="/booking/$id/cancel" style="display:inline" '
        'onsubmit="return confirm(\'确认取消这单预约？\')">'
        '<button class="ghost" type="submit">取消</button></form>';
    final deleteForm = '<form method="post" action="/booking/$id/delete" style="display:inline" '
        'onsubmit="return confirm(\'确认删除？仅限没有任何收款的错单。\')">'
        '<button class="danger" type="submit">删除</button></form>';

    return '<tr>'
        '<td>${esc(start.substring(5, 16))}</td>'
        '<td>${esc(r['studio_name'])}</td>'
        '<td>${esc(r['customer_name'])}</td>'
        '<td class="num">${yuan(r['total_amount_cents'] as int)}</td>'
        '<td class="num">${yuan(r['deposit_paid_cents'] as int)}</td>'
        '<td>$status</td>'
        '<td style="white-space:nowrap">$depositForm $settleLink $cancelForm $deleteForm</td>'
        '</tr>';
  }).join();

  return '<table><tr><th>时间</th><th>影棚</th><th>客户</th>'
      '<th class="num">应收</th><th class="num">已收定金</th>'
      '<th>状态</th><th>操作</th></tr>$tr</table>';
}
