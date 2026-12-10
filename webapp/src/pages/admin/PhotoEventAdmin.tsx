import { useCallback, useEffect, useState } from 'react'
import { Camera, Download, Plus } from 'lucide-react'
import PhotoQrCard from '../../components/PhotoQrCard'
import { daysBetween } from '../../services/util'
import {
  backendConfig, backendEvents, backendTrack2, toPhotoBooking,
  type BackendEventAdmin, backendPay } from '../../services/backend'
import type { EventBooking, PhotoShootBooking } from '../../types'
import {
  Button, Empty, Field, Input, Pagination, Select, StatusTag, TableSkeleton, Tag,
} from '../../components/ui'
import { DataTable, type Column } from '../../components/Table'
import { Modal } from '../../components/Modal'
import { useToast } from '../../components/Toast'
import { useSelection } from '../../components/useSelection'
import { BatchBar } from '../../components/BatchBar'
import { csvDownload } from '../../services/util'

/** 操作按钮：文字统一用同一种颜色，靠背景色区分功能 */
function OpBtn({ tone, label, onClick }: {
  tone: 'detail' | 'ok' | 'danger'
  label: string
  onClick: () => void | Promise<void>
}) {
  const bg = tone === 'detail'
    ? 'rgba(91,155,255,.16)'
    : tone === 'ok' ? 'rgba(63,207,142,.16)' : 'rgba(255,107,91,.16)'
  const bd = tone === 'detail'
    ? 'rgba(91,155,255,.45)'
    : tone === 'ok' ? 'rgba(63,207,142,.45)' : 'rgba(255,107,91,.45)'
  return (
    <button
      type="button"
      onClick={() => { void onClick() }}
      style={{
        padding: '5px 11px', borderRadius: 8, fontSize: 12.5, lineHeight: 1.4,
        background: bg, border: '1px solid ' + bd,
        color: 'var(--text)', cursor: 'pointer', whiteSpace: 'nowrap',
      }}>
      {label}
    </button>
  )
}

const PHOTO_STATUS = [
  { value: '', label: '全部状态' },
  { value: 'pending', label: '待确认' },
  { value: 'scheduled', label: '已排期' },
  { value: 'completed', label: '已完成' },
  { value: 'cancelled', label: '已取消' },
]
const EVENT_STATUS = [
  { value: '', label: '全部状态' },
  { value: 'pending', label: '待确认' },
  { value: 'confirmed', label: '已确认' },
  { value: 'completed', label: '已完成' },
  { value: 'cancelled', label: '已取消' },
]
const PERIOD: Record<string, string> = { morning: '上午', afternoon: '下午', evening: '晚上' }

/** 有具体起止时间就用时间，老单没有就退回时段文字 */
function whenText(r: { date: string; startTime?: string; endTime?: string; period?: string }) {
  if (r.startTime && r.endTime) return `${r.date} ${r.startTime}–${r.endTime}`
  return `${r.date} ${r.period ? PERIOD[r.period] : ''}`.trim()
}

