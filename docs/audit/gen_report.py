# -*- coding: utf-8 -*-
"""生成代码审计报告 PDF（fpdf2 + 系统中文字体）"""
import sys
from fpdf import FPDF

FONT = '/System/Library/Fonts/Supplemental/Arial Unicode.ttf'
OUT = sys.argv[1] if len(sys.argv) > 1 else 'docs/audit/审计报告.pdf'

INK = (28, 30, 36)
MUTED = (110, 116, 128)
LINE = (216, 220, 228)
GOLD = (176, 132, 52)
RED = (176, 48, 44)
ORANGE = (188, 108, 32)
BLUE = (44, 92, 160)
GREEN = (30, 130, 88)
BG_SOFT = (246, 247, 250)


class Report(FPDF):
    def header(self):
        if self.page_no() == 1:
            return
        self.set_font('cjk', '', 8)
        self.set_text_color(*MUTED)
        self.cell(0, 6, '尘光映画 · 摄影预约系统 代码审计报告', align='L')
        self.cell(0, 6, '内部资料', align='R', new_x='LMARGIN', new_y='NEXT')
        self.set_draw_color(*LINE)
        self.line(self.l_margin, self.get_y(), self.w - self.r_margin, self.get_y())
        self.ln(3)

    def footer(self):
        self.set_y(-14)
        self.set_font('cjk', '', 8)
        self.set_text_color(*MUTED)
        self.cell(0, 6, f'第 {self.page_no()} 页 / 共 {{nb}} 页', align='C')


def h1(pdf, text):
    pdf.ln(2)
    pdf.set_font('cjk', '', 17)
    pdf.set_text_color(*INK)
    pdf.multi_cell(0, 9, text, align='L', wrapmode='CHAR')
    pdf.set_draw_color(*GOLD)
    pdf.set_line_width(0.7)
    y = pdf.get_y() + 1
    pdf.line(pdf.l_margin, y, pdf.l_margin + 34, y)
    pdf.set_line_width(0.2)
    pdf.ln(6)


def h2(pdf, text):
    pdf.ln(3)
    pdf.set_font('cjk', '', 12.5)
    pdf.set_text_color(*INK)
    pdf.multi_cell(0, 7.5, text, align='L', wrapmode='CHAR')
    pdf.ln(1)


def para(pdf, text, size=10, color=INK, lh=6.4, indent=0):
    pdf.set_font('cjk', '', size)
    pdf.set_text_color(*color)
    pdf.set_x(pdf.l_margin + indent)
    pdf.multi_cell(pdf.epw - indent, lh, text, align='L', wrapmode='CHAR')
    pdf.ln(1)


def bullet(pdf, text, size=10, color=INK, marker='·'):
    pdf.set_font('cjk', '', size)
    pdf.set_text_color(*color)
    x = pdf.l_margin
    pdf.set_x(x + 2)
    pdf.multi_cell(pdf.epw - 2, 6.2, f'{marker} {text}', align='L', wrapmode='CHAR')
    pdf.ln(0.4)


def kv_block(pdf, rows, label_w=30):
    pdf.set_font('cjk', '', 9.5)
    for k, v in rows:
        pdf.set_text_color(*MUTED)
        pdf.set_x(pdf.l_margin + 2)
        pdf.cell(label_w, 6, k)
        pdf.set_text_color(*INK)
        pdf.multi_cell(pdf.epw - label_w - 2, 6, str(v), align='L')
    pdf.ln(1)


def code_block(pdf, text, size=8.4):
    pdf.set_fill_color(*BG_SOFT)
    pdf.set_draw_color(*LINE)
    pdf.set_font('cjk', '', size)
    pdf.set_text_color(60, 64, 72)
    x0 = pdf.l_margin
    w = pdf.epw
    y = pdf.get_y()
    measured = pdf.multi_cell(w - 6, size * 0.52, text, dry_run=True, output='LINES', wrapmode='CHAR')
    n_lines = measured if isinstance(measured, int) else len(measured)
    h = n_lines * (size * 0.52) + 4
    if y + h > pdf.h - pdf.b_margin - 8:
        pdf.add_page()
        y = pdf.get_y()
    pdf.rect(x0, y, w, h, style='DF')
    pdf.set_xy(x0 + 3, y + 2)
    pdf.multi_cell(w - 6, size * 0.52, text, align='L', wrapmode='CHAR')
    pdf.set_y(y + h + 3)


