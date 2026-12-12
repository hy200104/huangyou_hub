import { useEffect, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import {
  ArrowLeft, CalendarCheck2, CheckCircle2, CreditCard, Info, Wallet,
} from 'lucide-react'
import { SLOT_HOURS, SLOT_HOURS_SPAN, slotEndLabel, slotLabel } from '../services/util'
import { backendBooking, backendStudios, backendMemberAuth } from '../services/backend'
import { Modal } from '../components/Modal'
import { addDays, pad, ymd } from '../services/util'
import type { Studio, StudioBooking as TBooking } from '../types'
import { Button, Field, Input, Tag, Textarea } from '../components/ui'
import { useToast } from '../components/Toast'

const DAYS = Array.from({ length: 30 }, (_, i) => addDays(i))
const WEEK = ['日', '一', '二', '三', '四', '五', '六']
const PHONE_RE = /^1[3-9]\d{9}$/

export default function StudioBookingPage() {
  const { id } = useParams()
  const nav = useNavigate()
  const toast = useToast()

  const [studio, setStudio] = useState<Studio | null>(null)
  const [date, setDate] = useState(ymd(addDays(1)))
  const [taken, setTaken] = useState<string[]>([])
  const [member, setMember] = useState<{ isMember: boolean; timesBalance: number; name?: string }>({ isMember: false, timesBalance: 0 })
  const [selected, setSelected] = useState<string[]>([])
  const [form, setForm] = useState({
    contactName: '', phone: '', people: '2', purpose: '', remark: '',
  })
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [payMethod, setPayMethod] = useState<'online' | 'times_card'>('online')
  const [submitting, setSubmitting] = useState(false)
  const [done, setDone] = useState<TBooking | null>(null)

  // 取件码弹窗状态（仅在输入注册过的手机号且未登录时弹出）
  const [showPinModal, setShowPinModal] = useState(false)
  const [verifyPin, setVerifyPin] = useState('')
  const [verifyingPin, setVerifyingPin] = useState(false)

  useEffect(() => {
    if (!id) return
    backendStudios.list()
      .then((list) => {
        const x = list.find((v) => v.id === id)
        if (!x) { setStudio(null); return }
        setStudio({
          id: x.id,
          name: x.name,
          coverFrom: x.coverFrom ?? '#2A2F3A',
          coverTo: x.coverTo ?? '#12151C',
          area: x.areaSqm ?? 100,
          styles: x.styles && x.styles.length > 0 ? x.styles : ['影棚'],
          capacity: x.capacity,
          pricePerHour: Math.round((x.pricePerHourCents ?? 0) / 100),
          description: x.description ?? '',
          online: true,
        })
      })
      .catch(() => setStudio(null))
  }, [id])

  useEffect(() => {
    if (!id) return
    setSelected([])
    backendBooking.busy(id, date).then((busy) => {
      const slots: string[] = []
      busy.forEach((b) => {
        const h1 = Number(b.start.slice(0, 2))
        const h2 = Number(b.end.slice(0, 2))
        for (let h = h1; h < h2; h++) slots.push(slotLabel(h))
      })
      setTaken(slots)
    }).catch(() => setTaken([]))
  }, [id, date])

  // 手机号校验与登录状态验证
  useEffect(() => {
    const phone = form.phone
    if (!PHONE_RE.test(phone)) {
      setMember({ isMember: false, timesBalance: 0 })
      setShowPinModal(false)
      return
    }
    const t = setTimeout(async () => {
      try {
        const res = await backendBooking.memberByPhone(phone)
        setMember(res)
        // 手机号已注册
        if (res.isMember) {
          // 检查当前浏览器会话是否已登录该账号
          const me = await backendMemberAuth.me().catch(() => null)
          if (!me || me.phone !== phone) {
            // 未登录该账号，弹出取件码校验 Modal
            setShowPinModal(true)
          } else {
            setShowPinModal(false)
          }
        } else {
          // 手机号未注册，不弹出取件码框，直接提示首次预约自动开通
          setShowPinModal(false)
        }
      } catch {
        setMember({ isMember: false, timesBalance: 0 })
        setShowPinModal(false)
      }
    }, 400)
    return () => clearTimeout(t)
  }, [form.phone])

  const units = selected.length
  const hours = units * SLOT_HOURS_SPAN
  const amount = studio ? units * studio.pricePerHour : 0




  const toggleSlot = (h: number) => {
    const label = slotLabel(h)
    if (taken.includes(label)) return
    setSelected((prev) =>
      prev.includes(label) ? prev.filter((x) => x !== label) : [...prev, label].sort(),
    )
  }

  const validate = () => {
    const e: Record<string, string> = {}
    if (selected.length === 0) e.slots = '请至少选择一个时段'
    if (!form.contactName.trim()) e.contactName = '请填写联系人'
    if (!PHONE_RE.test(form.phone)) e.phone = '手机号格式不正确'
    if (!Number(form.people) || Number(form.people) < 1) e.people = '拍摄人数至少 1 人'
    if (!form.purpose.trim()) e.purpose = '请简单描述用途'
    if (studio && Number(form.people) > studio.capacity) {
      e.people = `该棚最多容纳 ${studio.capacity} 人`
    }
    if (payMethod === 'times_card') {
      if (!member.isMember) {
        e.pay = '该手机号还不是会员，请先开卡或改用在线支付'
      } else if (member.timesBalance < units) {
        e.pay = `会员卡剩余 ${member.timesBalance} 次，不够本次 ${units} 档`
      }
    }
    setErrors(e)
    return Object.keys(e).length === 0
  }

  useEffect(() => {
    const phone = form.phone
    if (!/^1[3-9]\d{9}$/.test(phone)) { setMember({ isMember: false, timesBalance: 0 }); return }
    const t = setTimeout(() => {
      backendBooking.memberByPhone(phone).then(setMember).catch(() => setMember({ isMember: false, timesBalance: 0 }))
    }, 400)
    return () => clearTimeout(t)
  }, [form.phone])

  const submit = async () => {
    if (!studio || !validate()) {
      toast.push('请检查表单填写', 'err')
      return
    }
    setSubmitting(true)
    try {
      {
        const startSlot = [...selected].sort()[0]
        // 两种支付方式都是全款单，不再有定金
        const mode: 'full' | 'deposit_balance' = 'full'
        const r = await backendBooking.create({
          studioId: studio.id,
          date, start: startSlot, hours: units * SLOT_HOURS_SPAN,
          customerName: form.contactName, phone: form.phone,
          mode,
          deposit: 0,
          payMethod,
        })
        setDone({
          id: r.id, orderNo: r.orderNo, studioId: studio.id, studioName: studio.name,
          userId: '', contactName: form.contactName, phone: form.phone,
          date, slots: selected, hours: units * SLOT_HOURS_SPAN, people: Number(form.people),
          purpose: form.purpose, remark: form.remark,
          amount: r.amountCents / 100, payMethod,
          balanceUsed: 0, cashPaid: r.amountCents / 100,
          status: 'pending', adminRemark: '', createdAt: new Date().toISOString(),
        })
        toast.push('预约成功')
        window.scrollTo({ top: 0, behavior: 'smooth' })
      }
      toast.push('预约提交成功，等待商家确认')
      window.scrollTo({ top: 0, behavior: 'smooth' })
    } catch (err) {
      toast.push((err as Error).message, 'err')
    } finally {
      setSubmitting(false)
    }
  }

  if (!studio) {
    return (
      <div className="page">
        <div className="sk" style={{ height: 320 }} />
      </div>
    )
  }

  // ---------- 成功页 ----------
  if (done) {
    return (
      <div className="page" style={{ maxWidth: 720 }}>
        <div className="card card-pad center" style={{ borderColor: 'rgba(63,207,142,.35)' }}>
          <CheckCircle2 size={46} color="#3FCF8E" style={{ marginBottom: 12 }} />
          <h1 className="h1" style={{ marginBottom: 6 }}>预约提交成功</h1>
          <p className="sub mb16">我们已经收到你的预约，商家确认后会短信通知你。</p>
          <div className="note gold" style={{ textAlign: 'left', maxWidth: 520, margin: '0 auto 20px' }}>
            <div className="kv"><span className="k">订单号</span><span className="v code">{done.orderNo}</span></div>
            <div className="kv"><span className="k">影棚</span><span className="v">{done.studioName}</span></div>
            <div className="kv"><span className="k">日期</span><span className="v">{done.date}</span></div>
            <div className="kv"><span className="k">时段</span><span className="v">{done.slots[0]} — {endSlot(done.slots)}（{done.hours} 小时）</span></div>
            <div className="kv"><span className="k">金额</span><span className="v gold">¥{done.amount.toFixed(2)}</span></div>
            <div className="kv">
              <span className="k">支付方式</span>
              <span className="v">{done.payMethod === 'times_card' ? '会员卡（扣次数）' : '在线支付'}</span>
            </div>
            <div className="kv"><span className="k">状态</span><span className="v"><Tag tone="gold">待确认</Tag></span></div>
          </div>
          <div className="row" style={{ justifyContent: 'center' }}>
            {/* 用链接而不是按钮：即使 JS 状态异常也能跳转 */}
            <Link to="/my-bookings" className="btn btn-primary">查看我的预约</Link>
            <Link to="/studio" className="btn btn-ghost">继续预约</Link>
          </div>
        </div>
      </div>
    )
  }

  return (
    <div className="page">
      <button className="btn btn-ghost btn-sm mb16" onClick={() => nav(-1)}>
        <ArrowLeft size={14} /> 返回
      </button>

      <div className="layout-main-side">
        <div>
          <div className="card" style={{ overflow: 'hidden', marginBottom: 16 }}>
            <div className="cover" style={{ height: 150, background: `linear-gradient(135deg, ${studio.coverFrom}, ${studio.coverTo})` }}>
              <div className="cover-txt">
                <div className="cover-title">{studio.name}</div>
                <div className="cover-sub">{studio.styles.join(' · ')} · {studio.area} ㎡ · 可容纳 {studio.capacity} 人</div>
              </div>
            </div>
            <div className="card-body">
              <p className="sub" style={{ margin: 0 }}>{studio.description}</p>
            </div>
          </div>

          {/* 日期 */}
          <div className="card card-pad mb16">
            <div className="h3 row mb8" style={{ gap: 8 }}>
              <CalendarCheck2 size={16} /> 选择日期
              <span className="muted fs12 show-sm">（左右滑动查看 30 天）</span>
            </div>
            <div className="days">
              {DAYS.map((d) => {
                const v = ymd(d)
                return (
                  <div key={v} className={`day${v === date ? ' on' : ''}`} onClick={() => setDate(v)}>
                    <div className="d1">周{WEEK[d.getDay()]}</div>
                    <div className="d2">{pad(d.getDate())}</div>
                    <div className="d1">{d.getMonth() + 1}月</div>
                  </div>
                )
              })}
            </div>
          </div>

          {/* 时段 */}
          <div className="card card-pad mb16">
            <div className="row-between mb8">
              <div className="h3 row" style={{ gap: 8, margin: 0 }}>
                <Info size={16} /> 选择时段
                <span className="muted fs12">
                  （09:00 — 22:00，可多选<span className="show-sm">，左右滑动查看全部</span>）
                </span>
              </div>
              <span className="muted fs12">已选 {units} 档 · {hours} 小时</span>
            </div>
            {errors.slots && <div className="err-msg mb8">{errors.slots}</div>}
            <div className="slots">
              {SLOT_HOURS.map((h) => {
                const label = slotLabel(h)
                const isTaken = taken.includes(label)
                const on = selected.includes(label)
                return (
                  <div
                    key={h}
                    className={`slot${isTaken ? ' taken' : ''}${on ? ' on' : ''}`}
                    onClick={() => toggleSlot(h)}
                  >
                    {label}–{slotEndLabel(h)}
                    <span className="slot-note">
                      {isTaken ? '已被占用' : on ? '已选择' : `${studio.pricePerHour} 元/档`}
                    </span>
                  </div>
                )
              })}
            </div>
          </div>

          {/* 表单 */}
          <div className="card card-pad">
            <div className="h3">填写预约信息</div>
            <div className="form-2col" >
              <Field label="CN" required error={errors.contactName} hint="你的称呼 / 圈名">
                <Input value={form.contactName} error={!!errors.contactName}
                  onChange={(v) => setForm({ ...form, contactName: v })} placeholder="怎么称呼你" />
              </Field>
              <Field label="手机号" required error={errors.phone} hint="用于接收确认通知">
                <Input value={form.phone} error={!!errors.phone}
                  onChange={(v) => setForm({ ...form, phone: v })} placeholder="11 位手机号" maxLength={11} />
              </Field>
              <Field label="用途说明" required error={errors.purpose}>
                <Input value={form.purpose} error={!!errors.purpose}
                  onChange={(v) => setForm({ ...form, purpose: v })} placeholder="如：个人写真 / 产品拍摄" />
              </Field>
              <Field label="拍摄人数" required error={errors.people}>
                <Input value={form.people} type="number" min={1} error={!!errors.people}
                  onChange={(v) => setForm({ ...form, people: v })} />
              </Field>
            </div>
            {member.isMember && (
              <div className="note" style={{ borderColor: 'rgba(224,176,96,.45)' }}>
                你是会员（{member.name}），当前剩余 <b className="gold">{member.timesBalance}</b> 次，
                到店核销时可选「用次数」或「付现金」，二选一。
              </div>
            )}

            <Field label="备注">
              <Textarea value={form.remark} maxLength={200}
                onChange={(v) => setForm({ ...form, remark: v })}
                placeholder="灯光、道具、到场时间等特殊要求" />
            </Field>
          </div>
        </div>

        {/* 右侧费用 */}
        <div style={{ position: 'sticky', top: 86 }}>
          <div className="card card-pad">
            <div className="h3">费用明细</div>
            <div className="kv"><span className="k">单价</span><span className="v">¥{studio.pricePerHour} / 小时</span></div>
            <div className="kv"><span className="k">时长</span><span className="v">{units} 档 · {hours} 小时</span></div>
            <div className="kv"><span className="k">日期</span><span className="v">{date || '—'}</span></div>
            <div className="kv">
              <span className="k">合计</span>
              <span className="v gold" style={{ fontSize: 20, fontWeight: 600 }}>¥{amount.toFixed(2)}</span>
            </div>

            <div className="h3 mt16">支付方式</div>
            <div className="col" style={{ gap: 8 }}>
              <label
                className={`pkg${payMethod === 'online' ? ' on' : ''}`}
                style={{ padding: 14, textAlign: 'left', display: 'flex', gap: 10, alignItems: 'center' }}
              >
                <input type="radio" checked={payMethod === 'online'} onChange={() => setPayMethod('online')} />
                <CreditCard size={16} />
                <span>1. 在线支付</span>
                <span className="spacer" />
                <span className="muted fs12">¥{amount.toFixed(2)}</span>
              </label>

              <label
                className={`pkg${payMethod === 'times_card' ? ' on' : ''}`}
                style={{
                  padding: 14, textAlign: 'left', display: 'flex', gap: 10, alignItems: 'center',
                  opacity: member.isMember ? 1 : 0.55,
                }}
              >
                <input type="radio" disabled={!member.isMember} checked={payMethod === 'times_card'}
                  onChange={() => setPayMethod('times_card')} />
                <Wallet size={16} />
                <span>2. 会员卡</span>
                <span className="spacer" />
                <span className="muted fs12">
                  {member.isMember
                    ? `可用 ${member.timesBalance} 次 · 本次扣 ${units} 次`
                    : '需先开卡'}
                </span>
              </label>

              {!member.isMember && (
                <div className="hint" style={{ paddingLeft: 4 }}>
                  还不是会员？先到「会员充值」开卡，再用会员卡扣次数。
                </div>
              )}
              {member.isMember && payMethod === 'times_card' && member.timesBalance < units && (
                <div className="err-msg" style={{ paddingLeft: 4 }}>
                  剩余 {member.timesBalance} 次不够本次 {units} 档，请减少档位或改用在线支付
                </div>
              )}
            </div>

            {errors.pay && <div className="err-msg mt8">{errors.pay}</div>}

            <div className="kv mt12">
              <span className="k">{payMethod === 'times_card' ? '扣次数' : '应付'}</span>
              <span className="v gold" style={{ fontSize: 20, fontWeight: 600 }}>
                {payMethod === 'times_card' ? `${units} 次` : `¥${amount.toFixed(2)}`}
              </span>
            </div>

            <Button block loading={submitting} disabled={hours === 0} onClick={submit}>
              {hours === 0 ? '请先选择时段' : '提交预约'}
            </Button>
            <div className="center mt8">
              <Link to="/member" className="btn-link fs12">余额不足？去充值 →</Link>
            </div>
          </div>
        </div>
      </div>

      {/* 验证取件码 Modal：仅在手机号已注册但未登录时弹出 */}
      {showPinModal && (
        <Modal
          open={showPinModal}
          title="验证取件码"
          onClose={() => setShowPinModal(false)}
          footer={
            <>
              <Button variant="ghost" onClick={() => setShowPinModal(false)}>取消</Button>
              <Button
                disabled={verifyingPin || !verifyPin.trim()}
                onClick={async () => {
                  setVerifyingPin(true)
                  try {
                    await backendMemberAuth.login(form.phone, verifyPin.trim())
                    toast.push('身份验证成功，已自动关联你的会员卡！')
                    setShowPinModal(false)
                    setVerifyPin('')
                    const res = await backendBooking.memberByPhone(form.phone).catch(() => ({ isMember: false, timesBalance: 0 }))
                    setMember(res)
                  } catch (e) {
                    toast.push((e as Error).message, 'err')
                  } finally {
                    setVerifyingPin(false)
                  }
                }}
              >
                {verifyingPin ? '正在验证…' : '确认验证'}
              </Button>
            </>
          }
        >
          <div className="sub mb16">系统识别到手机号 <b>{form.phone}</b> 已注册会员。请输入 4 位数字取件码完成验证以使用会员权益：</div>
          <Field label="4 位数字取件码" required>
            <Input
              type="password"
              maxLength={4}
              value={verifyPin}
              onChange={setVerifyPin}
              placeholder="请输入 4 位数字取件码"
            />
          </Field>
        </Modal>
      )}
    </div>
  )
}

function endSlot(slots: string[]) {
  const last = slots[slots.length - 1]
  const h = Number(last.slice(0, 2)) + 1
  return `${String(h).padStart(2, '0')}:00`
}
