import { useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { Lock, User } from 'lucide-react'
import { backendAuth } from '../../services/backend'
import { Button, Field, Input } from '../../components/ui'

export default function AdminLogin() {
  const nav = useNavigate()
  const [sp] = useSearchParams()
  const [loginName, setLoginName] = useState('')
  const [password, setPassword] = useState('')
  const [password2, setPassword2] = useState('')
  const [setup, setSetup] = useState(false)
  const [err, setErr] = useState('')
  const [loading, setLoading] = useState(false)

  const submit = async () => {
    setErr('')
    if (!loginName.trim()) { setErr('请输入登录账号'); return }
    if (!password) { setErr('请输入密码'); return }
    setLoading(true)
    try {
      await backendAuth.login(loginName, password, setup ? password2 : '')
      nav(sp.get('next') || '/admin', { replace: true })
    } catch (e) {
      const msg = (e as Error).message
      // 首次登录：让用户再输一次密码
      if (msg.includes('首次登录')) { setSetup(true); setErr('首次登录，请设置密码（至少 6 位）并再输入一次') }
      else setErr(msg)
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className="login-wrap">
      <div className="login-card">
        <div className="center mb16">
          <div
            style={{
              width: 46, height: 46, borderRadius: 14, margin: '0 auto 12px',
              display: 'flex', alignItems: 'center', justifyContent: 'center',
              background: 'linear-gradient(135deg,#E0B060,#C8934A)', color: '#171310',
            }}
          >
            <img src="/brand/mark-gold.png" alt="" width={26} height={26} style={{ display: 'block' }} />
          </div>
          <div className="h2 mb0 serif">管理后台</div>
          <div className="sub">尘光映画摄影工作室</div>
        </div>

        {err && <div className="note danger mb16">{err}</div>}

        <Field label="登录账号" required>
          <div style={{ position: 'relative' }}>
            <User size={15} style={{ position: 'absolute', left: 12, top: 13, opacity: .5 }} />
            <Input
              value={loginName}
              onChange={(v) => setLoginName(v.replace(/[０-９Ａ-Ｚａ-ｚ]/g, (c) => String.fromCharCode(c.charCodeAt(0) - 0xFEE0)).replace(/\s/g, ''))}
              placeholder=""
            />
          </div>
        </Field>

        <Field label="密码" required>
          <div style={{ position: 'relative' }}>
            <Lock size={15} style={{ position: 'absolute', left: 12, top: 13, opacity: .5 }} />
            <Input value={password} onChange={setPassword} type="password" placeholder="" />
          </div>
        </Field>

        {setup && (
          <Field label="确认密码" required>
            <div style={{ position: 'relative' }}>
              <Lock size={15} style={{ position: 'absolute', left: 12, top: 13, opacity: .5 }} />
              <Input value={password2} onChange={setPassword2} type="password" placeholder="再输入一次" />
            </div>
          </Field>
        )}

        <Button block loading={loading} onClick={submit}>{setup ? '设置密码并登录' : '登录'}</Button>
          <div className="center mt16">
            <Link to="/" className="btn btn-ghost btn-sm">返回主页</Link>
          </div>
        <div className="center mt12 muted fs12">
        使用门店管理员密码登录
        </div>
      </div>
    </div>
  )
}