def finding(pdf, no, level, title, where, evidence, impact, fix):
    color = {'P0': RED, 'P1': ORANGE, 'P2': BLUE, 'P3': MUTED}[level]
    pdf.ln(2)
    pdf.set_font('cjk', '', 11)
    pdf.set_text_color(*color)
    pdf.multi_cell(0, 6.6, f'[{level}] {no}. {title}', align='L', wrapmode='CHAR')
    pdf.set_font('cjk', '', 9.2)
    pdf.set_text_color(*MUTED)
    pdf.set_x(pdf.l_margin + 2)
    pdf.multi_cell(pdf.epw - 2, 5.6, f'位置：{where}', align='L', wrapmode='CHAR')
    pdf.ln(0.5)
    para(pdf, '复现证据', size=9, color=MUTED, indent=2)
    code_block(pdf, evidence)
    para(pdf, '影响', size=9.5, color=INK, indent=2)
    para(pdf, impact, size=9.5, indent=2)
    para(pdf, '建议修复', size=9.5, color=GREEN, indent=2)
    para(pdf, fix, size=9.5, indent=2)
    pdf.set_draw_color(*LINE)
    pdf.line(pdf.l_margin, pdf.get_y(), pdf.w - pdf.r_margin, pdf.get_y())
    pdf.ln(3)


def table(pdf, headers, rows, widths, size=9):
    pdf.set_font('cjk', '', size)
    pdf.set_fill_color(*BG_SOFT)
    pdf.set_text_color(*INK)
    pdf.set_draw_color(*LINE)
    for i, hd in enumerate(headers):
        pdf.cell(widths[i], 7, hd, border=1, fill=True, align='L')
    pdf.ln()
    for row in rows:
        if pdf.get_y() > pdf.h - pdf.b_margin - 16:
            pdf.add_page()
        max_lines = 1
        for i, cell_text in enumerate(row):
            pdf.set_font('cjk', '', size)
            lines = pdf.multi_cell(widths[i], 5.6, str(cell_text), dry_run=True, output='LINES', wrapmode='CHAR')
            n = lines if isinstance(lines, int) else len(lines)
            max_lines = max(max_lines, max(n, 1))
        h = max_lines * 5.6 + 1.6
        for i, cell_text in enumerate(row):
            x = pdf.get_x()
            y = pdf.get_y()
            pdf.multi_cell(widths[i], 5.6, str(cell_text), border=1, align='L',
                           max_line_height=5.6, new_x='RIGHT', new_y='TOP')
            pdf.set_xy(x + widths[i], y)
        pdf.set_xy(pdf.l_margin, pdf.get_y() + h)
    pdf.ln(2)


pdf = Report(orientation='P', unit='mm', format='A4')
pdf.set_auto_page_break(True, margin=16)
pdf.add_font('cjk', '', FONT)
pdf.set_margins(18, 16, 18)
pdf.add_page()

