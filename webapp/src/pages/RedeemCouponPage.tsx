import { useState } from 'react'
import { Link } from 'react-router-dom'
import { ArrowLeft, Ticket, CheckCircle2, UserPlus } from 'lucide-react'
import { backendCoupons, backendMemberAuth } from '../services/backend'
import { Button, Field, Input } from '../components/ui'
import { useToast } from '../components/Toast'
import { Modal } from '../components/Modal'

export default function RedeemCouponPage() {
  const toast = useToast()

  
  const [phone, setPhone] = useState('')
  const [pin, setPin] = useState('')
  const [code, setCode] = useState('')
  const [loading, setLoading] = useState(false)
  
  // 注册 Modal
  const [regOpen, setRegOpen] = useState(false)
  const [regPhone, setRegPhone] = useState('')
  const [regName, setRegName] = useState('')
  const [regPin, setRegPin] = useState('')
  const [registering, setRegistering] = useState(false)

  const [result, setResult] = useState<{
    templateName: string
    timesAdded: number
    expiryDate: string
  } | null>(null)

  const handleRedeem = async () => {
    if (!/^1[3-9]\d{9}$/.test(phone)) {
      toast.push('请输入正确的 11 位手机号', 'err')
      return
    }
    if (!/^\d{4}$/.test(pin)) {
      toast.push('取件码是 4 位数字', 'err')
      return
    }
    if (!code.trim()) {
      toast.push('请输入兑换码', 'err')
      return
    }

    setLoading(true)
    try {
      const res = await backendCoupons.redeemByPin(phone, pin, code.trim())
      setResult({
        templateName: res.templateName,
        timesAdded: res.timesAdded,
        expiryDate: res.expiryDate,
      })
      toast.push('兑换成功！')
    } catch (e) {
      toast.push((e as Error).message, 'err')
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
      toast.push('注册成功！已自动为你填充手机号与取件码')
      setPhone(regPhone)
      setPin(regPin)
      setRegOpen(false)
    } catch (e) {
      toast.push((e as Error).message, 'err')
    } finally {
      setRegistering(false)
    }
  }

  return (
    <div className="page" style={{ maxWidth: 560 }}>
      <Link to="/" className="row fs13 mb16" style={{ gap: 6, color: 'var(--muted)' }}>
        <ArrowLeft size={14} /> 返回首页
      </Link>

      <h1 className="h1 serif row mb24" style={{ gap: 8, alignItems: 'center' }}>
        <Ticket size={24} color="#E0B060" /> 兑换码自助兑换
      </h1>

      {result ? (
        <div className="card card-pad center" style={{ padding: 32 }}>
          <CheckCircle2 size={44} className="gold" style={{ margin: '0 auto 12px' }} />
          <div className="h2 serif mb8">兑换成功</div>
          <div className="sub mb24">已成功向账号 {phone} 充入次数</div>

          <div className="kv" style={{ textAlign: 'left' }}>
            <span className="k">兑换套餐</span>
            <span className="v">{result.templateName}</span>
          </div>
          <div className="kv" style={{ textAlign: 'left' }}>
            <span className="k">到账次数</span>
            <span className="v gold"><b>+{result.timesAdded} 次</b></span>
          </div>
          <div className="kv" style={{ textAlign: 'left' }}>
            <span className="k">批次有效期</span>
            <span className="v">{result.expiryDate}</span>
          </div>

          <div className="row mt24" style={{ gap: 12, justifyContent: 'center' }}>
            <Link to="/member" className="btn btn-primary">进入会员中心查看</Link>
            <Button variant="ghost" onClick={() => { setResult(null); setCode('') }}>继续兑换</Button>
          </div>
        </div>
      ) : (
        <div className="card card-pad">
          <div className="sub mb20">凭兑换码、手机号及 4 位取件码安全兑换批次次数</div>
          
          <Field label="手机号" required hint="已注册的会员手机号">
            <Input
              value={phone}
              onChange={setPhone}
              placeholder="请输入 11 位手机号"
            />
          </Field>

          <Field label="取件码" required hint="4 位数字取件码">
            <Input
              type="password"
              maxLength={4}
              value={pin}
              onChange={setPin}
              placeholder="请输入 4 位数字取件码"
            />
          </Field>

          <Field label="兑换码" required hint="不区分大小写 (如 C8K2-M9X4-P7Q1)">
            <Input
              value={code}
              onChange={setCode}
              placeholder="请输入 12 位兑换码"
            />
          </Field>

          <Button
            className="btn-block mt24"
            disabled={loading}
            onClick={handleRedeem}
          >
            {loading ? '正在校验兑换…' : '立即校验并兑换'}
          </Button>

          <div className="row-between mt16 fs13">
            <span className="muted">还没有账号？</span>
            <button
              className="btn btn-ghost btn-sm row"
              style={{ gap: 4, color: 'var(--gold)' }}
              onClick={() => { setRegPhone(phone); setRegOpen(true) }}
            >
              <UserPlus size={14} /> 没有账号？立即注册
            </button>
          </div>
        </div>
      )}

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
}
