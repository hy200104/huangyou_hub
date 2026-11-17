import { useEffect, useState } from 'react'
import { CalendarClock, CheckCircle2, MapPin, Ticket, Users } from 'lucide-react'
import { backendTrack2, toEventShow } from '../services/backend'
import type { EventBooking, EventShow } from '../types'
import PhotoPayCard from '../components/PhotoPayCard'
import { Button, CardSkeletonGrid, Empty, Field, Input, Tag, Textarea } from '../components/ui'
import { useToast } from '../components/Toast'

const PHONE_RE = /^1[3-9]\d{9}$/

export default function EventPage() {
  const toast = useToast()
  const [list, setList] = useState<EventShow[] | null>(null)
  const [active, setActive] = useState<EventShow | null>(null)
  const [slotId, setSlotId] = useState('')
  const [form, setForm] = useState({
    cosName: '', series: '', contactName: '', phone: '', expectedShots: '4', remark: '',
    mutual: false,   // 互勉合作：免费，金额 0 元
  })
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [submitting, setSubmitting] = useState(false)
  const [done, setDone] = useState<EventBooking | null>(null)

  const load = () =>
    backendTrack2.events().then((r) => setList(r.map(toEventShow))).catch(() => setList([]))
  useEffect(() => { load() }, [])

  const openEvent = (e: EventShow) => {
    setActive(e)
    const first = e.slots.find((s) => s.left > 0)
    setSlotId(first?.id ?? '')
    setDone(null)
    setErrors({})
  }

  const submit = async () => {
    if (!active) return
    const slot = active.slots.find((s) => s.id === slotId)
    if (!slot) { toast.push('请选择拍摄时段', 'err'); return }
    if (slot.left <= 0) { toast.push('该时段名额已满', 'err'); return }

    const e: Record<string, string> = {}
    if (!form.cosName.trim()) e.cosName = '请填写 CN'
    if (!form.contactName.trim()) e.contactName = '请填写 QQ'
    if (!PHONE_RE.test(form.phone)) e.phone = '手机号格式不正确'
    const shots = Number(form.expectedShots)
    if (!Number.isFinite(shots) || shots < 1 || shots > 100) e.expectedShots = '张数 1-100'
    setErrors(e)
    if (Object.keys(e).length) { toast.push('请检查表单', 'err'); return }

    setSubmitting(true)
    try {
      {
        const r = await backendTrack2.createEventOrder({
          slotId, customerName: form.contactName, phone: form.phone,
          cosName: form.cosName, series: form.series,
          expectedShots: shots, remark: form.remark,
          mutual: form.mutual ? '1' : '',
        })
        setDone({
          id: r.id, orderNo: '', voucherCode: r.voucherCode,
          eventId: active.id, eventName: active.name, slotId,
          slotTime: r.slotTime, userId: '', contactName: form.contactName,
          phone: form.phone, cosName: form.cosName, series: form.series,
          expectedShots: shots, remark: form.remark,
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
    const slot = active.slots.find((s) => s.id === slotId)
    return (
      <div className="page">
        <button className="btn btn-ghost btn-sm mb16" onClick={() => setActive(null)}>← 返回展会列表</button>
        <div className="layout-main-side">
          <div className="card card-pad">
            <div className="h3">选择拍摄时段</div>
            <div className="col" style={{ gap: 8, marginBottom: 18 }}>
              {active.slots.map((s) => {
                const full = s.left <= 0
                return (
                  <div key={s.id}
                    className={`pkg${slotId === s.id ? ' on' : ''}`}
                    style={{ padding: 14, textAlign: 'left', opacity: full ? 0.45 : 1, cursor: full ? 'not-allowed' : 'pointer' }}
                    onClick={() => !full && setSlotId(s.id)}>
                    <div className="row-between">
                      <b>{s.time}</b>
                      <span className={full ? 'danger-text fs12' : 'fs12 muted'}>
                        {full ? '已约满' : `剩余 ${s.left} / ${s.total} 名额`}
                      </span>
                    </div>
                  </div>
                )
              })}
            </div>

            <div className="h3">填写预约信息</div>
            <div className="form-2col" >
              <Field label="CN" required error={errors.cosName}>
                <Input value={form.cosName} error={!!errors.cosName}
                  onChange={(v) => setForm({ ...form, cosName: v })} placeholder="你的 CN" />
              </Field>
              <Field label="角色">
                <Input value={form.series} onChange={(v) => setForm({ ...form, series: v })}
                  placeholder="如：雷电将军" />
              </Field>
              <Field label="QQ" required error={errors.contactName}>
                <Input value={form.contactName} error={!!errors.contactName}
                  onChange={(v) => setForm({ ...form, contactName: v })} />
              </Field>
              <Field label="手机号" required error={errors.phone}>
                <Input value={form.phone} error={!!errors.phone} maxLength={11}
                  onChange={(v) => setForm({ ...form, phone: v })} placeholder="11 位手机号" />
              </Field>
            </div>
            <Field label="张数" required error={errors.expectedShots}>
              <Input value={form.expectedShots} type="number" min={1} error={!!errors.expectedShots}
                onChange={(v) => setForm({ ...form, expectedShots: v })} />
            </Field>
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
              <div className="muted fs12 mt8"><CalendarClock size={12} style={{ verticalAlign: -2 }} /> {active.date}</div>
              <div className="kv mt16"><span className="k">已选时段</span><span className="v">{slot?.time ?? '未选择'}</span></div>
              <div className="kv"><span className="k">剩余名额</span><span className="v">{slot ? `${slot.left} 个` : '—'}</span></div>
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
                    <span className="k">单价 × 张数</span>
                    <span className="v">¥{active?.pricePerShot ?? 0} × {form.expectedShots || 0}</span>
                  </div>
                  <div className="kv">
                    <span className="k">费用</span>
                    <span className="v gold" style={{ fontSize: 18 }}>
                      ¥{((active?.pricePerShot ?? 0) * (Number(form.expectedShots) || 0)).toFixed(0)}
                    </span>
                  </div>
                  <div className="note mt12">提交后店家会联系你确认档期与付款，到店付款即可</div>
                </>
              )}
              <Button block className="mt12" loading={submitting} disabled={!slot || slot.left <= 0} onClick={submit}>
                {!slot || slot.left <= 0
                  ? '请选择有剩余名额的时段'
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
                    <div className="muted fs12 mt8"><CalendarClock size={12} style={{ verticalAlign: -2 }} /> {ev.date}</div>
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