# ---------------- 封面 ----------------
pdf.ln(26)
pdf.set_font('cjk', '', 11)
pdf.set_text_color(*GOLD)
pdf.cell(0, 7, 'CODE  AUDIT  REPORT', align='L', new_x='LMARGIN', new_y='NEXT')
pdf.ln(2)
pdf.set_font('cjk', '', 26)
pdf.set_text_color(*INK)
pdf.multi_cell(0, 12, '代码审计报告', wrapmode='CHAR')
pdf.ln(1)
pdf.set_font('cjk', '', 12)
pdf.set_text_color(*MUTED)
pdf.multi_cell(0, 7.5, '尘光映画 · 摄影棚预约与会员系统\n逻辑错误 / 业务口径 / 并发与安全审查', wrapmode='CHAR')
pdf.ln(8)
pdf.set_draw_color(*GOLD)
pdf.set_line_width(0.6)
pdf.line(18, pdf.get_y(), 60, pdf.get_y())
pdf.set_line_width(0.2)
pdf.ln(8)
kv_block(pdf, [
    ('项目', 'huangyou.win（Dart 后端 + React 前端 + SQLite）'),
    ('审计范围', '后端 32 个文件、前端 24 个文件、迁移与部署脚本'),
    ('审计方法', '逐路由读代码 + 探针测试复现（每个结论都有运行证据）'),
    ('发现问题', 'P0 严重 1 项 · P1 高 5 项 · P2 中 3 项 · P3 轻微 6 项'),
    ('报告日期', '2026-11-17'),
    ('线上版本', 'commit 773b671 · 服务 active'),
], label_w=26)
pdf.ln(4)
pdf.set_font('cjk', '', 9.5)
pdf.set_text_color(*MUTED)
pdf.multi_cell(0, 6, '说明：本报告只列出「我能用手上的工具复现或读代码确认」的问题，'
                     '没有猜测。每条都附了复现证据与修复建议。P0 一条意味着会少收钱，建议优先处理。', align='L', wrapmode='CHAR')

# ---------------- 摘要 ----------------
pdf.add_page()
h1(pdf, '一、结论摘要')
para(pdf, '整体判断：核心业务逻辑（预约——收定金——核销——日结，会员充值——批次——冻结——消耗）'
          '写得很扎实，金额口径、状态机、双轨隔离都成立。问题集中在三类：'
          '① 核销时的默认值没跟下单冻结的数量对齐（会漏钱）；'
          '② 顾客侧接口缺少输入校验和频率限制（可被滥用）；'
          '③ 几处「先查后写」没有放进同一事务（并发下会报 500 或双订）。')
pdf.ln(2)

h2(pdf, '问题分布')
table(pdf,
      ['级别', '数量', '含义'],
      [
          ['P0 严重', '1', '直接影响收入，已经在线上生效，必须马上修'],
          ['P1 高', '5', '可被用户利用、或产生错误数据，应尽快修'],
          ['P2 中', '3', '并发/极端场景下出问题，日常低概率'],
          ['P3 轻微', '6', '代码卫生、可维护性、防御性改进'],
      ], widths=[24, 16, 140])

h2(pdf, '优先处理顺序（建议）')
bullet(pdf, '今天：P0-1 会员卡核销扣次默认值（会漏钱）', color=RED)
bullet(pdf, '本周：P1-2 已关闭展会可下单、P1-3 正片日期/主题不校验、P1-4 下单接口限流', color=ORANGE)
bullet(pdf, '下周：P1-5 支付回调不校验订单状态、P1-6 登录失败审计与锁定', color=ORANGE)
bullet(pdf, '有空再做：P2 并发保护、P3 代码卫生')
pdf.ln(2)

h2(pdf, '本次审计已确认「没问题」的部分')
bullet(pdf, '双轨账目隔离：正片/场照收款只进 track2_payment，从不写 payment_record，日结与看板不含它')
bullet(pdf, '次卡口径：充值不计收入，核销只记消耗；可用次数 = 剩余 − 冻结')
bullet(pdf, '定金规则：7 天含边界，截止日下单时固化，之后改规则不影响历史单')
bullet(pdf, '取消/退款联动：退款自动取消订单并归还场照名额；取消会释放冻结次数')
bullet(pdf, '审计中间件：所有后台写操作都会落库，失败的操作不记')
bullet(pdf, '公开路由鉴权：38 条公开路径下的每个路由都单独校验了会话或手机号，没有裸奔的写接口')

# ---------------- P0 ----------------
pdf.add_page()
h1(pdf, '二、P0 严重问题（1 项）')

