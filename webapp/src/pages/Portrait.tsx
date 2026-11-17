import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { CheckCircle2, Info } from 'lucide-react'
import { backendConfig, backendTrack2 } from '../services/backend'
import { addDays, ymd } from '../services/util'
import type { PhotoShootBooking } from '../types'
import PhotoPayCard from '../components/PhotoPayCard'
import { Button, Field, Input } from '../components/ui'
import { useToast } from '../components/Toast'

const PERIODS: { v: PhotoShootBooking['period']; label: string; hint: string }[] = [
  { v: 'morning', label: '上午', hint: '9:00 – 12:00' },
  { v: 'afternoon', label: '下午', hint: '13:00 – 17:00' },
  { v: 'evening', label: '晚上', hint: '18:00 – 21:00' },
]
const SCENES: { v: PhotoShootBooking['scene']; label: string }[] = [
  { v: 'indoor', label: '内景' },
  { v: 'outdoor', label: '外景' },
  { v: 'both', label: '均可' },
]
const PHONE_RE = /^1[3-9]\d{9}$/

export default function Portrait() {
  const toast = useToast()
  const [unitCents, setUnitCents] = useState(8000)
  const [serviceName, setServiceName] = useState('正片拍摄')
  const [form, setForm] = useState({
    date: ymd(addDays(3)),
    period: 'afternoon' as PhotoShootBooking['period'],
    theme: '',
    scene: 'indoor' as PhotoShootBooking['scene'],
    costume: '',
    hours: '2',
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

  const hours = Number(form.hours) || 0
  const amount = (unitCents * hours) / 100

  const validate = () => {
    const e: Record<string, string> = {}
    if (!form.theme.trim()) e.theme = '请填写拍摄主题'
    if (!form.contactName.trim()) e.contactName = '请填写 CN'
    if (!PHONE_RE.test(form.phone)) e.phone = '手机号格式不正确'
    if (!form.date) e.date = '请选择日期'
    if (!(hours >= 1 && hours <= 12)) e.hours = '时长需在 1–12 小时之间'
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
        theme: form.theme, scene: form.scene, date: form.date, period: form.period,
        costume: form.costume, hours,
      })
      setDone({
        id: r.id, orderNo: r.orderNo,
        serviceName,
        userId: '', contactName: form.contactName, phone: form.phone, wechat: form.wechat,
        theme: form.theme, scene: form.scene, date: form.date, period: form.period,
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
            <div className="kv"><span className="k">主题</span><span className="v">{done.theme}</span></div>
            <div className="kv"><span className="k">场景</span><span className="v">{SCENES.find((s) => s.v === done.scene)?.label}</span></div>
            <div className="kv"><span className="k">日期</span><span className="v">{done.date} · {PERIODS.find((p) => p.v === done.period)?.label}</span></div>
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
            <Link to="/lookup" className="btn btn-ghost">查询订单</Link>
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
        <div className="h3">拍摄时长与价格</div>
        <div className="pkg on" style={{ padding: 16, textAlign: 'left' }}>
          <div className="row-between">
            <b>{serviceName}</b>
            <span className="gold">¥{(unitCents / 100).toFixed(0)} / 小时</span>
          </div>
          <div className="form-2col mt12">
            <Field label="拍摄时长（小时）" required error={errors.hours}>
              <Input type="number" min={1} value={form.hours} error={!!errors.hours}
                onChange={(v) => setForm({ ...form, hours: v })} />
            </Field>
            <Field label="合计">
              <div className="gold" style={{ fontSize: 22, fontWeight: 600, paddingTop: 6 }}>
                ¥{amount.toFixed(0)}
              </div>
            </Field>
          </div>
          <div className="muted fs12 mt8">价格 = 单价 ¥{(unitCents / 100).toFixed(0)} × {hours} 小时 · 含妆造与后期</div>
        </div>
      </div>

      <div className="card card-pad mt16">
        <div className="h3">拍摄需求</div>
        <div className="form-2col" >
          <Field label="拍摄主题" required error={errors.theme}>
            <Input value={form.theme} error={!!errors.theme}
              onChange={(v) => setForm({ ...form, theme: v })} placeholder="如：秋日胶片 / 国风" />
          </Field>
          <Field label="场景">
            <select className="input" value={form.scene}
              onChange={(e) => setForm({ ...form, scene: e.target.value as PhotoShootBooking['scene'] })}>
              {SCENES.map((s) => <option key={s.v} value={s.v}>{s.label}</option>)}
            </select>
          </Field>
          <Field label="期望日期" required error={errors.date}>
            <input className="input" type="date" value={form.date}
              onChange={(e) => setForm({ ...form, date: e.target.value })} />
          </Field>
          <Field label="时段">
            <select className="input" value={form.period}
              onChange={(e) => setForm({ ...form, period: e.target.value as PhotoShootBooking['period'] })}>
              {PERIODS.map((p) => <option key={p.v} value={p.v}>{p.label}（{p.hint}）</option>)}
            </select>
          </Field>
          <Field label="服装 / 角色">
            <Input value={form.costume} onChange={(v) => setForm({ ...form, costume: v })} placeholder="如：风衣 / 自备" />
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
        <div className="note mt12">
          <Info size={13} style={{ verticalAlign: -2, marginRight: 4 }} />
          提交后我们会安排摄影师并联系你确认。价格以所选服务为准。
        </div>
      </div>
    </div>
  )
}
