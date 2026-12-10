import { useEffect, useState } from 'react'
import { CalendarClock, CheckCircle2, MapPin, Ticket, Users } from 'lucide-react'
import { backendTrack2, toEventShow } from '../services/backend'
import { daysBetween } from '../services/util'
import type { EventBooking, EventShow } from '../types'
import PhotoPayCard from '../components/PhotoPayCard'
import { Button, CardSkeletonGrid, Empty, Field, Input, Tag, Textarea } from '../components/ui'
import { useToast } from '../components/Toast'

const PHONE_RE = /^1[3-9]\d{9}$/

export default function EventPage() {
  const toast = useToast()
  const [list, setList] = useState<EventShow[] | null>(null)
  const [active, setActive] = useState<EventShow | null>(null)
  /** 已选时段：支持跨天多选 */
  /** 已选时段：每一天各自填角色与张数 */
  const [picked, setPicked] = useState<{ slotId: string; series: string; shots: number }[]>([])
  /** 当前查看的日期 */
  const [day, setDay] = useState('')
  const [form, setForm] = useState({
    cosName: '', series: '', contactName: '', phone: '', remark: '',
    mutual: false,   // 互勉合作：免费，金额 0 元
  })
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [submitting, setSubmitting] = useState(false)
  const [done, setDone] = useState<EventBooking | null>(null)

  const load = () =>
    backendTrack2.events().then((r) => setList(r.map(toEventShow))).catch(() => setList([]))
  useEffect(() => { load() }, [])

  const daysOf = (e: EventShow) => daysBetween(e.date, e.endDate ?? e.date)

  const openEvent = (e: EventShow) => {
    setActive(e)
    setPicked([])
    const days = daysOf(e)
    const firstDayWithSlot = days.find((d) => e.slots.some((x) => (x.date ?? e.date) === d && x.left > 0))
    setDay(firstDayWithSlot ?? days[0])
    setDone(null)
    setErrors({})
  }

  const submit = async () => {
    if (!active) return
    if (picked.length === 0) { toast.push('请至少选择一个拍摄时段', 'err'); return }
    for (const p of picked) {
      const s = active.slots.find((x) => x.id === p.slotId)
      if (!s || s.left <= 0) { toast.push('所选时段名额不足，请重新选择', 'err'); return }
    }

    const e: Record<string, string> = {}
    if (!form.cosName.trim()) e.cosName = '请填写 CN'
    if (!form.contactName.trim()) e.contactName = '请填写 QQ'
    if (!PHONE_RE.test(form.phone)) e.phone = '手机号格式不正确'
    if (picked.some((p) => !p.series.trim())) {
      e.series = '请填写每一天的拍摄角色'
    }
    if (picked.some((p) => !Number.isInteger(p.shots) || p.shots < 1 || p.shots > 99)) {
      e.shots = '拍摄张数需为 1-99 的整数'
    }
    setErrors(e)
    if (Object.keys(e).length) { toast.push('请检查表单', 'err'); return }

    setSubmitting(true)
    try {
      {
        const r = await backendTrack2.createEventOrder({
          customerName: form.contactName, phone: form.phone,
          cosName: form.cosName, series: form.series,
          remark: form.remark,
          mutual: form.mutual ? '1' : '',
          items: picked.map((p) => ({
            slotId: p.slotId, series: p.series.trim(), shots: p.shots,
          })),
        })
        setDone({
          id: r.id, orderNo: r.orderNo || '', voucherCode: r.voucherCode,
          eventId: active.id, eventName: active.name, slotId: picked[0]?.slotId ?? '',
          slotTime: r.lines.map((l) => `${l.date.slice(5)} ${l.time}`).join(' / '),
          userId: '', contactName: form.contactName,
          phone: form.phone, cosName: form.cosName, series: form.series,
          expectedShots: r.shots, remark: form.remark,
          isMutual: r.isMutual,
          amount: r.amountCents / 100, payMethod: 'offline',
          status: 'pending', adminRemark: '',
          createdAt: new Date().toISOString(),
        })
        load()
        toast.push('已提交，店家确认后会联系你付款')
        window.scrollTo({ top: 0, behavior: 'smooth' })
      }
    } catch (err) {
      toast.push((err as Error).message, 'err')
    } finally {
      setSubmitting(false)
    }
  }

  // ---------- 凭证 ----------
  if (active && done) {
    return (
      <div className="page" style={{ maxWidth: 620 }}>
        <div className="voucher">
          <CheckCircle2 size={40} color="#3FCF8E" />
          <h1 className="h1 mt12">场照凭证</h1>
          <p className="sub mb16">{done.eventName} · {done.slotTime}</p>
          <div className="qr-box">
            {Array.from({ length: 121 }).map((_, i) => {
              const seed = done.voucherCode.charCodeAt(i % done.voucherCode.length) + i * 7
              return <div key={i} className={`qr-cell${seed % 3 === 0 ? ' off' : ''}`} />
            })}
          </div>
          <div className="code">{done.voucherCode}</div>
          <div className="muted fs12 mt8">到场出示此凭证，或报预约编号</div>
          <div className="note gold mt24" style={{ textAlign: 'left' }}>
            <div className="kv"><span className="k">预约编号</span><span className="v code">{done.orderNo}</span></div>
            <div className="kv"><span className="k">CN</span><span className="v">{done.cosName}</span></div>
            <div className="kv"><span className="k">角色</span><span className="v">{done.series || '—'}</span></div>
            <div className="kv"><span className="k">张数</span><span className="v">{done.expectedShots} 张</span></div>
            <div className="kv">
              <span className="k">金额</span>
              <span className="v gold">
                ¥{done.amount.toFixed(2)}
                {done.isMutual && <span className="tag tag-gold" style={{ marginLeft: 8 }}>互勉 · 免费</span>}
              </span>
            </div>
            <div className="kv"><span className="k">状态</span><span className="v"><Tag tone="gold">待确认</Tag></span></div>
          </div>
          {done.id && (
            <PhotoPayCard
              orderKind="event"
              orderId={done.id}
              amountYuan={done.amount}
              phone={done.phone}
              isMutual={done.isMutual}
            />
          )}

          <div className="row mt24" style={{ justifyContent: 'center' }}>
            <Button onClick={() => { setActive(null); setDone(null) }}>返回展会列表</Button>
            <Button variant="ghost" onClick={() => window.print()}>打印凭证</Button>
          </div>
        </div>
      </div>
    )
  }

  // ---------- 预约表单 ----------
  if (active) {
    return (
      <div className="page">
        <button className="btn btn-ghost btn-sm mb16" onClick={() => setActive(null)}>← 返回展会列表</button>
        <div className="layout-main-side">
          <div className="card card-pad">
            <div className="row-between" style={{ flexWrap: 'wrap', gap: 8 }}>
              <div className="h3" style={{ marginBottom: 8 }}>选择拍摄时段</div>
              <span className="muted fs12">可以跨天选择多个时段，一次下单</span>
            </div>

            {/* 日期条：展会日期范围内的每一天 */}
            {(() => {
              const days = daysOf(active)
              return days.length > 1 ? (
                <div className="ef-days" style={{ marginBottom: 10 }}>
                  {days.map((d) => {
                    const dt = new Date(d + 'T00:00:00')
                    const left = active.slots
                      .filter((x) => (x.date ?? active.date) === d)
                      .reduce((a, x) => a + x.left, 0)
                    return (
                      <button key={d}
                        type="button"
                        className={`ef-day${day === d ? ' on' : ''}${left === 0 ? ' full' : ''}`}
                        onClick={() => setDay(d)}>
                        <b>{dt.getMonth() + 1}/{dt.getDate()}</b>
                        <i>周{['日', '一', '二', '三', '四', '五', '六'][dt.getDay()]}</i>
                        <em>{left > 0 ? `剩 ${left}` : '已满'}</em>
                      </button>
                    )
                  })}
                </div>
              ) : null
            })()}

            <div className="slots" style={{ marginBottom: 18 }}>
              {active.slots.filter((s) => (s.date ?? active.date) === day).length === 0 && (
                <div className="muted fs13">这一天还没有排时段</div>
              )}
              {active.slots
                .filter((s) => (s.date ?? active.date) === day)
                .map((s) => {
                  const full = s.left <= 0
                  const on = picked.some((p) => p.slotId === s.id)
                  return (
                    <div key={s.id}
                      className={`pkg${on ? ' on' : ''}`}
                      style={{
                        padding: 12, textAlign: 'left', minWidth: 132,
                        opacity: full ? 0.45 : 1,
                        cursor: full ? 'not-allowed' : 'pointer',
                      }}
                      onClick={() => {
                        if (full) return
                        setPicked((prev) => on
                          ? prev.filter((p) => p.slotId !== s.id)
                          : [...prev, { slotId: s.id, series: '', shots: 4 }])
                      }}>
                      <div className="row-between">
                        <b>{s.time}</b>
                        {on && <Ticket size={14} color="#E0B060" />}
                      </div>
                      <div className={full ? 'danger-text fs12' : 'fs12 muted'}>
                        {full ? '已约满' : `剩 ${s.left}/${s.total}`}
                      </div>
                    </div>
                  )
                })}
            </div>

            {picked.length > 0 && (
              <div className="card card-pad mb16" style={{ background: 'rgba(224,176,96,.05)' }}>
                <div className="row-between mb12">
                  <b>已选 {picked.length} 个时段</b>
                  <button className="btn btn-sm btn-ghost" onClick={() => setPicked([])}>清空</button>
                </div>
                <div className="col" style={{ gap: 8 }}>
                  {picked.map((p) => {
                    const s = active.slots.find((x) => x.id === p.slotId)
                    return (
                      <div key={p.slotId}
                        style={{ borderTop: '1px solid var(--line)', paddingTop: 10 }}>
                        <div className="row-between" style={{ gap: 10, flexWrap: 'wrap' }}>
                          <span className="fs13">
                            {(s?.date ?? active.date).slice(5)}　{s?.time}
                          </span>
                          <div className="row" style={{ gap: 6, alignItems: 'center' }}>
                            <span className="muted fs12">张数</span>
                            <div style={{ width: 72 }}>
                              <Input type="number" min={1} value={String(p.shots)}
                                onChange={(v) => setPicked((prev) => prev.map((x) =>
                                  x.slotId === p.slotId
                                    ? { ...x, shots: v.trim() === '' ? 0 : Number(v) } : x))} />
                            </div>
                            <button className="btn btn-sm btn-ghost"
                              onClick={() => setPicked((prev) => prev.filter((x) => x.slotId !== p.slotId))}>
                              移除
                            </button>
                          </div>
                        </div>
                        <div className="mt8">
                          <Field label="角色" required>
                            <Input value={p.series}
                              onChange={(v) => setPicked((prev) => prev.map((x) =>
                                x.slotId === p.slotId ? { ...x, series: v } : x))}
                              placeholder="这一天的拍摄角色" />
                          </Field>
                        </div>
                      </div>
                    )
                  })}
                </div>
              </div>
            )}

            <div className="h3">填写预约信息</div>
            <div className="form-2col" >
              <Field label="CN" required error={errors.cosName}>
                <Input value={form.cosName} error={!!errors.cosName}
                  onChange={(v) => setForm({ ...form, cosName: v })} placeholder="你的 CN" />
              </Field>
              <div />
              <Field label="QQ" required error={errors.contactName}>
                <Input value={form.contactName} error={!!errors.contactName}
                  onChange={(v) => setForm({ ...form, contactName: v })} />
              </Field>
              <Field label="手机号" required error={errors.phone}>
                <Input value={form.phone} error={!!errors.phone} maxLength={11}
                  onChange={(v) => setForm({ ...form, phone: v })} placeholder="11 位手机号" />
              </Field>
            </div>
            {errors.series && <div className="note danger mb12">{errors.series}</div>}
            {errors.shots && <div className="note danger mb12">{errors.shots}</div>}
            <Field label="备注">
              <Textarea value={form.remark} maxLength={200}
                onChange={(v) => setForm({ ...form, remark: v })}
                placeholder="喜欢的构图、动作、想避开的角度等" />
            </Field>

            {/* 互勉合作：打开后费用为 0 */}
            <div className="card card-pad" style={{
              padding: '14px 16px',
              borderColor: form.mutual ? 'rgba(224,176,96,.55)' : 'var(--line)',
              background: form.mutual ? 'rgba(224,176,96,.07)' : 'transparent',
            }}>
              <label className="row-between" style={{ cursor: 'pointer', gap: 12 }}>
                <div className="row" style={{ gap: 10 }}>
                  <input
                    type="checkbox"
                    checked={form.mutual}
                    onChange={e => setForm({ ...form, mutual: e.target.checked })}
                    style={{ width: 18, height: 18, accentColor: 'var(--gold)' }}
                  />
                  <div>
                    <div style={{ fontWeight: 600 }}>互勉合作（免费）</div>
                    <div className="muted fs12">
                      摄影师与 Coser 互相出片，不收取费用，费用按 ¥0 结算
                    </div>
                  </div>
                </div>
                {form.mutual && <span className="tag tag-gold">已选互勉</span>}
              </label>
            </div>
          </div>

          <div style={{ position: 'sticky', top: 86 }}>
            <div className="card card-pad">
              <div style={{ fontWeight: 600 }}>{active.name}</div>
              <div className="muted fs12 mt8"><MapPin size={12} style={{ verticalAlign: -2 }} /> {active.city} · {active.venue}</div>
              <div className="muted fs12 mt8">
                <CalendarClock size={12} style={{ verticalAlign: -2 }} />
                {' '}
                {daysBetween(active.date, active.endDate ?? active.date).length > 1
                  ? `${active.date} → ${active.endDate}`
                  : active.date}
              </div>
              {daysBetween(active.date, active.endDate ?? active.date).length > 1 && (
                <div className="muted fs12 mt8">
                  正在查看　<b style={{ color: 'var(--gold)' }}>{day.slice(5).replace('-', '/')}</b>
                </div>
              )}
              <div className="kv mt16">
                <span className="k">已选时段</span>
                <span className="v">{picked.length > 0 ? `${picked.length} 个` : '未选择'}</span>
              </div>
              {picked.length > 0 && (
                <div className="muted fs12" style={{ lineHeight: 1.9 }}>
                  {picked.map((p) => {
                    const s = active.slots.find((x) => x.id === p.slotId)
                    return <div key={p.slotId}>{(s?.date ?? active.date).slice(5)}　{s?.time}　{p.shots} 张</div>
                  })}
                </div>
              )}
              {form.mutual ? (
                <>
                  <div className="kv"><span className="k">合作方式</span><span className="v">互勉（免费）</span></div>
                  <div className="kv">
                    <span className="k">费用</span>
                    <span className="v gold" style={{ fontSize: 18 }}>¥0</span>
                  </div>
                  <div className="note mt12" style={{ borderColor: 'rgba(224,176,96,.45)' }}>
                    互勉订单无需付款，到场出示凭证即可
                  </div>
                </>
              ) : (
                <>
                  <div className="kv">
                    <span className="k">单价 × 总张数</span>
                    <span className="v">
                      ¥{active?.pricePerShot ?? 0} ×
                      {picked.reduce((a, p) => a + (Number(p.shots) || 0), 0)}
                    </span>
                  </div>
                  <div className="kv">
                    <span className="k">费用</span>
                    <span className="v gold" style={{ fontSize: 18 }}>
                      ¥{(
                        (active?.pricePerShot ?? 0) *
                        picked.reduce((a, p) => a + (Number(p.shots) || 0), 0)
                      ).toFixed(0)}
                    </span>
                  </div>
                  <div className="note mt12">提交后店家会联系你确认档期与付款，到店付款即可</div>
                </>
              )}
              <Button block className="mt12" loading={submitting} disabled={picked.length === 0} onClick={submit}>
                {picked.length === 0
                  ? '请选择拍摄时段'
                  : form.mutual ? '提交互勉预约（免费）' : '提交预约（待店家确认）'}
              </Button>
            </div>
          </div>
        </div>
      </div>
    )
  }

  // ---------- 展会列表 ----------
  return (
    <div className="page">
      <h1 className="h1 serif">场照预约</h1>
      <p className="sub mb16">漫展 / 活动现场跟拍，选定展会与时段即可锁定名额。</p>

      {list === null ? (
        <CardSkeletonGrid n={3} />
      ) : list.length === 0 ? (
        <Empty text="暂无开放预约的展会" />
      ) : (
        <div className="col" style={{ gap: 16 }}>
          {list.map((ev) => {
            const totalLeft = ev.slots.reduce((s, x) => s + x.left, 0)
            const full = totalLeft === 0
            return (
              <div key={ev.id} className="card hoverable" style={{ overflow: 'hidden' }}>
                <div className="layout-row-3" style={{ gridTemplateColumns: 'minmax(0,1fr) auto' }}>
                  <div className="card-body">
                    <div className="row" style={{ gap: 10, marginBottom: 6 }}>
                      <span style={{ fontWeight: 600, fontSize: 16 }}>{ev.name}</span>
                      {full ? <Tag tone="danger">已约满</Tag> : <Tag tone="ok">可预约</Tag>}
                    </div>
                    <div className="muted fs12"><MapPin size={12} style={{ verticalAlign: -2 }} /> {ev.city} · {ev.venue}</div>
                    <div className="muted fs12 mt8">
                      <CalendarClock size={12} style={{ verticalAlign: -2 }} />
                      {' '}
                      {daysBetween(ev.date, ev.endDate ?? ev.date).length > 1
                        ? `${ev.date} → ${ev.endDate}`
                        : ev.date}
                    </div>
                    <div className="row mt12" style={{ gap: 8 }}>
                      {ev.slots.map((s) => (
                        <Tag key={s.id} tone={s.left > 0 ? 'info' : 'danger'}>
                          {s.time} · {s.left > 0 ? `余 ${s.left}` : '已满'}
                        </Tag>
                      ))}
                    </div>
                  </div>
                  <div className="card-body" style={{ display: 'flex', flexDirection: 'column', justifyContent: 'center', gap: 10 }}>
                    <div className="center">
                      <div className="muted fs12">剩余名额</div>
                      <div className="gold" style={{ fontSize: 22, fontWeight: 600 }}>
                        <Users size={16} style={{ verticalAlign: -2 }} /> {totalLeft}
                      </div>
                    </div>
                    <Button size="sm" disabled={full} onClick={() => openEvent(ev)}>
                      <Ticket size={14} /> {full ? '已约满' : '立即预约'}
                    </Button>
                  </div>
                </div>
              </div>
            )
          })}
        </div>
      )}
    </div>
  )
}