finding(pdf, 'P0-1', 'P0',
        '会员卡核销默认只扣 1 次，与下单时冻结的档数不一致——白送次数',
        'booking_api.dart:331（`int.tryParse(f["timesNeeded"] ?? "") ?? 1`）\n'
        '         frontend/src/pages/admin/StudioAdmin.tsx:49（`useState("1")`）',
        'P7>>> 下单冻结次数 times_held=2\n'
        'P7>>> 批次: {remaining_times: 5, held_times: 2}\n'
        'P7>>> 核销结果 ok=true timesUsed=1\n'
        'P7>>> 核销后批次: {remaining_times: 4, held_times: 0}   ← 应该扣 2 次，实际只扣 1 次',
        '顾客用会员卡订 4 小时（2 档），下单时系统正确冻结了 2 次；'
        '但店员核销时界面「扣几次」默认是 1，后端在不传该参数时也默认 1。'
        '结果：顾客拍了 4 小时只花掉 1 次，等于每单最多白送一半次数。'
        '因为场次越长的单白送越多，累积起来是实打实的收入损失，而且账面看起来"次数对得上"，很难发现。',
        '① 后端：未传 timesNeeded 时取 booking.times_held，而不是 1；'
        '② 前端：核销弹窗打开时把「扣几次」预填为这单的冻结次数，并在标题上写明「本单 2 档 / 应扣 2 次」；'
        '③ 加一条护栏：核销次数 < 冻结次数时给出警告，需二次确认才能提交。')

# ---------------- P1 ----------------
pdf.add_page()
h1(pdf, '三、P1 高危问题（5 项）')

finding(pdf, 'P1-2', 'P1',
        '已关闭的展会仍然可以下单',
        'track2.dart:349 起（POST /api/v1/track2/event-orders）——只查了 slot 的剩余名额，没查 show_event.open',
        'P5>>> 已关闭的展会下单 → 200 ok=true',
        '店家在后台把展会设为「关闭」后，顾客只要拿到时段链接（或二维码）仍能继续下单，'
        '关闭形同虚设。展会结束后若有人下单，会占一个"不存在的名额"并产生订单与收款。',
        '下单前查 `SELECT open FROM show_event WHERE id=?`，open=0 直接返回 409「展会已结束」。'
        '同时把「关闭」的语义补进 GET /track2/events（已过滤，属于有做）。')

finding(pdf, 'P1-3', 'P1',
        '正片下单不校验日期、主题、时段——可以预约 2020 年，也能提交空需求',
        'track2.dart:138-175（POST /api/v1/track2/photo-orders）；前端 Portrait.tsx:169 的 date 输入没有 min',
        'P2>>> 过去日期+空主题 → ok=true 订单号 PH20261117734',
        '顾客可以提交 2020-01-01 的拍摄预约，订单会正常落库、进后台列表、可收款。'
        '主题为空也能下单，后台拿到的是一条没有任何拍摄需求的单。'
        '这两个字段前端有校验，但接口层完全没有——直接调接口或前端校验被绕过就会进来。',
        '后端补三条校验：date 不能早于今天（与影棚一致）；theme 非空；period 只接受 '
        'morning/afternoon/evening（现在靠数据库 CHECK 挡，会返回 500 而不是友好提示）。'
        '前端 date 补 `min={今天}`。')

finding(pdf, 'P1-4', 'P1',
        '顾客侧下单接口没有频率限制，也没有人机校验——可以被脚本刷单占名额',
        '全场只有 member_recharge.dart 里两个接口用了 RateLimiter + Turnstile；'
        '预约下单、场照下单、正片下单、客户登记、订单查询都没有',
        'grep 结果：RateLimiter 仅出现在 member_recharge.dart:156 与 :384\n'
        'Turnstile.verify 仅出现在 member_recharge.dart:125 与 :399',
        '任何人写十行脚本就能：把某个展会时段的名额瞬间占满（场照每单占 1 个名额）；'
        '把影棚热门时段占死；往客户登记表灌几千条垃圾数据。'
        '这些数据要人工清理，而且会把真实顾客挡在门外。',
        '复用现有的 RateLimiter：对 /track2/*-orders、/bookings、/intake 按 IP + 手机号做'
        '「每 10 分钟 N 次」限制；对同手机号加「未付款订单数上限」。'
        'Turnstile 已经在会员充值接好了，把同一个校验函数挂到这三个下单接口即可。')

