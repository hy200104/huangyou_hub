import { useState } from 'react'
import { KeyRound, Phone, ShieldCheck } from 'lucide-react'
import { backendMemberAuth } from '../services/backend'
import { Button, Field, Input } from '../components/ui'

/**
 * 会员自助登录：手机号 + 4 位取件码。
 * 到店办卡时由店员设置取件码；忘记可到店重设。
 */
export default function MemberGate({ onDone, compact }: { onDone: () => void; compact?: boolean }) {
  const [phone, setPhone] = useState('')
  const [pin, setPin] = useState('')
  const [err, setErr] = useState('')
  const [loading, setLoading] = useState(false)

  const submit = async () => {
    setErr('')
    if (!/^1[3-9]\d{9}$/.test(phone)) { setErr('请输入正确的手机号'); return }
    if (!/^\d{4}$/.test(pin)) { setErr('取件码是 4 位数字'); return }
    setLoading(true)
    try {
      await backendMemberAuth.login(phone, pin)
      onDone()
    } catch (e) {
      setErr((e as Error).message)
    } finally {
      setLoading(false)
    }
  }

  const form = (
      <div className={compact ? '' : 'card card-pad'} style={compact ? undefined : { padding: 28 }}>
        <div className="center mb24">
          <div
            style={{
              width: 52, height: 52, borderRadius: 16, margin: '0 auto 14px',
              display: 'flex', alignItems: 'center', justifyContent: 'center',
              background: 'linear-gradient(135deg,#E0B060,#C8934A)', color: '#171310',
            }}
          >
            <KeyRound size={24} />
          </div>
          <div className="h2 mb0 serif">查询会员登录</div>
          <div className="sub">输入办卡时登记的手机号和 4 位取件码</div>
        </div>

        {err && <div className="note danger mb16">{err}</div>}

        <Field label="手机号" required>
          <div style={{ position: 'relative' }}>
            <Phone size={15} style={{ position: 'absolute', left: 12, top: 13, opacity: 0.45 }} />
            <Input value={phone} onChange={(v) => setPhone(v.replace(/\D/g, '').slice(0, 11))} placeholder="11 位手机号" />
          </div>
        </Field>

        <Field label="4 位取件码" required hint="忘了可以让店员重置">
          <div style={{ position: 'relative' }}>
            <ShieldCheck size={15} style={{ position: 'absolute', left: 12, top: 13, opacity: 0.45 }} />
            <Input value={pin} onChange={(v) => setPin(v.replace(/\D/g, '').slice(0, 4))} type="password" placeholder="····" />
          </div>
        </Field>

        <Button block loading={loading} onClick={submit}>查询</Button>

        <div className="muted fs12 mt16" style={{ textAlign: 'center' }}>
          没有取件码？到店出示手机号，店员可以为你设置
        </div>
      </div>
  )
  return compact ? form : <div className="page" style={{ maxWidth: 460 }}>{form}</div>
}
