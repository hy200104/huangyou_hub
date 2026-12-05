import { useCallback, useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import {
  AlertTriangle, Aperture, CalendarClock, CheckCircle2, Clock, RefreshCw, Wallet,
} from 'lucide-react'
import { ymd } from '../../services/util'
import { backendTodos, type TodoBoard, type TodoGroup, type TodoItem } from '../../services/backend'
import { Button, Empty, Skeleton, Tag } from '../../components/ui'
import { useToast } from '../../components/Toast'

const ICON: Record<string, typeof Aperture> = {
  studio: Aperture,
  photo: CalendarClock,
  event: CalendarClock,
  recharge: Wallet,
  anomaly: AlertTriangle,
}

const COLOR: Record<string, string> = {
  studio: '#5B9BFF',
  photo: '#E0B060',
  event: '#3FCF8E',
  recharge: '#B98CFF',
  anomaly: '#FF6B5B',
}

const EMPTY_TEXT: Record<string, string> = {
  studio: '没有待核销的影棚预约',
  photo: '没有待处理的正片订单',
  event: '没有待处理的场照订单',
  recharge: '没有待确认的充值',
  anomaly: '没有需要退款的异常支付',
}

function money(cents: number) {
  return `¥${(cents / 100).toFixed(2)}`
}

function whenLabel(when: string) {
  if (!when) return '—'
  const s = when.replace('T', ' ')
  const date = s.slice(0, 10)
  const time = s.slice(11, 16)
  const today = ymd(new Date())
  if (date === today) return time ? `今天 ${time}` : '今天'
  return time ? `${date.slice(5)} ${time}` : date.slice(5)
}

function Row({ item, kind }: { item: TodoItem; kind: string }) {
  return (
    <div className="todo-row">
      <div className="todo-main">
        <div className="row" style={{ gap: 8, flexWrap: 'wrap', alignItems: 'center' }}>
          <span className="code fs12 muted">{item.orderNo}</span>
          <b>{item.customerName || '未留名'}</b>
          {item.phone && <span className="muted fs12">{item.phone}</span>}
          {item.overdue && <Tag tone="danger">已过时间未核销</Tag>}
          {item.isMutual && <Tag tone="gold">互勉</Tag>}
          {item.paid && <Tag tone="ok">已收款待确认</Tag>}
          {!item.paid && item.paidNotifiedAt && <Tag tone="gold">顾客说已付</Tag>}
        </div>
        <div className="muted fs12 mt8">
          {item.title}
          {kind !== 'recharge' && item.when ? ` · ${whenLabel(item.when)}` : ''}
          {item.note ? ` · ${item.note}` : ''}
        </div>
      </div>
      <div className="todo-side">
        <div className="gold" style={{ fontSize: 16, fontWeight: 600 }}>{money(item.amountCents)}</div>
        {item.unpaidCents > 0 && item.paidCents > 0 && (
          <div className="muted fs12">待收 {money(item.unpaidCents)}</div>
        )}
      </div>
    </div>
  )
}

function Section({ g }: { g: TodoGroup }) {
  const Icon = ICON[g.kind] ?? Clock
  const color = COLOR[g.kind] ?? '#888'
  return (
    <div className="card card-pad mb16">
      <div className="row-between mb12" style={{ flexWrap: 'wrap', gap: 10 }}>
        <div className="row" style={{ gap: 10, alignItems: 'center' }}>
          <span style={{
            width: 32, height: 32, borderRadius: 10, display: 'grid', placeItems: 'center',
            background: `${color}22`, color,
          }}>
            <Icon size={17} />
          </span>
          <div>
            <div className="h3" style={{ margin: 0 }}>{g.title}</div>
            <div className="muted fs12">{g.hint}</div>
          </div>
          <Tag tone={g.items.length > 0 ? 'gold' : 'ok'}>{g.items.length} 件</Tag>
        </div>
        <Link to={g.link} className="btn btn-sm btn-ghost">去处理</Link>
      </div>

      {g.items.length === 0 ? (
        <div className="muted fs13 row" style={{ gap: 6, alignItems: 'center' }}>
          <CheckCircle2 size={15} color="#3FCF8E" />
          {EMPTY_TEXT[g.kind] ?? '没有待办'}
        </div>
      ) : (
        <div className="todo-list">
          {g.items.map((it) => <Row key={it.id} item={it} kind={g.kind} />)}
        </div>
      )}
    </div>
  )
}

export default function Todos({ embedded = false }: { embedded?: boolean } = {}) {
  const toast = useToast()
  const [data, setData] = useState<TodoBoard | null>(null)
  const [busy, setBusy] = useState(false)

  const load = useCallback(() => {
    setBusy(true)
    backendTodos.list()
      .then(setData)
      .catch((e) => toast.push((e as Error).message, 'err'))
      .finally(() => setBusy(false))
  }, [toast])

  useEffect(() => { load() }, [load])

  const stats = [
    { k: '棚子预约', key: 'studio', color: COLOR.studio },
    { k: '正片', key: 'photo', color: COLOR.photo },
    { k: '场照', key: 'event', color: COLOR.event },
    { k: '会员充值', key: 'recharge', color: COLOR.recharge },
  ]

  return (
    <div>
      <div className="row-between mb16" style={{ flexWrap: 'wrap', gap: 10 }}>
        <div>
          {!embedded && <h1 className="h1" style={{ margin: 0 }}>待办事项</h1>}
          <div className="muted fs13 mt8">
            三条业务线分开放，处理完自动从这里消失
            {data ? ` · 共 ${data.total} 件待处理` : ''}
          </div>
        </div>
        <Button size="sm" variant="ghost" disabled={busy} onClick={load}>
          <RefreshCw size={14} /> 刷新
        </Button>
      </div>

      {!data ? (
        <div className="col" style={{ gap: 16 }}>
          <div className="grid-4">{Array.from({ length: 4 }).map((_, i) => <Skeleton key={i} h={92} r={16} />)}</div>
          <Skeleton h={240} r={16} />
        </div>
      ) : (
        <>
          <div className="grid-4 mb16">
            {stats.map((s) => (
              <div className="stat" key={s.key}>
                <div className="k">{s.k}</div>
                <div className="v" style={{ color: data.counts[s.key] > 0 ? s.color : '#6B7280' }}>
                  {data.counts[s.key] ?? 0}
                </div>
              </div>
            ))}
          </div>

          {data.counts.anomaly > 0 && (
            <div className="note mb16" style={{ borderColor: 'rgba(255,107,91,.45)' }}>
              <b style={{ color: '#FF6B5B' }}>有 {data.counts.anomaly} 笔支付需要退款</b>
              <div className="muted fs12 mt8">钱已收到，但对应订单已取消或失效，请在下方核对后原路退回。</div>
            </div>
          )}

          {data.total === 0 ? (
            <Empty text="全部处理完了，没有待办" />
          ) : (
            data.groups.map((g) => (g.items.length > 0 || g.kind !== 'anomaly'
              ? <Section key={g.kind} g={g} />
              : null))
          )}
        </>
      )}
    </div>
  )
}