export default function PhotoEventAdmin() {
  const [photoPrice, setPhotoPrice] = useState('80')
  const [photoName, setPhotoName] = useState('正片拍摄')
  const [savingPrice, setSavingPrice] = useState(false)
  const [stats, setStats] = useState<Awaited<ReturnType<typeof backendTrack2.overview>> | null>(null)

  const loadStats = useCallback(() => {
    backendTrack2.overview().then(setStats).catch(() => setStats(null))
  }, [])
  useEffect(() => { loadStats() }, [loadStats])

  useEffect(() => {
    backendConfig.admin()
      .then((c) => {
        setPhotoPrice(String((c.photoPriceCents ?? 8000) / 100))
        setPhotoName(c.photoServiceName ?? '正片拍摄')
      })
      .catch(() => {})
  }, [])

  const toast = useToast()
  const [tab, setTab] = useState<'photo' | 'event' | 'shows'>('photo')

  // 正片订单
  const [photoRows, setPhotoRows] = useState<PhotoShootBooking[] | null>(null)
  const [photoTotal, setPhotoTotal] = useState(0)
  const [pPage, setPPage] = useState(1)
  const [pKeyword, setPKeyword] = useState('')
  const [pStatus, setPStatus] = useState('')
  const [pDetail, setPDetail] = useState<PhotoShootBooking | null>(null)
  const [pRemark, setPRemark] = useState('')

  // 场照订单
  const [evRows, setEvRows] = useState<EventBooking[] | null>(null)
  const [evTotal, setEvTotal] = useState(0)
  const [ePage, setEPage] = useState(1)
  const [eKeyword, setEKeyword] = useState('')
  const [eStatus, setEStatus] = useState('')
  const [eDetail, setEDetail] = useState<EventBooking | null>(null)
  const [eRemark, setERemark] = useState('')

  // 展会

  // 多选
  const selPhoto = useSelection(photoRows)
  const selEvent = useSelection(evRows)

  const loadPhoto = useCallback(() => {
    setPhotoRows(null)
    backendTrack2.photoOrders({ keyword: pKeyword, status: pStatus, page: pPage, pageSize: 8 })
      .then((r) => { setPhotoRows(r.items.map(toPhotoBooking)); setPhotoTotal(r.total) })
      .catch(() => setPhotoRows([]))
  }, [pKeyword, pStatus, pPage])

  const loadEvents = useCallback(() => {
    setEvRows(null)
    {
      backendTrack2.eventOrders({ keyword: eKeyword, status: eStatus, page: ePage, pageSize: 8 })
        .then((r) => {
          setEvRows(r.items.map((o) => ({
            id: o.id, orderNo: o.orderNo, voucherCode: o.voucherCode,
            eventId: '', eventName: o.eventName, slotId: '',
            slotTime: (o.slotSummary && o.slotSummary.length > 0) ? o.slotSummary : o.slotTime,
            userId: '', contactName: o.customerName, phone: o.phone,
            cosName: o.cosName, series: o.series, expectedShots: o.expectedShots,
            isMutual: o.isMutual, paidAt: o.paidAt, paidNotifiedAt: o.paidNotifiedAt,
            remark: '', amount: o.amountCents / 100, payMethod: 'offline',
            status: o.status as EventBooking['status'],
            adminRemark: o.adminRemark, createdAt: o.createdAt,
          })))
          setEvTotal(r.total)
        })
        .catch(() => setEvRows([]))
    }
  }, [eKeyword, eStatus, ePage])

  const [evList, setEvList] = useState<BackendEventAdmin[] | null>(null)
  const [evEdit, setEvEdit] = useState<Partial<BackendEventAdmin> | null>(null)
  /** 退款：从详情弹窗发起，避免操作列按钮超过「详情/完成/取消」三个 */
  const refundOrder = async (kind: 'photo' | 'event', id: string, amount: number) => {
    if (!window.confirm(`确认退款 ¥${amount}？订单会同时取消。`)) return
    try {
      const intents = await backendPay.intents()
      const it = intents.find((x) => x.orderId === id && x.status === 'paid')
      if (!it) { toast.push('找不到支付记录，请到商户平台手动退款', 'err'); return }
      const res = await backendPay.refund(it.outTradeNo, '后台退款')
      toast.push(`已退款 ¥${(res.refundCents / 100).toFixed(2)}`)
      if (kind === 'photo') { loadPhoto(); setPDetail(null) } else { loadEvents(); setEDetail(null) }
    } catch (e) { toast.push((e as Error).message, 'err') }
  }

  const [slotEdit, setSlotEdit] = useState<{
    eventId: string; slotId?: string; time: string; total: string; date?: string
  } | null>(null)
  /** 时段表当前查看的日期（多天展会） */
  const [slotDay, setSlotDay] = useState<Record<string, string>>({})

  const loadShows = useCallback(() => {
    backendEvents.all().then(setEvList).catch(() => setEvList([]))
  }, [])

  useEffect(() => { loadPhoto() }, [loadPhoto])
  useEffect(() => { loadEvents() }, [loadEvents])
  useEffect(() => { loadShows() }, [loadShows])

  const batch = async (
    kind: 'photo' | 'event',
    ids: string[],
    status: string,
    label: string,
    done: () => void,
    clear: () => void,
  ) => {
    if (ids.length === 0) return
    let ok = 0
    const failed: string[] = []
    for (const id of ids) {
      try {
        if (kind === 'photo') await backendTrack2.setPhotoStatus(id, status)
        else await backendTrack2.setEventStatus(id, status)
        ok++
      } catch (e) {
        failed.push((e as Error).message)
      }
    }
    clear()
    done()
    toast.push(
      failed.length === 0
        ? `已将 ${ok} 单标记为「${label}」`
        : `成功 ${ok} 单，失败 ${failed.length} 单：${failed[0]}`,
      failed.length === 0 ? 'ok' : 'err',
    )
  }

  const photoColumns: Column<PhotoShootBooking>[] = [
    { key: 'no', title: '订单号', render: (r) => <span className="code fs13">{r.orderNo}</span> },
    { key: 'cust', title: '客户', render: (r) => <div>{r.contactName}<div className="muted fs12">{r.phone}</div></div> },
    { key: 'sv', title: '拍摄类型', render: (r) => r.serviceName || '正片' },
    { key: 'date', title: '拍摄时间', render: (r) => whenText(r) },
    {
      key: 'amount', title: '金额', align: 'right', render: (r) => (
        <span>
          <b className="gold">¥{r.amount}</b>
          {!r.paidAt && r.status !== 'cancelled' && <span className="tag tag-coral" style={{ marginLeft: 6 }}>未收款</span>}
          {!r.paidAt && r.status !== 'cancelled' && r.paidNotifiedAt && <span className="tag tag-gold" style={{ marginLeft: 4 }}>顾客已付</span>}
        </span>
      ),
    },
    { key: 'status', title: '状态', render: (r) => <StatusTag status={r.status} /> },
    { key: 'time', title: '创建', render: (r) => r.createdAt.slice(5, 16).replace('T', ' ') },
    {
      key: 'op', title: '操作', render: (r) => (
        <div className="actions">
          <OpBtn tone="detail" label="详情"
            onClick={() => { setPDetail(r); setPRemark(r.adminRemark) }} />
          {r.status === 'pending' && (
            <>
              <OpBtn tone="ok" label="确认" onClick={async () => {
                try {
                  await backendTrack2.setPhotoStatus(r.id, 'scheduled')
                  toast.push('已确认')
                  loadPhoto()
                } catch (e) { toast.push((e as Error).message, 'err') }
              }} />
              <OpBtn tone="danger" label="取消" onClick={async () => {
                if (!window.confirm('确认取消这单？')) return
                try {
                  await backendTrack2.setPhotoStatus(r.id, 'cancelled')
                  toast.push('已取消')
                  loadPhoto()
                } catch (e) { toast.push((e as Error).message, 'err') }
              }} />
            </>
          )}
          {r.status === 'scheduled' && (
            <>
              <OpBtn tone="ok" label="完成" onClick={async () => {
                try {
                  await backendTrack2.setPhotoStatus(r.id, 'completed')
                  toast.push('已完成')
                  loadPhoto()
                } catch (e) { toast.push((e as Error).message, 'err') }
              }} />
              <OpBtn tone="danger" label="取消" onClick={async () => {
                if (!window.confirm('确认取消这单？')) return
                try {
                  await backendTrack2.setPhotoStatus(r.id, 'cancelled')
                  toast.push('已取消')
                  loadPhoto()
                } catch (e) { toast.push((e as Error).message, 'err') }
              }} />
            </>
          )}
        </div>
      ),
    },
  ]

  const eventColumns: Column<EventBooking>[] = [
    { key: 'no', title: '订单号', render: (r) => <span className="code fs13">{r.orderNo}</span> },
    { key: 'cust', title: 'QQ / CN', render: (r) => <div>{r.contactName}<div className="muted fs12">CN {r.cosName}</div></div> },
    { key: 'show', title: '展会', render: (r) => r.eventName },
    { key: 'slot', title: '拍摄时段', render: (r) => `${r.slotTime}（共 ${r.expectedShots} 张）` },
    {
      key: 'amount', title: '金额', align: 'right', render: (r) => r.isMutual
        ? <span><b className="gold">¥0</b><span className="tag tag-gold" style={{ marginLeft: 6 }}>互勉</span></span>
        : <span>
            <b className="gold">¥{r.amount}</b>
            {!r.paidAt && <span className="tag tag-coral" style={{ marginLeft: 6 }}>未收款</span>}
            {!r.paidAt && r.paidNotifiedAt && <span className="tag tag-gold" style={{ marginLeft: 4 }}>顾客已付</span>}
          </span>,
    },
    { key: 'status', title: '状态', render: (r) => <StatusTag status={r.status} /> },
    { key: 'time', title: '创建', render: (r) => r.createdAt.slice(5, 16).replace('T', ' ') },
    {
      key: 'op', title: '操作', render: (r) => (
        <div className="actions">
          <OpBtn tone="detail" label="详情"
            onClick={() => { setEDetail(r); setERemark(r.adminRemark) }} />
          {r.status === 'pending' && (
            <>
              <OpBtn tone="ok" label={r.isMutual ? '确认互勉' : '确认'} onClick={async () => {
                try {
                  if (r.isMutual) {
                    await backendTrack2.setEventStatus(r.id, 'confirmed')
                  } else {
                    await backendTrack2.collectEvent(r.id, 'wechat')
                  }
                  toast.push(r.isMutual ? '已确认互勉' : '已确认并记账')
                  loadEvents()
                } catch (e) { toast.push((e as Error).message, 'err') }
              }} />
              <OpBtn tone="danger" label="取消" onClick={async () => {
                if (!window.confirm('确认取消这单？场照名额会自动归还。')) return
                try {
                  await backendTrack2.setEventStatus(r.id, 'cancelled')
                  toast.push('已取消')
                  loadEvents()
                } catch (e) { toast.push((e as Error).message, 'err') }
              }} />
            </>
          )}
          {r.status === 'confirmed' && (
            <>
              <OpBtn tone="ok" label="完成" onClick={async () => {
                try {
                  await backendTrack2.setEventStatus(r.id, 'completed')
                  toast.push('已完成')
                  loadEvents()
                } catch (e) { toast.push((e as Error).message, 'err') }
              }} />
              <OpBtn tone="danger" label="取消" onClick={async () => {
                if (!window.confirm('确认取消这单？场照名额会自动归还。')) return
                try {
                  await backendTrack2.setEventStatus(r.id, 'cancelled')
                  toast.push('已取消')
                  loadEvents()
                } catch (e) { toast.push((e as Error).message, 'err') }
              }} />
            </>
          )}
        </div>
      ),
    },
  ]

  return (
    <div>
      <PhotoQrCard />
      {/* 正片/场照独立收入：不进影棚日结，单独核算 */}
      <div className="card card-pad mb16">
        <div className="row-between mb12">
          <div className="h3 row" style={{ gap: 8 }}>
            <Camera size={16} /> 正片 / 场照收入
            <span className="tag">独立核算 · 不进影棚日结</span>
          </div>
          <Button size="xs" variant="ghost" onClick={loadStats}>刷新</Button>
        </div>
        <div className="grid-4">
          {[
            { k: '今日收入', v: `¥${((stats?.todayIncomeCents ?? 0) / 100).toFixed(0)}`, c: '#E0B060' },
            { k: '本月收入', v: `¥${((stats?.monthIncomeCents ?? 0) / 100).toFixed(0)}`, c: '#3FCF8E' },
            { k: '累计收入', v: `¥${((stats?.totalIncomeCents ?? 0) / 100).toFixed(0)}`, c: '#5B9BFF' },
            { k: '待处理订单', v: `${stats?.pending ?? 0} 单`, c: '#FF6B5B' },
          ].map((x) => (
            <div className="stat" key={x.k}>
              <div className="k">{x.k}</div>
              <div className="v" style={{ color: x.c }}>{x.v}</div>
            </div>
          ))}
        </div>
        <div className="muted fs12 mt12">
          今日下单 {stats?.todayOrders ?? 0} 单 · 正片累计 {stats?.photoOrders ?? 0} 单 · 场照累计 {stats?.eventOrders ?? 0} 单
          · 这部分钱只在本页统计，不会出现在「日结对账」和「数据看板」的营业额/现金里
        </div>
      </div>

      <div className="tabs">
        <button className={tab === 'photo' ? 'on' : ''} onClick={() => setTab('photo')}>正片预约管理</button>
        <button className={tab === 'event' ? 'on' : ''} onClick={() => setTab('event')}>场照预约管理</button>
        <button className={tab === 'shows' ? 'on' : ''} onClick={() => setTab('shows')}>展会与名额</button>
      </div>

      {/* ===== 正片 ===== */}
      {tab === 'photo' && (
        <>
          <div className="card card-pad mb16">
            <div className="row-between mb12">
              <div className="h3 row" style={{ gap: 8 }}>
                <Camera size={16} /> 正片定价
              </div>
            </div>
            <p className="sub mb12">正片预约页显示的价格取这里的值，改完立刻生效。</p>
            <div className="form-2col" >
              <Field label="正片价格（元）" required>
                <Input type="number" value={photoPrice} onChange={setPhotoPrice} placeholder="800" />
              </Field>
              <Field label="展示名称">
                <Input value={photoName} onChange={setPhotoName} placeholder="正片拍摄" />
              </Field>
            </div>
            <Button size="sm" loading={savingPrice} onClick={async () => {
              const cents = Math.round(Number(photoPrice) * 100)
              if (!(cents > 0)) { toast.push('价格必须大于 0', 'err'); return }
              setSavingPrice(true)
              try {
                await backendConfig.save({
                  photoPriceCents: cents,
                  photoServiceName: photoName.trim() || '正片拍摄',
                })
                toast.push('已保存正片定价')
              } catch (e) {
                toast.push((e as Error).message, 'err')
              } finally {
                setSavingPrice(false)
              }
            }}>保存价格</Button>
          </div>

          <div className="filters">
            <div className="f" style={{ flex: 1 }}>
              <label>搜索</label>
              <Input value={pKeyword} onChange={(v) => { setPKeyword(v); setPPage(1) }} placeholder="订单号 / 客户 / 摄影师" />
            </div>
            <div className="f">
              <label>状态</label>
              <Select value={pStatus} onChange={(v) => { setPStatus(v); setPPage(1) }} options={PHOTO_STATUS} />
            </div>
            <Button variant="ghost" size="sm" onClick={() => {
              if (!photoRows) return
              csvDownload('正片预约.csv', [
                ['订单号', '客户', '手机', '拍摄类型', '日期', '时段', '金额', '状态'],
                ...photoRows.map((r) => [r.orderNo, r.contactName, r.phone, r.serviceName, whenText(r), r.amount, r.status]),
              ])
              toast.push('已导出 CSV')
            }}><Download size={14} /> 导出</Button>
          </div>
          <BatchBar
            count={selPhoto.selected.length}
            onClear={selPhoto.clear}
          >
            <Button size="xs" onClick={() => batch('photo', selPhoto.selected, 'scheduled', '已排期', loadPhoto, selPhoto.clear)}>
              批量排期
            </Button>
            <Button size="xs" onClick={() => batch('photo', selPhoto.selected, 'completed', '已完成', loadPhoto, selPhoto.clear)}>
              批量完成
            </Button>
            <Button size="xs" variant="danger" onClick={() => batch('photo', selPhoto.selected, 'cancelled', '已取消', loadPhoto, selPhoto.clear)}>
              批量取消
            </Button>
          </BatchBar>

          {photoRows === null ? <TableSkeleton rows={5} cols={7} /> : photoRows.length === 0
            ? <Empty text="暂无正片预约" />
            : <DataTable
                columns={photoColumns}
                rows={photoRows}
                selection={{
                  isSelected: selPhoto.isSelected,
                  toggle: selPhoto.toggle,
                  toggleAll: selPhoto.toggleAll,
                  allSelected: photoRows.length > 0 && selPhoto.selected.length === photoRows.length,
                }}
              />}
          <Pagination page={pPage} pageSize={8} total={photoTotal} onChange={setPPage} />
        </>
      )}

      {/* ===== 场照 ===== */}
      {tab === 'event' && (
        <>
          <div className="filters">
            <div className="f" style={{ flex: 1 }}>
              <label>搜索</label>
              <Input value={eKeyword} onChange={(v) => { setEKeyword(v); setEPage(1) }} placeholder="订单号 / 客户 / CN / 展会" />
            </div>
            <div className="f">
              <label>状态</label>
              <Select value={eStatus} onChange={(v) => { setEStatus(v); setEPage(1) }} options={EVENT_STATUS} />
            </div>
            <Button variant="ghost" size="sm" onClick={() => {
              if (!evRows) return
              csvDownload('场照预约.csv', [
                ['订单号', '客户', 'CN', '作品', '展会', '时段', '张数', '金额', '状态'],
                ...evRows.map((r) => [r.orderNo, r.contactName, r.cosName, r.series, r.eventName, r.slotTime, r.expectedShots, r.amount, r.status]),
              ])
              toast.push('已导出 CSV')
            }}><Download size={14} /> 导出</Button>
          </div>
          <BatchBar count={selEvent.selected.length} onClear={selEvent.clear}>
            <Button size="xs" onClick={() => batch('event', selEvent.selected, 'confirmed', '已确认', loadEvents, selEvent.clear)}>
              批量确认
            </Button>
            <Button size="xs" onClick={() => batch('event', selEvent.selected, 'completed', '已完成', loadEvents, selEvent.clear)}>
              批量完成
            </Button>
            <Button size="xs" variant="danger" onClick={() => batch('event', selEvent.selected, 'cancelled', '已取消', loadEvents, selEvent.clear)}>
              批量取消
            </Button>
          </BatchBar>

          {evRows === null ? <TableSkeleton rows={5} cols={7} /> : evRows.length === 0
            ? <Empty text="暂无场照预约" />
            : <DataTable
                columns={eventColumns}
                rows={evRows}
                selection={{
                  isSelected: selEvent.isSelected,
                  toggle: selEvent.toggle,
                  toggleAll: selEvent.toggleAll,
                  allSelected: evRows.length > 0 && selEvent.selected.length === evRows.length,
                }}
              />}
          <Pagination page={ePage} pageSize={8} total={evTotal} onChange={setEPage} />
        </>
      )}

      {/* ===== 展会与名额 ===== */}
      {tab === 'shows' && (
        <>
          <div className="row-between mb16">
            <div className="sub">展会与时段都可以新增、编辑；有订单的展会和时段不允许删除。</div>
            <Button size="sm" onClick={() => setEvEdit({ name: '', date: '', venue: '', city: '武汉', pricePerShotCents: 2000 })}>
              <Plus size={14} /> 新增展会
            </Button>
          </div>

          {evList === null ? <TableSkeleton rows={3} cols={5} /> : evList.length === 0 ? (
            <Empty text="暂无展会">
              <Button size="sm" onClick={() => setEvEdit({ name: '', date: '', venue: '', city: '武汉', pricePerShotCents: 2000 })}>
                <Plus size={14} /> 创建第一个展会
              </Button>
            </Empty>
          ) : (
            <div className="col" style={{ gap: 14 }}>
              {evList.map((ev) => (
                <div className="card card-pad" key={ev.id}>
                  <div className="row-between mb8">
                    <div>
                      <b>{ev.name}</b>
                      <span style={{ marginLeft: 10 }}>
                        {ev.open ? <Tag tone="ok">开放预约</Tag> : <Tag>已关闭</Tag>}
                      </span>
                      <div className="muted fs12 mt8">
                        {ev.endDate && ev.endDate !== ev.date ? `${ev.date} ~ ${ev.endDate}` : ev.date}
                        {' · '}{ev.city} · {ev.venue} · 每张 ¥{((ev.pricePerShotCents ?? 0) / 100).toFixed(0)}
                      </div>
                    </div>
                    <div className="actions">
                      <Button size="xs" variant="ghost" onClick={() => setEvEdit(ev)}>编辑展会</Button>
                      <Button
                        size="xs"
                        variant="ghost"
                        onClick={async () => {
                          await backendEvents.toggle(ev.id)
                          toast.push(ev.open ? '已关闭预约' : '已开放预约')
                          loadShows()
                        }}
                      >
                        {ev.open ? '关闭预约' : '开放预约'}
                      </Button>
                      <Button
                        size="xs"
                        variant="danger"
                        onClick={async () => {
                          if (!confirm(`删除展会「${ev.name}」？`)) return
                          try {
                            await backendEvents.remove(ev.id)
                            toast.push('已删除')
                            loadShows()
                          } catch (e) {
                            toast.push((e as Error).message, 'err')
                          }
                        }}
                      >
                        删除
                      </Button>
                    </div>
                  </div>

                  {(() => {
                    const days = daysBetween(ev.date, ev.endDate ?? ev.date)
                    const cur = slotDay[ev.id] ?? days[0]
                    return (
                      <div className="row" style={{ gap: 8, flexWrap: 'wrap', marginBottom: 10 }}>
                        {days.map((x) => (
                          <button key={x}
                            className={`btn btn-sm ${cur === x ? 'btn-primary' : 'btn-ghost'}`}
                            onClick={() => setSlotDay({ ...slotDay, [ev.id]: x })}>
                            {x.slice(5)}
                            <span className="muted" style={{ marginLeft: 4 }}>
                              {ev.slots.filter((s) => (s.date ?? ev.date) === x).length}
                            </span>
                          </button>
                        ))}
                        <span className="muted fs12">共 {days.length} 天</span>
                      </div>
                    )
                  })()}

                  <table className="tbl" style={{ minWidth: 0 }}>
                    <thead>
                      <tr>
                        <th>日期</th><th>时段</th><th className="num">总数</th>
                        <th className="num">剩余</th><th>操作</th>
                      </tr>
                    </thead>
                    <tbody>
                      {ev.slots
                        .filter((sl) => (sl.date ?? ev.date) === (slotDay[ev.id] ?? ev.date))
                        .map((sl) => (
                        <tr key={sl.id}>
                          <td data-label="日期">{(sl.date ?? ev.date).slice(5)}</td>
                          <td data-label="时段">{sl.time}</td>
                          <td data-label="总数" className="num">{sl.total}</td>
                          <td data-label="剩余" className="num">
                            {sl.left > 0 ? sl.left : <span className="danger-text">已满</span>}
                          </td>
                          <td data-label="操作">
                            <div className="actions">
                              <Button
                                size="xs"
                                variant="ghost"
                                onClick={() => setSlotEdit({ eventId: ev.id, slotId: sl.id, time: sl.time, total: String(sl.total) })}
                              >
                                改名额
                              </Button>
                              <Button
                                size="xs"
                                variant="danger"
                                onClick={async () => {
                                  if (!confirm(`删除时段「${sl.time}」？`)) return
                                  try {
                                    await backendEvents.removeSlot(sl.id)
                                    toast.push('已删除')
                                    loadShows()
                                  } catch (e) {
                                    toast.push((e as Error).message, 'err')
                                  }
                                }}
                              >
                                删除
                              </Button>
                            </div>
                          </td>
                        </tr>
                      ))}
                      <tr>
                        <td colSpan={5}>
                          <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
                            <Button
                              size="xs"
                              variant="ghost"
                              onClick={() => setSlotEdit({
                                eventId: ev.id, time: '', total: '1',
                                date: slotDay[ev.id] ?? ev.date,
                              })}
                            >
                              <Plus size={12} /> 新增时段
                            </Button>
                            <Button
                              size="xs"
                              variant="ghost"
                              onClick={async () => {
                                const from = slotDay[ev.id] ?? ev.date
                                if (!confirm(`把 ${from.slice(5)} 的时段套用到其他所有天？已有安排的天不会覆盖`)) return
                                try {
                                  const r = await backendEvents.copySlots(ev.id, from)
                                  toast.push(r.copied > 0
                                    ? `已新增 ${r.copied} 个时段`
                                    : '其他天已经有相同的时段，没有新增')
                                  loadShows()
                                } catch (e) {
                                  toast.push((e as Error).message, 'err')
                                }
                              }}
                            >
                              套用到其他天
                            </Button>
                          </div>
                        </td>
                      </tr>
                    </tbody>
                  </table>
                </div>
              ))}
            </div>
          )}
        </>
      )}

      {/* 展会编辑 */}
      <Modal
        open={!!evEdit}
        title={evEdit?.id ? '编辑展会' : '新增展会'}
        onClose={() => setEvEdit(null)}
        footer={
          <>
            <Button variant="ghost" onClick={() => setEvEdit(null)}>取消</Button>
            <Button onClick={async () => {
              if (!evEdit) return
              if (!evEdit.name?.trim()) { toast.push('请填写展会名称', 'err'); return }
              if (!/^\d{4}-\d{2}-\d{2}$/.test(evEdit.date ?? '')) { toast.push('请选择开始日期', 'err'); return }
              const endD = evEdit.endDate || evEdit.date || ''
              if (endD < (evEdit.date ?? '')) { toast.push('结束日期不能早于开始日期', 'err'); return }
              try {
                await backendEvents.save({
                  id: evEdit.id,
                  name: evEdit.name.trim(),
                  date: evEdit.date ?? '',
                  endDate: evEdit.endDate || evEdit.date || '',
                  venue: evEdit.venue ?? '',
                  city: evEdit.city ?? '',
                  pricePerShot: (evEdit.pricePerShotCents ?? 3000) / 100,
                })
                toast.push('已保存')
                setEvEdit(null)
                loadShows()
              } catch (e) {
                toast.push((e as Error).message, 'err')
              }
            }}>保存</Button>
          </>
        }
      >
        {evEdit && (
          <>
            <Field label="展会名称" required>
              <Input value={evEdit.name ?? ''} onChange={(v) => setEvEdit({ ...evEdit, name: v })} placeholder="如 江城次元祭 2026" />
            </Field>
            <div className="form-2col" >
              <Field label="开始日期" required>
                <input
                  className="input"
                  type="date"
                  value={evEdit.date ?? ''}
                  onChange={(e) => setEvEdit({ ...evEdit, date: e.target.value })}
                />
              </Field>
              <Field label="结束日期" hint="当天结束就填同一天">
                <input
                  className="input"
                  type="date"
                  value={evEdit.endDate ?? evEdit.date ?? ''}
                  onChange={(e) => setEvEdit({ ...evEdit, endDate: e.target.value })}
                />
              </Field>
            </div>
            <Field label="每张单价（元）" required hint="场照总价 = 单价 × 张数，比如 30 元/张">
              <Input
                type="number"
                value={String((evEdit.pricePerShotCents ?? 3000) / 100)}
                onChange={(v) => setEvEdit({ ...evEdit, pricePerShotCents: Math.round((Number(v) || 0) * 100) })}
              />
            </Field>
            <div className="form-2col" >
              <Field label="城市">
                <Input value={evEdit.city ?? ''} onChange={(v) => setEvEdit({ ...evEdit, city: v })} />
              </Field>
              <Field label="场馆">
                <Input value={evEdit.venue ?? ''} onChange={(v) => setEvEdit({ ...evEdit, venue: v })} placeholder="如 武汉客厅 A馆" />
              </Field>
            </div>
            <div className="note">保存后会自动生成 17 个默认时段（9:30 起每 25 分钟一档），每个时段只接 1 组。</div>
          </>
        )}
      </Modal>

      {/* 时段编辑 */}
      <Modal
        open={!!slotEdit}
        title={slotEdit?.slotId ? '修改时段' : '新增时段'}
        onClose={() => setSlotEdit(null)}
        footer={
          <>
            <Button variant="ghost" onClick={() => setSlotEdit(null)}>取消</Button>
            <Button onClick={async () => {
              if (!slotEdit) return
              const total = Number(slotEdit.total)
              if (!Number.isFinite(total) || total <= 0) { toast.push('名额必须大于 0', 'err'); return }
              if (!slotEdit.slotId && !/^\d{1,2}:\d{2}\s*-\s*\d{1,2}:\d{2}$/.test(slotEdit.time)) {
                toast.push('时段格式应如 10:00-12:00', 'err')
                return
              }
              try {
                if (slotEdit.slotId) {
                  await backendEvents.updateSlot(slotEdit.slotId, { total, time: slotEdit.time })
                } else {
                  await backendEvents.addSlot(slotEdit.eventId,
                    { time: slotEdit.time, total, date: slotEdit.date })
                }
                toast.push('已保存')
                setSlotEdit(null)
                loadShows()
              } catch (e) {
                toast.push((e as Error).message, 'err')
              }
            }}>保存</Button>
          </>
        }
      >
        {slotEdit && (
          <>
            {!slotEdit.slotId && (
              <Field label="所属日期" required hint="可留空，默认落在展会首日">
                <Input
                  value={slotEdit.date ?? ''}
                  onChange={(v) => setSlotEdit({ ...slotEdit, date: v })}
                  placeholder="2027-01-01"
                />
              </Field>
            )}
            <Field label="时段" required hint="单个时间如 9:30，也可写区间 10:00-12:00">
              <Input
                value={slotEdit.time}
                onChange={(v) => setSlotEdit({ ...slotEdit, time: v })}
                placeholder="9:30 或 10:00-12:00"
              />
            </Field>
            <Field label="名额总数" required hint={slotEdit.slotId ? '改小会受已售数量限制' : ''}>
              <Input
                type="number"
                value={slotEdit.total}
                onChange={(v) => setSlotEdit({ ...slotEdit, total: v })}
              />
            </Field>
            <div className="note">
              剩余名额 = 总数 − 已售出。改总数时剩余会自动重算，不会被已售出的单子顶穿。
            </div>
          </>
        )}
      </Modal>

      {/* 正片详情 */}
      <Modal open={!!pDetail} title="正片预约详情" onClose={() => setPDetail(null)}
        footer={<>
          <Button variant="ghost" onClick={() => setPDetail(null)}>关闭</Button>
          {pDetail && !!pDetail.paidAt && pDetail.status !== 'cancelled' && (
            <Button variant="danger" onClick={() => refundOrder('photo', pDetail.id, pDetail.amount)}>
              退款
            </Button>
          )}
          <Button onClick={async () => {
            if (!pDetail) return
            await backendTrack2.setPhotoRemark(pDetail.id, pRemark)
            toast.push('备注已保存'); loadPhoto(); setPDetail(null)
          }}>保存备注</Button>
        </>}>
        {pDetail && (
          <>
            <div className="kv"><span className="k">订单号</span><span className="v code">{pDetail.orderNo}</span></div>
            <div className="kv"><span className="k">拍摄类型</span><span className="v">{pDetail.serviceName}</span></div>
            <div className="kv"><span className="k">客户</span><span className="v">{pDetail.contactName} · {pDetail.phone} · 微信 {pDetail.wechat || '—'}</span></div>
            <div className="kv"><span className="k">主题</span><span className="v">{pDetail.theme}</span></div>
            <div className="kv"><span className="k">场景</span><span className="v">{pDetail.scene === 'indoor' ? '棚拍' : pDetail.scene === 'outdoor' ? '外景' : '均可'}</span></div>
            <div className="kv"><span className="k">时间</span><span className="v">{whenText(pDetail)}</span></div>
            <div className="kv"><span className="k">服装 / 角色</span><span className="v">{pDetail.costume || '—'}</span></div>
            <div className="kv"><span className="k">参考样片</span><span className="v" style={{ maxWidth: 300 }}>{pDetail.referenceUrl || '—'}</span></div>
            <div className="kv"><span className="k">金额</span><span className="v gold">¥{pDetail.amount}</span></div>
            <Field label="后台备注"><Input value={pRemark} onChange={setPRemark} /></Field>
          </>
        )}
      </Modal>

      {/* 场照详情 */}
      <Modal open={!!eDetail} title="场照预约详情" onClose={() => setEDetail(null)}
        footer={<>
          <Button variant="ghost" onClick={() => setEDetail(null)}>关闭</Button>
          {eDetail && !!eDetail.paidAt && eDetail.status !== 'cancelled' && (
            <Button variant="danger" onClick={() => refundOrder('event', eDetail.id, eDetail.amount)}>
              退款
            </Button>
          )}
          <Button onClick={async () => {
            if (!eDetail) return
            await backendTrack2.setEventRemark(eDetail.id, eRemark)
            toast.push('备注已保存'); loadEvents(); setEDetail(null)
          }}>保存备注</Button>
        </>}>
        {eDetail && (
          <>
            <div className="kv"><span className="k">订单号</span><span className="v code">{eDetail.orderNo}</span></div>
            <div className="kv"><span className="k">凭证码</span><span className="v code">{eDetail.voucherCode}</span></div>
            <div className="kv"><span className="k">展会</span><span className="v">{eDetail.eventName}</span></div>
            <div className="kv"><span className="k">时段</span><span className="v">{eDetail.slotTime}</span></div>
            <div className="kv"><span className="k">QQ / CN</span><span className="v">{eDetail.contactName} · {eDetail.cosName}</span></div>
            <div className="kv"><span className="k">角色</span><span className="v">{eDetail.series || '—'}</span></div>
            <div className="kv"><span className="k">张数</span><span className="v">{eDetail.expectedShots} 张</span></div>
            <div className="kv"><span className="k">备注</span><span className="v">{eDetail.remark || '—'}</span></div>
            <div className="kv"><span className="k">金额</span><span className="v gold">¥{eDetail.amount}</span></div>
            <Field label="后台备注"><Input value={eRemark} onChange={setERemark} /></Field>
          </>
        )}
      </Modal>
    </div>
  )
}
