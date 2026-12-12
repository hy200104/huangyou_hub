import { useCallback, useEffect, useState } from 'react'
import { CheckCircle2, Gift, Info, KeyRound, LogOut, Ticket } from 'lucide-react'
import {
  backendConfig, backendMemberAuth, backendMembers,
  type BackendMemberMe, type BackendPlan,
} from '../services/backend'
import { Button, Empty, Field, Input, Skeleton, Tag } from '../components/ui'
import { Modal } from '../components/Modal'
import { useToast } from '../components/Toast'
import MemberGate from './MemberGate'
import { Turnstile } from '../components/Turnstile'

const STATUS_TEXT: Record<string, string> = {
  paid: '已支付', pending: '待支付', revoked: '已撤销', refunded: '已退款',
}

interface PayResult {
  pin: string | null
  isNewMember: boolean
  timesAdded: number
  expiryDate: string
  timesBalance: number
  payCents: number
}

/**
 * 会员充值页：
 *   未登录也能看到充值套餐 → 点充值时填手机号 → 手机号自动注册会员 + 生成随机取件码
 *   已登录则直接显示自己的卡与记录
 */
export default function MemberBackend() {
  const toast = useToast()
  const [logged, setLogged] = useState(backendMemberAuth.isMarked())
  const [couponCode, setCouponCode] = useState('')
  const [redeeming, setRedeeming] = useState(false)
  const [me, setMe] = useState<BackendMemberMe | null>(null)
  const [plans, setPlans] = useState<BackendPlan[] | null>(null)
  const [showGate, setShowGate] = useState(false)
  const [plan, setPlan] = useState<BackendPlan | null>(null)
  const [phone, setPhone] = useState('')
  const [name, setName] = useState('')
  const [paying, setPaying] = useState(false)
  const [siteKey, setSiteKey] = useState('')
  const [captcha, setCaptcha] = useState('')
  // token 一次性：失败后要重建组件才能再验证
  const [captchaNonce, setCaptchaNonce] = useState(0)
  const [result, setResult] = useState<PayResult | null>(null)
  // 真实收款：先生成订单，顾客扫码付款，店员确认到账后才开通
  const [order, setOrder] = useState<{
    orderNo: string; payCents: number; times: number; planName: string
    confirmCode: string; qrWechat: string | null; qrAlipay: string | null; payNotice: string
    phone: string
  } | null>(null)
  const [confirming, setConfirming] = useState(false)

  const loadMe = useCallback(() => {
    backendMemberAuth.me()
      .then(setMe)
      .catch(() => { backendMemberAuth.clearMark(); setLogged(false) })
  }, [])

  useEffect(() => { backendMembers.plans().then(setPlans).catch(() => setPlans([])) }, [])
  useEffect(() => {
    backendConfig.public().then((c) => setSiteKey(c.turnstileSiteKey)).catch(() => setSiteKey(''))
  }, [])
  useEffect(() => { if (logged) loadMe() }, [logged, loadMe])

  const submit = async () => {
    if (!plan) return
    if (!/^1[3-9]\d{9}$/.test(phone)) { toast.push('请输入正确的手机号', 'err'); return }
    if (siteKey && !captcha) { toast.push('请先完成人机验证', 'err'); return }
    setPaying(true)
    try {
      const r = await backendMembers.createRechargeOrder({
        phone, planId: plan.id, name, turnstileToken: captcha,
      })
      setOrder({ ...r, phone })
      setPlan(null)
      setCaptcha('')
    } catch (e) {
      toast.push((e as Error).message, 'err')
      // 校验失败时 Cloudflare 已消费掉 token，重建组件让用户重新验证
      setCaptcha('')
      setCaptchaNonce((n) => n + 1)
    } finally {
      setPaying(false)
    }
  }

  // 轮询：店员确认到账后自动切到成功页
  useEffect(() => {
    if (!order) return
    let stop = false
    const tick = async () => {
      try {
        const r = await backendMembers.rechargeOrderStatus({
          orderNo: order.orderNo, phone: order.phone,
        })
        if (stop) return
        if (r.status === 'paid') {
          setConfirming(true)
          const me2 = await backendMemberAuth.me().catch(() => null)
          setResult({
            pin: r.pin ?? null,
            isNewMember: me2 == null,
            timesAdded: r.times,
            timesBalance: me2?.timesBalance ?? r.times,
            expiryDate: '',
            payCents: r.payCents,
          })
          setOrder(null)
          setConfirming(false)
          if (logged) loadMe()
        }
      } catch { /* 忽略轮询错误 */ }
    }
    tick()
    const t = setInterval(tick, 5000)
    return () => { stop = true; clearInterval(t) }
  }, [order, logged, loadMe])

  // ---------- 待支付：显示收款码 ----------
  if (order) {
    return (
      <div className="page" style={{ maxWidth: 560 }}>
        <div className="card card-pad center" style={{ padding: 28 }}>
          <div className="h2 serif mb8">扫码付款</div>
          <div className="sub mb16">付完款后等待店家确认，页面会自动刷新</div>

          <div className="gold serif" style={{ fontSize: 40, marginBottom: 4 }}>
            ¥{(order.payCents / 100).toFixed(2)}
          </div>
          <div className="sub mb16">{order.planName} · {order.times} 次</div>

          <div className="row" style={{ gap: 16, justifyContent: 'center', flexWrap: 'wrap' }}>
            {order.qrWechat && (
              <div className="center">
                <img src={order.qrWechat} alt="微信收款码"
                  className="qr-img"
                  style={{ width: 200, height: 200, objectFit: 'contain', borderRadius: 12, background: '#fff', padding: 8 }} />
                <div className="muted fs12 mt8">微信</div>
              </div>
            )}
            {order.qrAlipay && (
              <div className="center">
                <img src={order.qrAlipay} alt="支付宝收款码"
                  className="qr-img"
                  style={{ width: 200, height: 200, objectFit: 'contain', borderRadius: 12, background: '#fff', padding: 8 }} />
                <div className="muted fs12 mt8">支付宝</div>
              </div>
            )}
          </div>

          {!order.qrWechat && !order.qrAlipay && (
            <div className="note" style={{ textAlign: 'left' }}>
              店家还没上传收款码，请联系客服 QQ 3844659171 付款。
            </div>
          )}

          <div className="note mt16" style={{ textAlign: 'left' }}>
            <div className="kv"><span className="k">订单号</span><span className="v code">{order.orderNo}</span></div>
            <div className="kv">
              <span className="k">付款备注</span>
              <span className="v gold code">{order.confirmCode}</span>
            </div>
            <div className="kv"><span className="k">手机号</span><span className="v">{order.phone}</span></div>
            <div className="fs12 mt8" style={{ opacity: .8 }}>
              付款时请在备注里填「{order.confirmCode}」，方便店家快速核对。
              {order.payNotice && <div className="mt8">{order.payNotice}</div>}
            </div>
          </div>

          <div className="row mt16" style={{ justifyContent: 'center' }}>
            <Tag tone="gold">{confirming ? '正在确认…' : '等待店家确认到账'}</Tag>
          </div>

          <div className="mt16">
            <Button variant="ghost" onClick={() => setOrder(null)}>返回充值页</Button>
          </div>
        </div>
      </div>
    )
  }

  // ---------- 充值成功 ----------
  if (result) {
    return (
      <div className="page" style={{ maxWidth: 560 }}>
        <div className="card card-pad center" style={{ padding: 32 }}>
          <CheckCircle2 size={44} className="gold" style={{ margin: '0 auto 12px' }} />
          <div className="h2 serif mb8">充值成功</div>
          <div className="sub">
            {result.isNewMember ? '已为你开通会员' : '已充值到你的会员卡'} · +{result.timesAdded} 次
          </div>

          <div className="kv mt24" style={{ textAlign: 'left' }}>
            <span className="k">支付金额</span>
            <span className="v">¥{(result.payCents / 100).toFixed(2)}</span>
          </div>
          <div className="kv" style={{ textAlign: 'left' }}>
            <span className="k">到账次数</span>
            <span className="v gold"><b>+{result.timesAdded} 次</b></span>
          </div>
          <div className="kv" style={{ textAlign: 'left' }}>
            <span className="k">当前剩余</span>
            <span className="v">{result.timesBalance} 次</span>
          </div>
          <div className="kv" style={{ textAlign: 'left' }}>
            <span className="k">有效期至</span>
            <span className="v">{result.expiryDate}</span>
          </div>

          {result.pin ? (
            <div
              className="note mt16"
              style={{ textAlign: 'left', borderColor: 'rgba(224,176,96,.5)', background: 'rgba(224,176,96,.10)' }}
            >
              <div className="row" style={{ gap: 6, marginBottom: 6 }}>
                <KeyRound size={13} /> <b>你的取件码</b>
              </div>
              <div className="gold serif" style={{ fontSize: 30, letterSpacing: 6 }}>{result.pin}</div>
              <div className="muted fs12 mt8">
                以后用「手机号 + 这个取件码」查询次数。请截图保存，忘记可到店重设。
              </div>
            </div>
          ) : (
            <div className="note mt16" style={{ textAlign: 'left' }}>
              <div className="row" style={{ gap: 6, marginBottom: 6 }}>
                <KeyRound size={13} /> <b>取件码</b>
              </div>
              <div className="muted fs12">
                取件码请用手机号向你原来的取件码查询，或到店重设。
              </div>
            </div>
          )}

          <div className="row mt24" style={{ gap: 10, justifyContent: 'center' }}>
            <Button onClick={() => { setResult(null); setLogged(true) }}>查看我的次数</Button>
            <Button variant="ghost" onClick={() => setResult(null)}>继续充值</Button>
          </div>
        </div>
      </div>
    )
  }

  // ---------- 已登录：我的卡 ----------
  if (logged && me) {
    return (
      <div className="page">
        <div className="row-between mb16">
          <h1 className="h1 serif mb0">会员登录</h1>
          <Button size="sm" variant="ghost" onClick={async () => {
            await backendMemberAuth.logout()
            setLogged(false); setMe(null)
          }}>
            <LogOut size={14} /> 退出
          </Button>
        </div>

        <div className="member-hero">
          <div className="row-between" style={{ position: 'relative', zIndex: 1 }}>
            <div className="row" style={{ gap: 16 }}>
              <div className="avatar" style={{ background: 'linear-gradient(135deg,#E0B060,#A97B2F)', width: 52, height: 52, fontSize: 18 }}>
                {me.name.slice(0, 1)}
              </div>
              <div>
                <div style={{ fontSize: 18, fontWeight: 600 }}>{me.name}</div>
                <div className="muted fs12">{me.phone}</div>
              </div>
            </div>
            <div style={{ textAlign: 'right' }}>
              <div className="muted fs12">剩余次数</div>
              <div className="member-balance">{me.timesBalance}</div>
              {me.nearestExpiry && <div className="muted fs12">最近到期 {me.nearestExpiry}</div>}
            </div>
          </div>
        </div>

        <div className="card card-pad mt24">
          <div className="h3 row" style={{ gap: 8 }}><Ticket size={16} className="gold" /> 兑换码兑换</div>
          <div className="row" style={{ gap: 10 }}>
            <div style={{ flex: 1 }}>
              <Input
                value={couponCode}
                onChange={setCouponCode}
                placeholder="请输入兑换码 (如 C8K2-M9X4-P7Q1)"
              />
            </div>
            <Button
              disabled={redeeming || !couponCode.trim()}
              onClick={async () => {
                setRedeeming(true)
                try {
                  const res = await backendMemberAuth.redeemCoupon(couponCode.trim())
                  toast.push(`兑换成功：${res.templateName}，增加 ${res.timesAdded} 次`)
                  setCouponCode('')
                  loadMe()
                } catch (e) {
                  toast.push((e as Error).message, 'err')
                } finally {
                  setRedeeming(false)
                }
              }}
            >
              {redeeming ? '兑换中…' : '立即兑换'}
            </Button>
          </div>
        </div>

        <div className="card card-pad mt16">
          <div className="h3 row" style={{ gap: 8 }}><Ticket size={16} className="gold" /> 我的次数</div>
          {me.batches.length === 0 ? <Empty text="暂无可用次数" /> : (
            <table className="tbl">
              <thead><tr><th>批次</th><th className="num">总次数</th><th className="num">剩余</th><th className="num">单次价值</th><th>有效期至</th></tr></thead>
              <tbody>
                {me.batches.map((b, i) => (
                  <tr key={b.id}>
                    <td data-label="批次">第 {i + 1} 批</td>
                    <td data-label="总次数" className="num">{b.totalTimes}</td>
                    <td data-label="剩余" className="num gold"><b>{b.remainingTimes}</b></td>
                    <td data-label="单次价值" className="num">¥{(b.unitValueCents / 100).toFixed(2)}</td>
                    <td data-label="有效期至">{b.expiryDate}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>

        <div className="card card-pad mt16">
          <div className="h3">充值记录</div>
          {me.recharges.length === 0 ? <Empty text="还没有充值记录" /> : (
            <table className="tbl">
              <thead><tr><th>单号</th><th className="num">金额</th><th className="num">次数</th><th>状态</th><th>时间</th></tr></thead>
              <tbody>
                {me.recharges.map((r) => (
                  <tr key={r.id}>
                    <td data-label="单号" className="code fs13">{r.orderNo}</td>
                    <td data-label="金额" className="num">¥{(r.payCents / 100).toFixed(2)}</td>
                    <td data-label="次数" className="num gold">+{r.totalTimes} 次</td>
                    <td data-label="状态">
                      <Tag tone={r.status === 'paid' ? 'ok' : r.status === 'revoked' ? 'coral' : 'default'}>
                        {STATUS_TEXT[r.status] ?? r.status}
                      </Tag>
                    </td>
                    <td data-label="时间">{r.createdAt.slice(0, 16).replace('T', ' ')}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>

        {plans && plans.length > 0 && (
          <div className="card card-pad mt16">
            <div className="h3 row" style={{ gap: 8 }}><Gift size={16} className="gold" /> 继续充值</div>
            <PlanGrid plans={plans} onPick={setPlan} />
          </div>
        )}

        <PayModal
          plan={plan} phone={phone} name={name} paying={paying}
          siteKey={siteKey} nonce={captchaNonce} onToken={setCaptcha}
          onPhone={setPhone} onName={setName} onClose={() => setPlan(null)} onSubmit={submit}
        />
      </div>
    )
  }

  // ---------- 未登录：公开套餐 ----------
  return (
    <div className="page">
      <div className="row-between mb16">
        <div>
          <h1 className="h1 serif mb0">会员充值</h1>
          <div className="sub">充值金额全额换算成次数，有效期 12 个月，到店核销。</div>
        </div>
        <Button size="sm" variant="ghost" onClick={() => setShowGate(true)}>
          <KeyRound size={14} /> 查询我的卡
        </Button>
      </div>

      {plans === null ? (
        <div className="grid-4">{Array.from({ length: 4 }).map((_, i) => <Skeleton key={i} h={150} r={16} />)}</div>
      ) : plans.length === 0 ? (
        <Empty text="暂无可充值套餐，请到店咨询" />
      ) : (
        <PlanGrid plans={plans} onPick={setPlan} />
      )}

      <div className="note mt24">
        <Info size={13} style={{ verticalAlign: -2, marginRight: 4 }} />
        选择套餐后填手机号即可充值。首次充值会自动开通会员，并生成 4 位取件码用于以后查询。
      </div>

      {showGate && (
        <Modal open={showGate} title="查询会员登录" onClose={() => setShowGate(false)}>
          <MemberGate
            compact
            onDone={() => { setShowGate(false); setLogged(true) }}
          />
        </Modal>
      )}

      <PayModal
        plan={plan} phone={phone} name={name} paying={paying}
        siteKey={siteKey} nonce={captchaNonce} onToken={setCaptcha}
        onPhone={setPhone} onName={setName} onClose={() => setPlan(null)} onSubmit={submit}
      />
    </div>
  )
}

function PlanGrid({ plans, onPick }: { plans: BackendPlan[]; onPick: (p: BackendPlan) => void }) {
  return (
    <div className="grid-4 mt16">
      {plans.map((p) => (
        <div
          key={p.id}
          className="card card-pad hoverable"
          style={{ cursor: 'pointer', textAlign: 'center' }}
          onClick={() => onPick(p)}
        >
          <div className="muted fs12">{p.name.split(' ')[0]}</div>
          <div className="gold serif" style={{ fontSize: 30, lineHeight: 1.2 }}>
            {p.totalTimes}<span style={{ fontSize: 14, marginLeft: 2 }}>次</span>
          </div>
          <div className="muted fs12">¥{(p.payCents / 100).toFixed(0)}</div>
          <div className="fs12 mt8" style={{ color: 'var(--gold)' }}>
            单次 ¥{(p.payCents / p.totalTimes / 100).toFixed(0)}
          </div>
        </div>
      ))}
    </div>
  )
}

function PayModal({
  plan, phone, name, paying, siteKey, nonce, onToken, onPhone, onName, onClose, onSubmit,
}: {
  plan: BackendPlan | null
  phone: string
  name: string
  paying: boolean
  siteKey: string
  nonce: number
  onToken: (t: string) => void
  onPhone: (v: string) => void
  onName: (v: string) => void
  onClose: () => void
  onSubmit: () => void
}) {
  return (
    <Modal
      open={!!plan}
      title="确认充值"
      onClose={onClose}
      footer={
        <>
          <Button variant="ghost" onClick={onClose} disabled={paying}>取消</Button>
          <Button loading={paying} onClick={onSubmit}>
            {paying ? '生成订单中…' : '生成付款订单'}
          </Button>
        </>
      }
    >
      {plan && (
        <>
          <div className="kv"><span className="k">套餐</span><span className="v">{plan.name}</span></div>
          <div className="kv"><span className="k">金额</span><span className="v gold">¥{(plan.payCents / 100).toFixed(0)}</span></div>
          <div className="kv"><span className="k">到账</span><span className="v"><b>{plan.totalTimes} 次</b>（单次 ¥{(plan.payCents / plan.totalTimes / 100).toFixed(0)}）</span></div>
          <div className="kv"><span className="k">有效期</span><span className="v">{plan.expiryMonths} 个月</span></div>

          <Field label="手机号" required hint="首次充值会自动开通会员">
            <Input value={phone} onChange={(v) => onPhone(v.replace(/\D/g, '').slice(0, 11))} placeholder="11 位手机号" />
          </Field>
          <Field label="称呼" hint="可不填，默认用手机尾号">
            <Input value={name} onChange={onName} placeholder="如 林小满" />
          </Field>

          <Turnstile key={nonce} siteKey={siteKey} onToken={onToken} />

          <div className="note mt12">
            下一步会显示店家的收款码。付款后需要店家核对到账，确认后次数才会计入你的会员卡。
          </div>
        </>
      )}
    </Modal>
  )
}