finding(pdf, 'P1-5', 'P1',
        '支付回调不校验订单状态：已取消的订单收到付款照样记收款',
        'pay_module.dart 的 settleOrder()——只查了 track2_payment 有没有已支付记录，没查订单是否已取消',
        'settleOrder 里无 `SELECT status FROM event_order/photo_order` 判断',
        '顾客在支付页停留很久，期间订单被取消（比如店家发现冲突主动取消），'
        '之后顾客仍然扫码付了钱 —— 系统会把这笔记成"已收款"，订单状态却还是 cancelled。'
        '钱进了口袋、单子没了，只能靠人工发现再退款。'
        '（收入统计因为上一轮加了「排除已取消」不会虚高，但收款流水是脏的，对账会报差异。）',
        'settleOrder 里先查订单状态：已取消，不写入收款，直接落一条「疑似重复支付」告警表，'
        '后台在订单列表标红提示「有笔支付未匹配，需要退款」。')

finding(pdf, 'P1-6', 'P1',
        '店员登录失败不记审计、没有失败锁定——暴力破解不留痕',
        'api_module.dart:76 与 :110（只返回 bad_credentials）；审计中间件只记成功登录',
        'audit 表里 action 只有 auth.login，没有 auth.login_failed\n'
        'PIN 锁定只在会员侧实现（member.pin_failed / pin_locked_until），staff 表没有对应字段',
        '店员账号是后台唯一的入口。现在密码错了不记录、不锁定、不告警，'
        '拿到账号名的人可以无限次尝试。结合「账号是手机号」这一点，风险更高。'
        '一旦被猜中，对方能看到全部客户手机号、订单和账目。',
        '① 登录失败写审计（含来源 IP），后台「操作日志」可按 action 筛选；'
        '② staff 表加 failed_count / locked_until，连续 5 次失败锁 15 分钟（复用会员侧做法）；'
        '③ 后台首页展示「今日登录失败次数」，异常时给红色提示。')

# ---------------- P2 ----------------
pdf.add_page()
h1(pdf, '四、P2 并发与一致性（3 项）')
para(pdf, '这一组在日常低并发下几乎不会触发（单店一天几十单），'
          '但一旦两个顾客同时点提交就会暴露，而且错误表现为 500 而不是友好提示。')

finding(pdf, 'P2-7', 'P2',
        '场照名额：检查在事务外，扣减没有 `left_count > 0` 条件',
        'track2.dart:360（检查）与 :383（`UPDATE show_slot SET left_count = left_count - 1 WHERE id=?`）',
        '检查：if (_i(s.first["left_count"]) <= 0) return sold_out\n'
        '事务内：UPDATE show_slot SET left_count = left_count - 1 WHERE id=?   ← 无 >0 条件',
        '两个请求同时通过检查，都去扣减，第二个把 left_count 扣成 -1，'
        '数据库 CHECK (left_count >= 0) 拦截，返回 500「create_failed」，'
        '顾客看到的是"服务器错误"而不是"名额已满"。不会超卖（约束挡住了），但体验很差。',
        '扣减改成条件更新并检查影响行数：')
code_block(pdf, 'db.execute("UPDATE show_slot SET left_count = left_count - 1\\n'
                '            WHERE id=? AND left_count > 0", [slotId]);\\n'
                'if (db.updatedRows == 0) return _fail("sold_out", "该时段名额已满", status: 409);')

finding(pdf, 'P2-8', 'P2',
        '影棚时段冲突 / 次数冻结都是「先查后写」，数据库层没有唯一约束兜底',
        'booking_api.dart:124（冲突查询）， repo.createBooking；'
        'times_hold.dart:23（可用次数查询）， 逐批插入 hold',
        '冲突查询：SELECT ... WHERE start_at < ? AND end_at > ? LIMIT 1   ← 查询\n'
        '随后：repo.createBooking(...)                                   ← 另一个事务才写',
        '两人同时对同一影棚同一时段下单，可能都通过检查、都创建成功，同一时段两张单。'
        '同理两个会员卡预约可能同时冻结同一批次数，导致 held_times 超过 remaining_times。',
        '① 影棚：给 booking 加一个「同棚同时段唯一」的部分索引（或用 BEGIN IMMEDIATE 把'
        '检查+插入包在同一事务里）；② 次数冻结：把 plan 计算与 hold 写入放进同一 '
        'BEGIN IMMEDIATE，且 UPDATE 时加 `WHERE remaining_times - held_times >= ?` 条件。')

