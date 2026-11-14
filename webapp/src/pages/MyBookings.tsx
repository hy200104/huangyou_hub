import { useCallback, useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { Aperture, Camera, CalendarClock, KeyRound } from 'lucide-react'
import { backendMemberAuth } from '../services/backend'
import { Button, Empty, StatusTag, TableSkeleton, Tag } from '../components/ui'
import MemberGate from './MemberGate'

const TABS = [
  { key: 'studio', label: '摄影棚', icon: Aperture },
  { key: 'photo', label: '正片', icon: Camera },
  { key: 'event', label: '场照', icon: CalendarClock },
] as const

const PERIOD: Record<string, string> = { morning: '上午', afternoon: '下午', evening: '晚上' }

type Data = Awaited<ReturnType<typeof backendMemberAuth.bookings>>

export default function MyBookings() {
  const [logged, setLogged] = useState(backendMemberAuth.isMarked())
  const [tab, setTab] = useState<'studio' | 'photo' | 'event'>('studio')
  const [data, setData] = useState<Data | null>(null)

  const load = useCallback(() => {
    backendMemberAuth.bookings()
      .then(setData)
      .catch(() => {
        backendMemberAuth.clearMark()
        setLogged(false)
      })
  }, [])

  useEffect(() => { if (logged) load() }, [logged, load])

  if (!logged) return <MemberGate onDone={() => setLogged(true)} />

  const count = data ? data.studio.length + data.photo.length + data.event.length : 0

  return (
    <div className="page">
      <div className="row-between mb16">
        <div>
          <h1 className="h1 serif mb0">我的预约</h1>
          <div className="sub">共 {count} 条记录，到店可出示订单号或凭证。</div>
        </div>
        <Button size="sm" variant="ghost" onClick={async () => {
          await backendMemberAuth.logout()
          setLogged(false)
          setData(null)
        }}>
          <KeyRound size={14} /> 退出
        </Button>
      </div>

      <div className="tabs">
        {TABS.map((t) => (
          <button key={t.key} className={tab === t.key ? 'on' : ''} onClick={() => setTab(t.key)}>
            <t.icon size={14} style={{ verticalAlign: -2, marginRight: 6 }} />
            {t.label}
            {data && <span className="muted fs12" style={{ marginLeft: 6 }}>{data[t.key].length}</span>}
          </button>
        ))}
      </div>

      {data === null ? (
        <TableSkeleton rows={4} cols={5} />
      ) : tab === 'studio' ? (
        data.studio.length === 0 ? (
          <Empty text="还没有摄影棚预约">
            <Link to="/studio"><Button size="sm">去预约影棚</Button></Link>
          </Empty>
        ) : (
          <div className="col" style={{ gap: 12 }}>
            {data.studio.map((b) => (
              <div key={b.id} className="card card-pad">
                <div className="row-between">
                  <div>
                    <div className="row" style={{ gap: 10 }}>
                      <b>{b.studioName}</b>
                      <StatusTag status={b.status === 'served' ? 'completed'
                        : b.status === 'pending_deposit' ? 'pending' : b.status} />
                    </div>
                    <div className="muted fs12 mt8">
                      {b.startAt.slice(0, 10)} · {b.startAt.slice(11, 16)}—{b.endAt.slice(11, 16)}
                    </div>
                  </div>
                  <div style={{ textAlign: 'right' }}>
                    <div className="gold" style={{ fontSize: 18, fontWeight: 600 }}>
                      ¥{(b.amountCents / 100).toFixed(2)}
                    </div>
                    {b.depositPaidCents > 0 && (
                      <div className="muted fs12">已付定金 ¥{(b.depositPaidCents / 100).toFixed(2)}</div>
                    )}
                  </div>
                </div>
                <div className="row mt12" style={{ gap: 8 }}>
                  <Tag>{b.orderNo}</Tag>
                </div>
              </div>
            ))}
          </div>
        )
      ) : tab === 'photo' ? (
        data.photo.length === 0 ? (
          <Empty text="还没有正片预约">
            <Link to="/portrait"><Button size="sm">去预约摄影师</Button></Link>
          </Empty>
        ) : (
          <div className="col" style={{ gap: 12 }}>
            {data.photo.map((b) => (
              <div key={b.id} className="card card-pad">
                <div className="row-between">
                  <div>
                    <div className="row" style={{ gap: 10 }}>
                      <b>{b.serviceName}</b>
                      <StatusTag status={b.status} />
                    </div>
                    <div className="muted fs12 mt8">
                      {b.date || '待定'} · {PERIOD[b.period] ?? '待定'} · {b.theme || '未填主题'}
                    </div>
                  </div>
                  <div className="gold" style={{ fontSize: 18, fontWeight: 600 }}>
                    ¥{(b.amountCents / 100).toFixed(2)}
                  </div>
                </div>
                <div className="row mt12" style={{ gap: 8 }}>
                  <Tag>{b.orderNo}</Tag>
                </div>
              </div>
            ))}
          </div>
        )
      ) : data.event.length === 0 ? (
        <Empty text="还没有场照预约">
          <Link to="/event"><Button size="sm">去预约场照</Button></Link>
        </Empty>
      ) : (
        <div className="col" style={{ gap: 12 }}>
          {data.event.map((b) => (
            <div key={b.id} className="card card-pad">
              <div className="row-between">
                <div>
                  <div className="row" style={{ gap: 10 }}>
                    <b>{b.eventName}</b>
                    <StatusTag status={b.status} />
                  </div>
                  <div className="muted fs12 mt8">
                    {b.slotTime} · CN {b.cosName || '—'} · {b.expectedShots} 张
                  </div>
                </div>
                <div style={{ textAlign: 'right' }}>
                  <div className="gold" style={{ fontSize: 18, fontWeight: 600 }}>
                    ¥{(b.amountCents / 100).toFixed(2)}
                  </div>
                  <div className="muted fs12">凭证 {b.voucherCode}</div>
                </div>
              </div>
              <div className="row mt12" style={{ gap: 8 }}>
                <Tag>{b.orderNo}</Tag>
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  )
}
