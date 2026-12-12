import { useState } from 'react'
import { KeyRound, Phone, ShieldCheck, UserPlus } from 'lucide-react'
import { backendMemberAuth } from '../services/backend'
import { Button, Field, Input } from '../components/ui'
import { Modal } from '../components/Modal'
import { useToast } from '../components/Toast'

/**
 * 会员自助登录与注册：手机号 + 4 位取件码。
 */
export default function MemberGate({ onDone, compact }: { onDone: () => void; compact?: boolean }) {
  const toast = useToast()
  const [phone, setPhone] = useState('')
  const [pin, setPin] = useState('')
  const [err, setErr] = useState('')
  const [loading, setLoading] = useState(false)

  // 注册 Modal
  const [regOpen, setRegOpen] = useState(false)
  const [regPhone, setRegPhone] = useState('')
  const [regName, setRegName] = useState('')
  const [regPin, setRegPin] = useState('')
  const [registering, setRegistering] = useState(false)

  const submit = async () => {
    setErr('')
    if (!/^1[3-9]\d{9}$/.test(phone)) { setErr('请输入正确的 11 位手机号'); return }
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

  const handleRegister = async () => {
    if (!/^1[3-9]\d{9}$/.test(regPhone)) {
      toast.push('请输入正确的 11 位手机号', 'err')
      return
    }
    if (!/^\d{4}$/.test(regPin)) {
      toast.push('设置的取件码必须是 4 位数字', 'err')
      return
    }

    setRegistering(true)
    try {
      await backendMemberAuth.register(regPhone, regPin, regName)
      toast.push('注册成功！已为你自动登录')
      setRegOpen(false)
      onDone()
    } catch (e) {
      toast.push((e as Error).message, 'err')
    } finally {
      setRegistering(false)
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
        <div className="h2 mb0 serif">会员登录</div>
        <div className="sub">验证手机号和 4 位取件码登录会员</div>
      </div>

      {err && <div className="note danger mb16">{err}</div>}

      <Field label="手机号" required>
        <div style={{ position: 'relative' }}>
          <Phone size={15} style={{ position: 'absolute', left: 12, top: 13, opacity: 0.45 }} />
          <Input value={phone} onChange={(v) => setPhone(v.replace(/\D/g, '').slice(0, 11))} placeholder="11 位手机号" />
        </div>
      </Field>

      <Field label="4 位取件码" required hint="登录密码/取件码">
        <div style={{ position: 'relative' }}>
          <ShieldCheck size={15} style={{ position: 'absolute', left: 12, top: 13, opacity: 0.45 }} />
          <Input value={pin} onChange={(v) => setPin(v.replace(/\D/g, '').slice(0, 4))} type="password" placeholder="····" />
        </div>
      </Field>

      <Button block loading={loading} onClick={submit}>登录会员</Button>

      <div className="row-between mt20 fs13">
        <span className="muted">没有取件码或未注册？</span>
        <button
          className="btn btn-ghost btn-sm row"
          style={{ gap: 4, color: 'var(--gold)' }}
          onClick={() => { setRegPhone(phone); setRegOpen(true) }}
        >
          <UserPlus size={14} /> 立即注册
        </button>
      </div>

      {/* 注册 Modal */}
      <Modal
        open={regOpen}
        title="注册会员账号"
        onClose={() => setRegOpen(false)}
        footer={
          <>
            <Button variant="ghost" onClick={() => setRegOpen(false)}>取消</Button>
            <Button disabled={registering} onClick={handleRegister}>
              {registering ? '正在注册…' : '立即注册'}
            </Button>
          </>
        }
      >
        <Field label="手机号" required>
          <Input value={regPhone} onChange={setRegPhone} placeholder="请输入 11 位手机号" />
        </Field>
        <Field label="称呼 / CN">
          <Input value={regName} onChange={setRegName} placeholder="例如：张三 / Coser 名字" />
        </Field>
        <Field label="设置 4 位数字取件码" required hint="以后用这个取件码登录和兑换">
          <Input type="password" maxLength={4} value={regPin} onChange={setRegPin} placeholder="设置 4 位数字取件码" />
        </Field>
      </Modal>
    </div>
  )
  return compact ? form : <div className="page" style={{ maxWidth: 460 }}>{form}</div>
}