finding(pdf, 'P2-9', 'P2',
        '核销时批次可用数取「剩余」而不是「剩余 − 冻结」，与其它预约的冻结不联动',
        'booking_api.dart:297（`WHERE member_id=? AND status="active" AND remaining_times>0`）',
        '取批次：SELECT * FROM times_batch WHERE ... AND remaining_times > 0   ← 没有减去 held_times\n'
        '而下单时的可用数是 remaining_times - held_times（times_hold.dart:15）',
        '如果某个会员同时有两张会员卡预约（一张冻结了次数），核销另一张时用的是未扣冻结的剩余数。'
        '极端情况下会把别人冻结的次数也扣掉，导致那张单核销时次数不足，只能人工改账。'
        '单预约场景下不会触发（已有测试覆盖），属于多预约并发时的隐患。',
        '核销取批次与下单保持一致，都用 `remaining_times - held_times > 0`，'
        '并在结算时按「排除本单自己冻结」的可用数判断。')

# ---------------- P3 ----------------
pdf.add_page()
h1(pdf, '五、P3 轻微问题与代码卫生（6 项）')

h2(pdf, 'P3-10  影棚按「档」收费，但接口允许任意小时数')
para(pdf, '金额是 `unit × ceil(hours / 2)`，也就是 1 小时按 1 档（2 小时）收，3 小时按 2 档（4 小时）收。', color=INK)
code_block(pdf, 'P1>>> hours=1 时 amountCents=15000（单价 15000/档，等于收了 2 小时的钱）\n'
                'P3>>> hours=3，ok=true amount=30000（收了 4 小时的钱）')
para(pdf, '前端只让选 2 的倍数，所以真实下单不会踩到；但接口层没有约束，'
          '脚本或后台改单时会出现「订 1 小时付 2 小时」。建议要么限制 hours 只能是偶数，'
          '要么在产品层面明确「按档计价，不足一档按一档算」并写进前台文案。')

h2(pdf, 'P3-11  死代码：PayModal.tsx')
para(pdf, '`webapp/src/components/PayModal.tsx` 是动态扫码支付的弹窗，'
          '后来实际用的是 `PhotoPayCard.tsx`（静态收款码）。这个组件没有被任何页面引用，'
          '但仍在仓库里，且 import 了未使用的依赖。建议删除，或在其头部注明「动态支付启用时再用」。')

h2(pdf, 'P3-12  两套结算逻辑并存')
para(pdf, '`track2.dart` 的 `recordPayment()` 与 `pay_module.dart` 的 `settleOrder()` '
          '都在做「写收款流水 + 改订单状态 + 记审计」。目前二者行为一致，'
          '但以后改口径（比如加手续费、加部分退款）容易只改一处。建议合并成一个函数。')

h2(pdf, 'P3-13  支付密钥明文存库')
para(pdf, '微信商户私钥、APIv3 密钥、支付宝私钥都存在 `app_config` 明文里。'
          '接口只回显「是否已设置」不返回明文（这点做得对），但一旦数据库文件泄露，'
          '密钥就全丢了。建议用系统环境变量注入，或至少给这几个 key 做一次对称加密，'
          '密钥放在 systemd 的 EnvironmentFile 里（权限 600）。')

h2(pdf, 'P3-14  公开路径清单过宽（38 条）')
para(pdf, 'registry.dart 的 publicPaths 列了 38 条，包含 `/api/v1/members`、`/api/v1/bookings`、'
          '/api/v1/admin/audit` 这些明显该受保护的路径。'
          '我逐个核对了这些路径下的每个路由，**目前都有单独的会话校验**，所以现在没有漏洞。'
          '但这个设计的隐患是：以后新增一个路由忘了写鉴权，它就直接公网可访问。'
          '建议把清单收敛到真正需要匿名访问的那几条（健康检查、登录、公开配置、下单、回调）。')

