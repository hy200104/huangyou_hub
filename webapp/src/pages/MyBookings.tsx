import { useCallback, useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { Aperture, Camera, CalendarClock, KeyRound, Search, Wallet } from 'lucide-react'
import { backendOps } from '../services/backend'
import { Button, Empty, Field, Input, StatusTag } from '../components/ui'
import { useToast } from '../components/Toast'

type Data = Awaited<ReturnType<typeof backendOps.myOrders>>

const TABS = [
  { key: 'studio', label: '影棚预约', icon: Aperture },
  { key: 'photo', label: '正片', icon: Camera },
  { key: 'event', label: '场照', icon: CalendarClock },
  { key: 'recharge', label: '充值记录', icon: Wallet },
] as const

const PHONE_RE = /^1[3-9]\d{9}$/
const MARK = 'pickup_phone'

/**
 * 我的预约 / 订单（合并了原来的「查询订单」）
 *
 * 统一用「手机号 + 取件码」进入，不再用订单号查询。
 * 一个手机号下的影棚预约、正片、场照、充值记录一次全出来。
 */
export default function MyBookings() {
  const toast = useToast()
  const [phone, setPhone] = useState(() => { try { return localStorage.getItem(MARK) ?? '' } catch { return '' } })
  const [pin, setPin] = useState('')
  const [tab, setTab] = useState<'studio' | 'photo' | 'event' | 'recharge'>('studio')
  const [data, setData] = useState<Data | null>(null)
  const [busy, setBusy] = useState(false)

  const submit = useCallback(async (p = phone, c = pin) => {
    if (!PHONE_RE.test(p)) { toast.push('请填写正确的手机号', 'err'); return }
    if (!/^\d{4}$/.test(c)) { toast.push('取件码是 4 位数字', 'err'); return }
    setBusy(true)
    try {
      const d = await backendOps.myOrders(p, c)
      setData(d)
      try { localStorage.setItem(MARK, p) } catch { /* ignore */ }
    } catch (e) {
      setData(null)
      toast.push((e as Error).message, 'err')
    } finally {
      setBusy(false)
    }
  }, [phone, pin, toast])

  // 记住手机号时直接带出上次的查询（仍要求重新输码，不存码）
  useEffect(() => { setPin('') }, [])

  if (!data) {
    return (
      <div className="page" style={{ maxWidth: 520 }}>
        <h1 className="h1 serif">我的预约 / 订单</h1>
        <p className="sub mb16">输入手机号和取件码，就能看到你的全部预约与订单。</p>
        <div className="card card-pad">
          <Field label="手机号" required>
            <Input value={phone} maxLength={11} onChange={setPhone} placeholder="11 位手机号" />
          </Field>
          <Field label="取件码" required hint="下单后系统会给你一个 4 位取件码，短信/凭证页都有">
            <Input value={pin} maxLength={4} onChange={setPin} placeholder="4 位数字" />
          </Field>
          <Button block loading={busy} onClick={() => submit()}>
            <Search size={14} /> 查看我的预约
          </Button>
          <div className="note mt12">
            <KeyRound size={13} style={{ verticalAlign: -2, marginRight: 4 }} />
            取件码找不到？联系门店报手机号即可查询。
          </div>
        </div>
      </div>
    )
  }

  const counts = {
    studio: data.bookings.length,
    photo: data.photoOrders.length,
    event: data.eventOrders.length,
    recharge: data.recharges.length,
  }

  const list = {
    studio: data.bookings.map((b) => ({
      id: b.id, no: b.orderNo, title: b.title,
      when: (b.startAt ?? '').replace('T', ' ').slice(0, 16),
      amount: b.amountCents, status: b.status,
      extra: b.depositPaidCents > 0 ? `已付定金 ¥${(b.depositPaidCents / 100).toFixed(0)}` : '',
    })),
    photo: data.photoOrders.map((o) => ({
      id: o.id, no: o.orderNo, title: o.title,
      when: `${o.date} ${o.startTime}-${o.endTime}`,
      amount: o.amountCents, status: o.status,
      extra: o.paidAt ? '已收款' : (o.paidNotifiedAt ? '已通知店家' : '待收款'),
    })),
    event: data.eventOrders.map((o) => ({
      id: o.id, no: o.orderNo, title: o.title,
      when: `${o.date} ${o.slotTime}`,
      amount: o.amountCents, status: o.status,
      extra: o.isMutual ? '互勉' : (o.paidAt ? '已收款' : (o.paidNotifiedAt ? '已通知店家' : '待收款')),
    })),
    recharge: data.recharges.map((r) => ({
      id: r.id, no: r.orderNo, title: r.title,
      when: r.createdAt.slice(0, 16),
      amount: r.amountCents, status: r.status,
      extra: '',
    })),
  }[tab]

  return (
    <div className="page">
      <div className="row-between mb16" style={{ flexWrap: 'wrap', gap: 10 }}>
        <div>
          <h1 className="h1 serif" style={{ margin: 0 }}>我的预约 / 订单</h1>
          <div className="muted fs13 mt8">
            {data.member.name} · {data.member.phone}
            {data.member.timesBalance > 0 && <> · 次卡剩余 <b className="gold">{data.member.timesBalance}</b> 次</>}
          </div>
        </div>
        <div className="row" style={{ gap: 8 }}>
          <Link to="/studio" className="btn btn-sm btn-ghost">去预约</Link>
          <Button size="sm" variant="ghost" onClick={() => { setData(null); setPin('') }}>换个号码</Button>
        </div>
      </div>

      <div className="row mb16" style={{ gap: 8, flexWrap: 'wrap' }}>
        {TABS.map((t) => (
          <button key={t.key}
            className={`btn btn-sm ${tab === t.key ? 'btn-primary' : 'btn-ghost'}`}
            onClick={() => setTab(t.key)}>
            <t.icon size={14} /> {t.label}
            <span className="muted" style={{ marginLeft: 4 }}>{counts[t.key]}</span>
          </button>
        ))}
      </div>

      {list.length === 0 ? (
        <Empty text="这一类还没有记录" />
      ) : (
        <div className="col" style={{ gap: 10 }}>
          {list.map((x) => (
            <div className="card card-pad" key={x.id}>
              <div className="row-between" style={{ flexWrap: 'wrap', gap: 8 }}>
                <div>
                  <div className="row" style={{ gap: 8, flexWrap: 'wrap', alignItems: 'center' }}>
                    <span className="code fs12 muted">{x.no}</span>
                    <b>{x.title}</b>
                    <StatusTag status={x.status} />
                  </div>
                  <div className="muted fs12 mt8">{x.when}{x.extra ? ` · ${x.extra}` : ''}</div>
                </div>
                <div className="gold" style={{ fontSize: 17, fontWeight: 600 }}>
                  ¥{(x.amount / 100).toFixed(2)}
                </div>
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  )
}
