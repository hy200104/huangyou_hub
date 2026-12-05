import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { CheckCircle2 } from 'lucide-react'
import { backendConfig, backendTrack2 } from '../services/backend'
import { addDays, ymd } from '../services/util'
import type { PhotoShootBooking } from '../types'
import PhotoPayCard from '../components/PhotoPayCard'
import { Button, Field, Input } from '../components/ui'
import { useToast } from '../components/Toast'

const SCENES: { v: PhotoShootBooking['scene']; label: string }[] = [
  { v: 'indoor', label: '棚拍' },
  { v: 'outdoor', label: '外景' },
  { v: 'both', label: '均可' },
]
// 允许的拍摄时间范围（店内营业时间），仅作提示与范围校验
const DAY_START = '09:00'
const DAY_END = '22:00'

function toMinutes(t: string): number {
  const [h, m] = t.split(':').map(Number)
  return (h || 0) * 60 + (m || 0)
}
const PHONE_RE = /^1[3-9]\d{9}$/

export default function Portrait() {
  const toast = useToast()
  const [unitCents, setUnitCents] = useState(8000)
  const [serviceName, setServiceName] = useState('正片拍摄')
  const [form, setForm] = useState({
    date: ymd(addDays(3)),
    startTime: '14:00',
    endTime: '16:00',
    theme: '',
    scene: 'indoor' as PhotoShootBooking['scene'],
    costume: '',
    contactName: '',
    phone: '',
    wechat: '',
  })
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [submitting, setSubmitting] = useState(false)
  const [done, setDone] = useState<PhotoShootBooking | null>(null)

  useEffect(() => {
    backendConfig.public()
      .then((c) => {
        setUnitCents(c.photoPriceCents ?? 8000)
        setServiceName(c.photoServiceName || '正片拍摄')
      })
      .catch(() => {})
  }, [])

  // 时长由自定义时段算出来，客人不用另外填
  const spanMinutes = toMinutes(form.endTime) - toMinutes(form.startTime)
  const hours = spanMinutes > 0 ? spanMinutes / 60 : 0
  const amount = (unitCents * hours) / 100
  const hoursLabel = hours === 0 ? '—'
    : (Number.isInteger(hours) ? `${hours}` : hours.toFixed(1))

  const validate = () => {
    const e: Record<string, string> = {}
    if (!form.theme.trim()) e.theme = '请填写角色'
    if (!form.contactName.trim()) e.contactName = '请填写 CN'
    if (!PHONE_RE.test(form.phone)) e.phone = '手机号格式不正确'
    if (!form.date) e.date = '请选择日期'
    if (!form.startTime) e.startTime = '请选择开始时间'
    if (!form.endTime) e.endTime = '请选择结束时间'
    if (form.startTime && form.endTime && spanMinutes <= 0) {
      e.endTime = '结束时间要晚于开始时间'
    } else if (spanMinutes > 0 && spanMinutes < 30) {
      e.endTime = '至少拍 30 分钟'
    } else if (spanMinutes > 12 * 60) {
      e.endTime = '单次预约最长 12 小时'
    } else if (spanMinutes > 0 &&
      (toMinutes(form.startTime) < toMinutes(DAY_START) || toMinutes(form.endTime) > toMinutes(DAY_END))) {
      e.startTime = `拍摄时间请在 ${DAY_START}–${DAY_END} 之间`
    }
    if (!form.wechat.trim()) e.wechat = '请填写 QQ'
    setErrors(e)
    return Object.keys(e).length === 0
  }

  const submit = async () => {
    if (!validate()) { toast.push('请检查表单填写', 'err'); return }
    setSubmitting(true)
    try {
      const r = await backendTrack2.createPhotoOrder({
        customerName: form.contactName, phone: form.phone, wechat: form.wechat,
        theme: form.theme, scene: form.scene, date: form.date,
        startTime: form.startTime, endTime: form.endTime,
        costume: form.costume, hours,
      })
      setDone({
        id: r.id, orderNo: r.orderNo,
        serviceName,
        userId: '', contactName: form.contactName, phone: form.phone, wechat: form.wechat,
        theme: form.theme, scene: form.scene, date: form.date,
        startTime: form.startTime, endTime: form.endTime,
        costume: form.costume, referenceUrl: '',
        amount: r.amountCents / 100, payMethod: 'online', status: 'pending',
        adminRemark: '', createdAt: new Date().toISOString(),
      })
      toast.push('预约提交成功，我们会尽快联系你')
      window.scrollTo({ top: 0, behavior: 'smooth' })
    } catch (err) {
      toast.push((err as Error).message, 'err')
    } finally {
      setSubmitting(false)
    }
  }

  if (done) {
    return (
      <div className="page" style={{ maxWidth: 620 }}>
        <div className="card card-pad center" style={{ borderColor: 'rgba(63,207,142,.35)' }}>
          <CheckCircle2 size={44} color="#3FCF8E" style={{ marginBottom: 12 }} />
          <h1 className="h1 mb8">预约提交成功</h1>
          <p className="sub mb16">我们会尽快联系你确认细节。</p>
          <div className="note gold" style={{ textAlign: 'left' }}>
            <div className="kv"><span className="k">订单号</span><span className="v code">{done.orderNo}</span></div>
            <div className="kv"><span className="k">拍摄服务</span><span className="v">{done.serviceName}</span></div>
            <div className="kv"><span className="k">角色</span><span className="v">{done.theme}</span></div>
            <div className="kv"><span className="k">场景</span><span className="v">{SCENES.find((s) => s.v === done.scene)?.label}</span></div>
            <div className="kv">
              <span className="k">时段</span>
              <span className="v">{done.date} {done.startTime}–{done.endTime}</span>
            </div>
            <div className="kv"><span className="k">金额</span><span className="v gold">¥{done.amount.toFixed(2)}</span></div>
          </div>
          {done.id && (
            <PhotoPayCard
              orderKind="photo"
              orderId={done.id}
              amountYuan={done.amount}
              phone={done.phone}
            />
          )}

          <div className="row mt16" style={{ justifyContent: 'center' }}>
            <Link to="/my-bookings" className="btn btn-ghost">查看我的预约</Link>
            <Button onClick={() => { setDone(null); setForm({ ...form, theme: '', costume: '' }) }}>
              再预约一单
            </Button>
          </div>
        </div>
      </div>
    )
  }

  return (
    <div className="page" style={{ maxWidth: 760 }}>
      <h1 className="h1 serif">正片预约</h1>
      <p className="sub mb16">选好服务、填好需求，我们安排摄影师上门/到店拍摄。</p>

      <div className="card card-pad">
        <div className="h3">拍摄时段与价格</div>
        <div className="pkg on" style={{ padding: 16, textAlign: 'left' }}>
          <div className="row-between">
            <b>{serviceName}</b>
            <span className="gold">¥{(unitCents / 100).toFixed(0)} / 小时</span>
          </div>
          <div className="form-2col mt12">
            <Field label="拍摄日期" required error={errors.date}>
              <input className="input" type="date" min={ymd(new Date())} value={form.date}
                onChange={(e) => setForm({ ...form, date: e.target.value })} />
            </Field>
            <Field label="合计">
              <div className="gold" style={{ fontSize: 22, fontWeight: 600, paddingTop: 6 }}>
                ¥{amount.toFixed(0)}
              </div>
            </Field>
            <Field label="开始时间" required error={errors.startTime}>
              <input className="input" type="time" step={1800} value={form.startTime}
                onChange={(e) => setForm({ ...form, startTime: e.target.value })} />
            </Field>
            <Field label="结束时间" required error={errors.endTime}>
              <input className="input" type="time" step={1800} value={form.endTime}
                onChange={(e) => setForm({ ...form, endTime: e.target.value })} />
            </Field>
          </div>
          <div className="muted fs12 mt8">
            {form.startTime}–{form.endTime} · 共 {hoursLabel} 小时 ·
            价格 = ¥{(unitCents / 100).toFixed(0)} × {hoursLabel} 小时 · 含妆造与后期
          </div>
        </div>
      </div>

      <div className="card card-pad mt16">
        <div className="h3">拍摄需求</div>
        <div className="form-2col" >
          <Field label="角色" required error={errors.theme}>
            <Input value={form.theme} error={!!errors.theme}
              onChange={(v) => setForm({ ...form, theme: v })} placeholder="如：明日香 / 刻晴 / 原创角色" />
          </Field>
          <Field label="场景">
            <select className="input" value={form.scene}
              onChange={(e) => setForm({ ...form, scene: e.target.value as PhotoShootBooking['scene'] })}>
              {SCENES.map((s) => <option key={s.v} value={s.v}>{s.label}</option>)}
            </select>
          </Field>
          <Field label="服装">
            <Input value={form.costume} onChange={(v) => setForm({ ...form, costume: v })} placeholder="如：自备 / 需要租借" />
          </Field>
        </div>
      </div>

      <div className="card card-pad mt16">
        <div className="h3">联系方式</div>
        <div className="form-2col" >
          <Field label="CN" required error={errors.contactName} hint="你的称呼 / 圈名">
            <Input value={form.contactName} error={!!errors.contactName}
              onChange={(v) => setForm({ ...form, contactName: v })} placeholder="" />
          </Field>
          <Field label="手机号" required error={errors.phone}>
            <Input value={form.phone} error={!!errors.phone} maxLength={11}
              onChange={(v) => setForm({ ...form, phone: v })} placeholder="11 位手机号" />
          </Field>
          <Field label="QQ" required error={errors.wechat}>
            <Input value={form.wechat} error={!!errors.wechat}
              onChange={(v) => setForm({ ...form, wechat: v })} placeholder="" />
          </Field>
        </div>
        <Button block loading={submitting} onClick={submit}>提交预约</Button>
      </div>
    </div>
  )
}