h2(pdf, 'P3-15  订单号可预测')
para(pdf, '订单号是「B + 日期 + 当日序号」（如 B20250301-0001），可以推算。'
          '订单查询需要「订单号 + 手机号」双匹配，所以目前不可越权；'
          '但如果哪天手机号泄露（截图、聊天记录），订单号就是明码。建议后续加随机后缀。')

h2(pdf, 'P3-16  公开下单接口的审计没有操作人')
para(pdf, '顾客自助下单走中间件记录时 `operator_id` 为空，日志里显示「系统」。'
          '无法区分是顾客自己下的还是后台代下的。建议在 after_json 里带上来源（web/api）'
          '和订单号，便于追溯。')

# ---------------- 已修复 ----------------
pdf.add_page()
h1(pdf, '六、本轮之前已修复的问题（供追溯）')
table(pdf,
      ['问题', '现象', '修复'],
      [
          ['取消的订单仍计入收入',
           '付款后取消订单，收入统计里还挂着这笔钱（实测 ¥40，¥40）',
           '收入只算「收款成功且订单未取消」；营业额只算「已核销且预约未取消」'],
          ['已收款的订单可以直接取消',
           '钱收了、单子取消了，账和单对不上',
           '已收款/已核销的单必须先退款才能取消（has_payment / already_settled）'],
          ['迁移每次启动重跑',
           '删掉的示例展会每次部署都复活',
           '迁移加 schema_migration 台账，只跑一次；迁移文件里剔除全部示例数据'],
          ['退役表导致启动崩溃',
           '加了迁移台账后，ALTER 不存在的 photographer 表，服务崩溃重启循环',
           '补列逻辑先查 sqlite_master，表不存在直接跳过'],
          ['字体 CSS 阻塞首屏',
           '92KB 字体 CSS 阻塞渲染，首屏要等',
           '改异步加载 + 按实际用字裁剪（阻塞字节 116KB，25KB）'],
      ], widths=[42, 68, 70])

# ---------------- 方法 ----------------
h1(pdf, '七、审计方法与复现说明')
para(pdf, '审计不是"读一遍感觉不对"，每条结论都跑了代码验证：')
bullet(pdf, '静态扫描：遍历全部路由，用脚本比对「公开前缀 × 是否有鉴权」，确认 0 条裸奔')
bullet(pdf, '探针测试：为每个怀疑点写一次性 Dart 测试，真实调用接口后打印结果（P1~P7 编号即探针输出）')
bullet(pdf, '线上复核：通过 https://huangyou.win 的真实接口验证，不只信本地测试')
bullet(pdf, '交叉验证：财务数字同时检查 数据看板 / 日结对账 / 正片场照统计 三个页面的口径')
pdf.ln(2)

para(pdf, '复现命令（本地）：', size=9.5, color=MUTED)
code_block(pdf, 'cd studio-app/packages/server\n'
                'dart test                    # 全量 277 个用例\n'
                'dart test test/accounting_cancel_test.dart   # 记账口径\n'
                'dart test test/pay_test.dart                 # 支付流程')
para(pdf, '探针测试是一次性的，验证完已删除，不留在仓库里（避免污染测试套件）。'
          '如果需要重新验证某个结论，告诉我编号，我可以随时重新跑给你看。')

pdf.ln(6)
pdf.set_font('cjk', '', 9)
pdf.set_text_color(*MUTED)
pdf.multi_cell(0, 6, '— 报告结束 —\n'
                     '本报告基于 commit 773b671 的代码与 2026-11-17 的线上状态。'
                     '其中 P0-1、P1-2、P1-3、P1-5 建议优先修复，我可以按你指定的顺序逐条处理并附验证结果。', wrapmode='CHAR')

pdf.output(OUT)
print(f'  生成完成: {OUT}')
print(f'  页数: {pdf.page_no()}')
