import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import {
  CalendarCheck, CheckCircle2, TrendingUp, Wallet,
} from 'lucide-react'
import { backendDashboard, backendTodos } from '../../services/backend'
import Todos from './Todos'
import DayClose from './DayClose'
import { BarChart } from '../../components/Chart'
import { Card, Skeleton, StatusTag, Tag } from '../../components/ui'
import type { RechargeRecord } from '../../types'

interface Overview {
  todayCount: number
  pending: number
  monthIncome: number
  monthRecharge: number
  rate: number
  bookingTrend: { label: string; value: number }[]
  rechargeTrend: { label: string; value: number }[]
  recentBookings: {
    id: string; no: string; name: string
    kind: 'studio' | 'photo' | 'event'
    status: string; amount: number; createdAt: string
  }[]
  recentRecharges: RechargeRecord[]
}

const KIND_TEXT: Record<string, string> = { studio: '影棚', photo: '正片', event: '场照' }

export default function Dashboard() {
  const [todoTotal, setTodoTotal] = useState(0)
  const [data, setData] = useState<Overview | null>(null)
  const [tab, setTab] = useState<'booking' | 'recharge'>('booking')

  useEffect(() => {
    backendTodos.list().then((d) => setTodoTotal(d.total)).catch(() => {})
    backendDashboard.overview().then((o) => {
      type St = 'pending' | 'confirmed' | 'completed' | 'cancelled' | 'scheduled'
      const norm = (st: string): St =>
        st === 'pending_deposit' ? 'pending'
          : st === 'served' ? 'completed'
            : st === 'arrived' ? 'confirmed'
              : st === 'confirmed' ? 'confirmed'
                : st === 'cancelled' ? 'cancelled'
                  : 'pending'
      setData({
        todayCount: o.todayBookings,
        pending: o.pending,
        monthIncome: o.monthRevenueCents / 100,
        monthRecharge: o.monthCashCents / 100,
        rate: 0,
        bookingTrend: o.trend.map((t) => ({ label: t.date.slice(5), value: t.bookings })),
        rechargeTrend: o.trend.map((t) => ({ label: t.date.slice(5), value: t.cashCents / 100 })),
        recentBookings: o.recentBookings.map((b) => ({
          id: b.orderNo, no: b.orderNo, name: b.customer, kind: 'studio' as const,
          status: norm(b.status), amount: b.amountCents / 100, createdAt: b.startAt,
        })),
        recentRecharges: [],
      })
    }).catch(() => {})
  }, [])

  if (!data) {
    return (
      <div className="col" style={{ gap: 16 }}>
        <div className="grid-4">
          {Array.from({ length: 4 }).map((_, i) => <Skeleton key={i} h={92} r={16} />)}
        </div>
        <Skeleton h={260} r={16} />
      </div>
    )
  }

  const stats = [
    { k: '今日预约数', v: data.todayCount, d: '含影棚 / 正片 / 场照', icon: CalendarCheck, tone: '#E0B060' },
    { k: '待确认', v: data.pending, d: '需要尽快跟进', icon: CheckCircle2, tone: '#FF6B5B' },
    { k: '本月收入', v: `¥${data.monthIncome.toLocaleString()}`, d: '预约订单合计', icon: TrendingUp, tone: '#3FCF8E' },
    { k: '本月充值', v: `¥${data.monthRecharge.toLocaleString()}`, d: `完成率 ${data.rate}%`, icon: Wallet, tone: '#5B9BFF' },
  ]

  return (
    <div className="col" style={{ gap: 16 }}>
      <div className="grid-4">
        {stats.map((s) => (
          <div className="stat" key={s.k}>
            <div className="k">
              <s.icon size={14} style={{ color: s.tone }} />
              {s.k}
            </div>
            <div className="v" style={{ color: s.tone }}>{s.v}</div>
            <div className="d">{s.d}</div>
          </div>
        ))}
      </div>

      <div className="card card-pad mb16">
        <div className="row-between" style={{ flexWrap: 'wrap', gap: 10 }}>
          <div className="h3" style={{ margin: 0 }}>
            待办事项
            {todoTotal > 0 && (
              <span style={{
                marginLeft: 8, padding: '1px 7px', borderRadius: 10, fontSize: 12,
                background: 'rgba(255,107,91,.16)', color: '#FF6B5B', fontWeight: 600,
              }}>{todoTotal}</span>)}
          </div>
          {todoTotal === 0 && <span className="muted fs12">全部处理完了</span>}
        </div>
        <div className="mt12"><Todos embedded /></div>
      </div>

      <details className="card card-pad mb16">
        <summary style={{ cursor: 'pointer', fontSize: 15, fontWeight: 600 }}>日结对账</summary>
        <div className="mt12"><DayClose embedded /></div>
      </details>

      <Card>
        <div className="card-head">
          <div className="h3 mb0">趋势</div>
          <div className="seg">
            <button className={tab === 'booking' ? 'on' : ''} onClick={() => setTab('booking')}>近 7 天预约</button>
            <button className={tab === 'recharge' ? 'on' : ''} onClick={() => setTab('recharge')}>近 7 天充值</button>
          </div>
        </div>
        <div className="card-body">
          <BarChart
            data={tab === 'booking' ? data.bookingTrend : data.rechargeTrend}
            alt={tab === 'recharge'}
            unit={tab === 'recharge' ? '元' : '单'}
          />
        </div>
      </Card>

      <div className="form-2col" >
        <Card>
          <div className="card-head">
            <div className="h3 mb0">最新预约</div>
            <Link to="/admin/studio" className="btn-link fs12">查看全部</Link>
          </div>
          <div className="card-body">
            {data.recentBookings.map((b) => (
              <div className="list-item" key={b.id}>
                <div className="grow">
                  <div className="row" style={{ gap: 8 }}>
                    <b>{b.name}</b>
                    <Tag>{KIND_TEXT[b.kind]}</Tag>
                    <StatusTag status={b.status} />
                  </div>
                  <div className="muted fs12">{b.no} · {b.createdAt.slice(5, 16).replace('T', ' ')}</div>
                </div>
                <div className="gold tnum">¥{b.amount}</div>
              </div>
            ))}
          </div>
        </Card>

        <Card>
          <div className="card-head">
            <div className="h3 mb0">最新充值</div>
            <Link to="/admin/member" className="btn-link fs12">查看全部</Link>
          </div>
          <div className="card-body">
            {data.recentRecharges.length === 0 && <div className="empty">充值流水暂由影棚模块维护</div>}
            {data.recentRecharges.map((r: RechargeRecord) => (
              <div className="list-item" key={r.id}>
                <div className="grow">
                  <div className="row" style={{ gap: 8 }}>
                    <b>{r.userName}</b>
                    <StatusTag status={r.status} />
                  </div>
                  <div className="muted fs12">{r.orderNo} · {r.createdAt.slice(5, 16).replace('T', ' ')}</div>
                </div>
                <div className="gold tnum">+¥{r.credited}</div>
              </div>
            ))}
          </div>
        </Card>
      </div>
    </div>
  )
}
