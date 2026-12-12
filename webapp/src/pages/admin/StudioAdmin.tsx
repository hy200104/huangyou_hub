import { useCallback, useEffect, useState } from 'react'
import { CalendarRange, Download, Plus } from 'lucide-react'
import { SLOT_HOURS, slotLabel } from '../../services/util'
import {
  backendBooking, backendBookings, backendOps, backendStudios, backendUploads,
  toStudioBooking, type BackendBookingDetail, type BackendStudioAdmin,
} from '../../services/backend'
import { addDays, ymd } from '../../services/util'
import type { StudioBooking } from '../../types'
import {
  Button, Empty, Field, Input, Pagination, PAY_TEXT, Select, StatusTag, TableSkeleton,
} from '../../components/ui'
import { DataTable, type Column } from '../../components/Table'
import { Modal } from '../../components/Modal'
import { useToast } from '../../components/Toast'
import { useSelection } from '../../components/useSelection'
import { BatchBar } from '../../components/BatchBar'
import { csvDownload } from '../../services/util'

/** 操作按钮：字体颜色统一，依靠背景与边框色区分类别 */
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

const STATUS_OPTIONS = [
  { value: '', label: '全部状态' },
  { value: 'pending', label: '待确认' },
  { value: 'confirmed', label: '已确认' },
  { value: 'completed', label: '已完成' },
  { value: 'cancelled', label: '已取消' },
]

export default function StudioAdmin() {
  const toast = useToast()
  const [tab, setTab] = useState<'orders' | 'studios' | 'calendar'>('orders')


  // ---------- 订单 ----------
  const [rows, setRows] = useState<StudioBooking[] | null>(null)
  const [total, setTotal] = useState(0)
  const [page, setPage] = useState(1)
  const [keyword, setKeyword] = useState('')
  const [status, setStatus] = useState('')
  const [from, setFrom] = useState('')
  const [to, setTo] = useState('')
  const [detail, setDetail] = useState<StudioBooking | null>(null)
  const [settleId, setSettleId] = useState<string | null>(null)
  const [refundTarget, setRefundTarget] = useState<StudioBooking | null>(null)
  const [refundDecision, setRefundDecision] = useState<'refund' | 'forfeit'>('refund')
  const [refundReason, setRefundReason] = useState('')
  const [detailData, setDetailData] = useState<BackendBookingDetail | null>(null)
  const [settleMethod, setSettleMethod] = useState<'times' | 'cash'>('cash')
  const [timesNeeded, setTimesNeeded] = useState('1')
  const [cashInput, setCashInput] = useState('')
  const PAGE_SIZE = 8
  const sel = useSelection(rows)

  const loadOrders = useCallback(() => {
    setRows(null)
    const backendStatus = status === 'pending' ? 'pending_deposit'
      : status === 'completed' ? 'served' : status
    backendBookings.list({ keyword, status: backendStatus, from, to, page, pageSize: PAGE_SIZE })
      .then((res) => { setRows(res.items.map(toStudioBooking)); setTotal(res.total) })
      .catch(() => setRows([]))
  }, [keyword, status, from, to, page])

  useEffect(() => { if (tab === 'orders') loadOrders() }, [tab, loadOrders])

  // ---------- 影棚 ----------
  const [bStudios, setBStudios] = useState<BackendStudioAdmin[] | null>(null)
  const [bEditing, setBEditing] = useState<{
    id?: string; name: string; capacity: number; imageUrl?: string | null
    pricePerHour: number; areaSqm: number
    /** 新建时选的封面（dataURL），保存时一起提交 */
    coverData?: string | null
  } | null>(null)
  const [uploading, setUploading] = useState(false)
  const selStudio = useSelection<{ id: string }>(bStudios)

  const loadStudios = useCallback(() => {
    backendStudios.all().then((list) => {
      setBStudios(list)
    }).catch(() => setBStudios([]))
  }, [])
  useEffect(() => { loadStudios() }, [loadStudios])

  const pickImage = (file: File) => {
    if (!bEditing?.id) { toast.push('请先保存影棚，再上传封面', 'err'); return }
    if (file.size > 3 * 1024 * 1024) { toast.push('图片不能超过 3MB', 'err'); return }
    const reader = new FileReader()
    reader.onload = async () => {
      setUploading(true)
      try {
        const r = await backendUploads.studioCover(bEditing.id!, String(reader.result))
        toast.push('封面已上传')
        setBEditing((cur) => (cur ? { ...cur, imageUrl: r.url } : cur))
        loadStudios()
      } catch (e) {
        toast.push((e as Error).message, 'err')
      } finally {
        setUploading(false)
      }
    }
    reader.readAsDataURL(file)
  }

  const batchStudios = async (action: 'up' | 'down' | 'delete') => {
    const list: { id: string; name: string }[] =
      bStudios?.map((x) => ({ id: x.id, name: x.name })) ?? []
    const targets = list.filter((x) => selStudio.selected.includes(x.id))
    if (targets.length === 0) return
    if (action === 'delete' && !confirm(`确认删除选中的 ${targets.length} 个影棚？有预约的会被拒绝。`)) return

    let okCount = 0
    const failed: string[] = []
    for (const t of targets) {
      try {
        if (action === 'delete') await backendStudios.remove(t.id)
        else {
          const cur = bStudios?.find((x) => x.id === t.id)
          const wantActive = action === 'up'
          if ((cur?.status === 'active') !== wantActive) await backendStudios.toggle(t.id)
        }
        okCount++
      } catch (e) {
        failed.push(`${t.name}：${(e as Error).message}`)
      }
    }
    selStudio.clear()
    loadStudios()
    const label = action === 'up' ? '上架' : action === 'down' ? '下架' : '删除'
    toast.push(
      failed.length === 0
        ? `已${label} ${okCount} 个影棚`
        : `${label}成功 ${okCount} 个，失败 ${failed.length} 个：${failed[0]}`,
      failed.length === 0 ? 'ok' : 'err',
    )
  }

  // ---------- 日历 ----------
  const [calDate, setCalDate] = useState(ymd(new Date()))
  const [occ, setOcc] = useState<Record<string, string[]>>({})
  useEffect(() => {
    if (tab !== 'calendar' || !bStudios) return
    Promise.all(bStudios.map((st) =>
      backendBooking.busy(st.id, calDate).then((busy) => {
        const slots: string[] = []
        busy.forEach((b) => {
          const h1 = Number(b.start.slice(0, 2))
          const h2 = Number(b.end.slice(0, 2))
          for (let h = h1; h < h2; h++) slots.push(slotLabel(h))
        })
        return [st.id, slots] as [string, string[]]
      }).catch(() => [st.id, [] as string[]] as [string, string[]]),
    )).then((pairs) => setOcc(Object.fromEntries(pairs)))
  }, [tab, calDate, bStudios])

  // 只发 confirmed / cancelled：完成必须走核销，后端不再接受 status=served
  const changeStatus = async (b: StudioBooking, next: 'confirmed' | 'cancelled') => {
    await backendBookings.setStatus(b.id, next)
    toast.push(`订单 ${b.orderNo} 已更新为「${STATUS_OPTIONS.find((s) => s.value === next)?.label}」`)
    loadOrders()
    setDetail(null)
  }

  const openSettle = async (bookingId: string) => {
    setSettleId(bookingId)
    setDetailData(null)
    setTimesNeeded('1')
    setCashInput('')
    try {
      const d = await backendBooking.detail(bookingId)
      setDetailData(d)
      // 有定金的单只能走现金，否则默认次卡（会员）或现金
      // 下单选了会员卡就默认用次数核销，否则默认收现金
      const mustCash = d.depositPaidCents > 0
      const wantTimes = (d as { payMethod?: string }).payMethod === 'times_card'
      setSettleMethod(mustCash || d.memberName == null ? 'cash' : (wantTimes ? 'times' : 'cash'))
      // 默认扣「本单下单时冻结的档数」，店员可以改
      const held = d.timesHeld ?? 0
      setTimesNeeded(String(held > 0 ? held : 1))
      setCashInput((((d.listAmountCents - d.depositPaidCents) / 100)).toFixed(2))
    } catch (e) {
      toast.push((e as Error).message, 'err')
      setSettleId(null)
    }
  }

  const batchStatus = async (next: 'confirmed' | 'cancelled', label: string) => {
    const targets = rows?.filter((r) => sel.selected.includes(r.id)) ?? []
    if (targets.length === 0) return
    let ok = 0
    const failed: string[] = []
    for (const t of targets) {
      try {
        await backendBookings.setStatus(t.id, next)
        ok++
      } catch (e) {
        failed.push(`${t.orderNo}：${(e as Error).message}`)
      }
    }
    sel.clear()
    loadOrders()
    if (failed.length === 0) {
      toast.push(`已将 ${ok} 单标记为「${label}」`)
    } else {
      toast.push(`成功 ${ok} 单，失败 ${failed.length} 单。${failed[0]}`, 'err')
    }
  }

  const exportCsv = () => {
    if (!rows) return
    csvDownload('影棚预约订单.csv', [
      ['订单号', '客户', '手机号', '棚名', '日期', '时段', '时长', '金额', '支付方式', '状态', '创建时间'],
      ...rows.map((r) => [
        r.orderNo, r.contactName, r.phone, r.studioName, r.date,
        r.slots.join(' '), r.hours, r.amount, PAY_TEXT[r.payMethod],
        STATUS_OPTIONS.find((s) => s.value === r.status)?.label ?? r.status,
        r.createdAt.slice(0, 19).replace('T', ' '),
      ]),
    ])
    toast.push('已导出 CSV')
  }

  const columns: Column<StudioBooking>[] = [
    { key: 'no', title: '订单号', render: (r) => <span className="code fs13">{r.orderNo}</span> },
    { key: 'cust', title: '客户', render: (r) => <div>{r.contactName}<div className="muted fs12">{r.phone}</div></div> },
    { key: 'studio', title: '影棚', render: (r) => r.studioName },
    { key: 'date', title: '日期', render: (r) => r.date },
    { key: 'slot', title: '时段', render: (r) => `${r.slots[0]}—${r.slots[r.slots.length - 1]}` },
    { key: 'hours', title: '时长', align: 'right', render: (r) => `${r.hours}h` },
    { key: 'amount', title: '金额', align: 'right', render: (r) => <b className="gold">¥{r.amount}</b> },
    { key: 'pay', title: '支付', render: (r) => PAY_TEXT[r.payMethod] },
    { key: 'status', title: '状态', render: (r) => <StatusTag status={r.status} /> },
    { key: 'time', title: '创建时间', render: (r) => r.createdAt.slice(5, 16).replace('T', ' ') },
    {
      key: 'op', title: '操作', render: (r) => (
        <div className="actions">
          <OpBtn tone="detail" label="详情" onClick={() => setDetail(r)} />
          {r.status === 'pending' && (
            <>
              <OpBtn tone="ok" label="确认" onClick={() => changeStatus(r, 'confirmed')} />
              <OpBtn tone="danger" label="取消" onClick={async () => {
                if (!window.confirm('确认取消这单？')) return
                await changeStatus(r, 'cancelled')
              }} />
            </>
          )}
          {r.status === 'confirmed' && (
            <>
              <OpBtn tone="ok" label="完成" onClick={() => openSettle(r.id)} />
              <OpBtn tone="danger" label="取消" onClick={async () => {
                if (!window.confirm('确认取消这单？')) return
                await changeStatus(r, 'cancelled')
              }} />
            </>
          )}
        </div>
      ),
    },
  ]

  return (
    <div>
      <div className="tabs">
        <button className={tab === 'orders' ? 'on' : ''} onClick={() => setTab('orders')}>预约订单</button>
        <button className={tab === 'studios' ? 'on' : ''} onClick={() => setTab('studios')}>摄影棚管理</button>
        <button className={tab === 'calendar' ? 'on' : ''} onClick={() => setTab('calendar')}>占用日历</button>
      </div>

      {/* ============ 订单 ============ */}
      {tab === 'orders' && (
        <>
          <div className="filters">
            <div className="f" style={{ flex: 1 }}>
              <label>搜索</label>
              <Input value={keyword} onChange={(v) => { setKeyword(v); setPage(1) }}
                placeholder="订单号 / 客户 / 手机号 / 棚名" />
            </div>
            <div className="f">
              <label>状态</label>
              <Select value={status} onChange={(v) => { setStatus(v); setPage(1) }} options={STATUS_OPTIONS} />
            </div>
            <div className="f">
              <label>开始日期</label>
              <input className="input" type="date" value={from} onChange={(e) => { setFrom(e.target.value); setPage(1) }} />
            </div>
            <div className="f">
              <label>结束日期</label>
              <input className="input" type="date" value={to} onChange={(e) => { setTo(e.target.value); setPage(1) }} />
            </div>
            <Button variant="ghost" size="sm" onClick={exportCsv}><Download size={14} /> 导出 CSV</Button>
          </div>

          <BatchBar count={sel.selected.length} onClear={sel.clear}>
            <Button size="xs" onClick={() => batchStatus('confirmed', '已确认')}>批量确认</Button>
            <Button
              size="xs"
              onClick={() => {
                if (sel.selected.length !== 1) {
                  toast.push('核销需逐单确认，请选择单条', 'err')
                  return
                }
                openSettle(sel.selected[0])
              }}
            >批量完成</Button>
            <Button size="xs" variant="danger" onClick={() => batchStatus('cancelled', '已取消')}>
              批量取消
            </Button>
          </BatchBar>

          {rows === null ? <TableSkeleton rows={6} cols={7} /> : rows.length === 0 ? (
            <Empty text="没有符合条件的订单" />
          ) : (
            <DataTable
              columns={columns}
              rows={rows}
              selection={{
                isSelected: sel.isSelected,
                toggle: sel.toggle,
                toggleAll: sel.toggleAll,
                allSelected: rows.length > 0 && sel.selected.length === rows.length,
              }}
            />
          )}
          <Pagination page={page} pageSize={PAGE_SIZE} total={total} onChange={setPage} />
        </>
      )}

      {/* ============ 影棚 ============ */}
      {tab === 'studios' && (
        <>

          <div className="row-between mb16">
            <div className="sub">共 {bStudios?.length ?? 0} 个影棚，下架后用户端不再展示。</div>
            <Button size="sm" onClick={() => setBEditing({ name: '', capacity: 2, pricePerHour: 150, areaSqm: 0 })}>
              <Plus size={14} /> 新增影棚
            </Button>
          </div>

          <BatchBar count={selStudio.selected.length} onClear={selStudio.clear}>
            <Button size="xs" onClick={() => batchStudios('up')}>批量上架</Button>
            <Button size="xs" onClick={() => batchStudios('down')}>批量下架</Button>
            <Button size="xs" variant="danger" onClick={() => batchStudios('delete')}>批量删除</Button>
          </BatchBar>

          {bStudios === null ? <TableSkeleton rows={4} cols={5} /> : bStudios.length === 0 ? (
            <Empty text="还没有影棚" />
          ) : (
            <div className="table-wrap">
              <table className="tbl">
                <thead>
                  <tr>
                    <th style={{ width: 40 }}>
                      <input
                        type="checkbox"
                        aria-label="全选"
                        checked={bStudios.length > 0 && selStudio.selected.length === bStudios.length}
                        onChange={selStudio.toggleAll}
                        style={{ width: 15, height: 15, accentColor: '#E0B060' }}
                      />
                    </th>
                    <th>封面</th><th>影棚</th><th>风格</th><th className="num">面积</th>
                    <th className="num">容纳</th><th className="num">单价</th><th>状态</th><th>操作</th>
                  </tr>
                </thead>
                <tbody>
                  {bStudios.map((st) => (
                    <tr
                      key={st.id}
                      style={selStudio.isSelected(st.id) ? { background: 'rgba(224,176,96,.06)' } : undefined}
                    >
                      <td data-label="选择">
                        <input
                          type="checkbox"
                          aria-label="选择该行"
                          checked={selStudio.isSelected(st.id)}
                          onChange={() => selStudio.toggle(st.id)}
                          style={{ width: 15, height: 15, accentColor: '#E0B060' }}
                        />
                      </td>
                      <td data-label="封面">
                        {st.imageUrl
                          ? <img
                              src={st.imageUrl}
                              alt={st.name}
                              style={{ width: 64, height: 44, objectFit: 'cover', borderRadius: 8, display: 'block' }}
                            />
                          : <div
                              style={{
                                width: 64, height: 44, borderRadius: 8,
                                background: `linear-gradient(135deg, ${st.coverFrom ?? '#2A2F3A'}, ${st.coverTo ?? '#12151C'})`,
                              }}
                            />}
                      </td>
                      <td data-label="影棚"><b>{st.name}</b></td>
                      <td data-label="风格">
                      </td>
                      <td data-label="面积" className="num">{st.areaSqm ?? '—'} ㎡</td>
                      <td data-label="容纳" className="num">{st.capacity} 人</td>
                      <td data-label="单价" className="num">¥{((st.pricePerHourCents ?? 0) / 100).toFixed(0)}/h</td>
                      <td data-label="状态">
                        {st.status === 'active'
                          ? <span className="tag tag-ok">上架</span>
                          : <span className="tag">下架</span>}
                      </td>
                      <td data-label="操作">
                        <div className="actions">
                          <Button size="xs" variant="ghost"
                            onClick={() => setBEditing({
                              id: st.id, name: st.name, capacity: st.capacity,
                              imageUrl: st.imageUrl,
                              pricePerHour: (st.pricePerHourCents ?? 0) / 100,
                              areaSqm: st.areaSqm ?? 0,
                            })}>
                            编辑
                          </Button>
                          <Button size="xs" variant="ghost"
                            onClick={async () => { await backendStudios.toggle(st.id); loadStudios() }}>
                            {st.status === 'active' ? '下架' : '上架'}
                          </Button>
                          <Button size="xs" variant="danger"
                            onClick={async () => {
                              if (!confirm(`确认删除「${st.name}」？`)) return
                              try {
                                await backendStudios.remove(st.id)
                                toast.push('已删除')
                                loadStudios()
                              } catch (e) {
                                toast.push((e as Error).message, 'err')
                              }
                            }}>删除</Button>
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </>
      )}

      {/* ============ 日历 ============ */}
      {tab === 'calendar' && (
        <>
          <div className="filters">
            <div className="f">
              <label>日期</label>
              <input className="input" type="date" value={calDate} onChange={(e) => setCalDate(e.target.value)} />
            </div>
            <div className="row" style={{ gap: 6 }}>
              <Button size="sm" variant="ghost" onClick={() => setCalDate(ymd(addDays(-1)))}>前一天</Button>
              <Button size="sm" variant="ghost" onClick={() => setCalDate(ymd(new Date()))}>今天</Button>
              <Button size="sm" variant="ghost" onClick={() => setCalDate(ymd(addDays(1)))}>后一天</Button>
            </div>
            <div className="spacer" />
            <span className="muted fs12 row" style={{ gap: 6 }}>
              <CalendarRange size={14} /> 高亮为已被占用时段
            </span>
          </div>

          <div className="table-wrap">
            <table className="tbl">
              <thead>
                <tr>
                  <th style={{ width: 150 }}>影棚 \ 时段</th>
                  {SLOT_HOURS.map((h) => <th key={h} className="num">{slotLabel(h)}</th>)}
                </tr>
              </thead>
              <tbody>
                {(bStudios ?? []).map((s) => (
                  <tr key={s.id}>
                    <td data-label="影棚"><b>{s.name}</b></td>
                    {SLOT_HOURS.map((h) => {
                      const taken = (occ[s.id] ?? []).includes(slotLabel(h))
                      return (
                        <td key={h} className="num" data-label={slotLabel(h)}>
                          <div
                            style={{
                              height: 26, borderRadius: 6,
                              background: taken ? 'rgba(224,176,96,.32)' : 'rgba(255,255,255,.03)',
                              border: taken ? '1px solid rgba(224,176,96,.5)' : '1px solid transparent',
                              display: 'flex', alignItems: 'center', justifyContent: 'center',
                              fontSize: 11, color: taken ? '#E0B060' : 'transparent',
                            }}
                          >
                            {taken ? '占用' : '·'}
                          </div>
                        </td>
                      )
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}

      {/* 订单详情 */}
      <Modal
        open={!!detail}
        title="订单详情"
        onClose={() => setDetail(null)}
        footer={<Button variant="ghost" onClick={() => setDetail(null)}>关闭</Button>}
      >
        {detail && (
          <>
            <div className="kv"><span className="k">订单号</span><span className="v code">{detail.orderNo}</span></div>
            <div className="kv"><span className="k">影棚</span><span className="v">{detail.studioName}</span></div>
            <div className="kv"><span className="k">客户</span><span className="v">{detail.contactName} · {detail.phone}</span></div>
            <div className="kv"><span className="k">日期</span><span className="v">{detail.date}</span></div>
            <div className="kv"><span className="k">时段</span><span className="v">{detail.slots.join('、')}</span></div>
            <div className="kv"><span className="k">人数 / 用途</span><span className="v">{detail.people} 人 · {detail.purpose}</span></div>
            <div className="kv"><span className="k">金额</span><span className="v gold">¥{detail.amount.toFixed(2)}</span></div>
            <div className="kv"><span className="k">支付方式</span><span className="v">{PAY_TEXT[detail.payMethod]}{detail.balanceUsed > 0 ? `（余额 ¥${detail.balanceUsed}）` : ''}</span></div>
            <div className="kv"><span className="k">客户备注</span><span className="v">{detail.remark || '—'}</span></div>
            <div className="kv"><span className="k">状态</span><span className="v"><StatusTag status={detail.status} /></span></div>
            <div className="kv"><span className="k">后台备注</span><span className="v">{detail.adminRemark || '—'}</span></div>
            <div className="note mt12">后台备注需服务端提供接口，当前只能查看，无法修改。</div>

            <div className="note mt12">
              需要退定金？关掉这个弹窗，在订单行点「退定金」。
            </div>
          </>
        )}
      </Modal>

      {/* 核销 */}
      <Modal
        open={!!settleId}
        title="核销"
        onClose={() => setSettleId(null)}
        footer={
          <>
            <Button variant="ghost" onClick={() => setSettleId(null)}>取消</Button>
            <Button
              disabled={!detailData}
              onClick={async () => {
                if (!settleId || !detailData) return
                try {
                  const r = await backendBooking.settle(settleId, settleMethod === 'times'
                    ? { method: 'times', timesNeeded: Number(timesNeeded) || 0 }
                    : { method: 'cash', cash: Number(cashInput) || 0, channel: 'wechat' })
                  toast.push(r.method === 'times'
                    ? `次卡核销：扣 ${r.timesUsed} 次（折抵 ¥${(r.timesValueCents / 100).toFixed(2)}），不计入营业额`
                    : `现金核销：收 ¥${((r.cashAmountCents + r.depositAppliedCents) / 100).toFixed(2)}（含定金 ¥${(r.depositAppliedCents / 100).toFixed(2)}），营业额 ¥${(r.revenueCents / 100).toFixed(2)}`)
                  setSettleId(null)
                  loadOrders()
                } catch (e) {
                  toast.push((e as Error).message, 'err')
                }
              }}
            >确认核销</Button>
          </>
        }
      >
        {!detailData ? (
          <div className="sk" style={{ height: 140 }} />
        ) : (
          <>
            <div className="kv"><span className="k">订单号</span><span className="v code">{detailData.orderNo}</span></div>
            <div className="kv"><span className="k">影棚 / 时段</span><span className="v">{detailData.studioName} · {detailData.startAt.slice(11, 16)}—{detailData.endAt.slice(11, 16)}</span></div>
            <div className="kv"><span className="k">客户</span><span className="v">{detailData.customerName} · {detailData.customerPhone}</span></div>
            <div className="kv"><span className="k">会员</span><span className="v">{detailData.memberName ?? '非会员（不能用次数）'}</span></div>
            <div className="kv"><span className="k">总价</span><span className="v gold">¥{(detailData.listAmountCents / 100).toFixed(2)}</span></div>
            <div className="kv"><span className="k">已收定金</span><span className="v">¥{(detailData.depositPaidCents / 100).toFixed(2)}</span></div>
            <div className="kv"><span className="k">可用次数</span><span className="v">{detailData.timesBalance} 次</span></div>

            {detailData.settled ? (
              <div className="note mt12">该预约已核销，不能重复操作。</div>
            ) : (
              <>
                <Field label="核销方式" required hint="二选一：扣次数 或 收现金，不能混用">
                  <Select
                    value={settleMethod}
                    onChange={(v) => {
                      const m = v as 'times' | 'cash'
                      setSettleMethod(m)
                      if (m === 'cash') {
                        setCashInput(((detailData.listAmountCents - detailData.depositPaidCents) / 100).toFixed(2))
                      }
                    }}
                    options={[
                      {
                        value: 'times',
                        label: detailData.memberName
                          ? `用次数核销（可用 ${detailData.timesBalance} 次）`
                          : '用次数核销（该单未绑定会员）',
                      },
                      { value: 'cash', label: '收现金核销' },
                    ]}
                  />
                </Field>

                {settleMethod === 'times' ? (
                  <>
                    {detailData.depositPaidCents > 0 && (
                      <div className="note danger mb12">
                        该单已收定金 ¥{(detailData.depositPaidCents / 100).toFixed(2)}，
                        次卡核销不能与定金混用，请先退定金或改用现金核销。
                      </div>
                    )}
                    {detailData.memberName == null && (
                      <div className="note danger mb12">该预约没有绑定会员，无法扣次数。</div>
                    )}
                    {detailData.timesHeld > 0 && Number(timesNeeded) < detailData.timesHeld && (
                      <div className="note danger mb12">
                        这单下单时冻结了 <b>{detailData.timesHeld} 次</b>，现在只扣 {timesNeeded || 0} 次，
                        等于少收钱。确认要这样核销吗？
                      </div>
                    )}
                    <Field label="扣几次" required
                      hint={`本单冻结 ${detailData.timesHeld} 次 · 最多可用 ${detailData.timesBalance} 次`}>
                      <Input
                        type="number"
                        value={timesNeeded}
                        onChange={setTimesNeeded}
                      />
                    </Field>
                    <div className="note">
                      次卡核销<strong>不计入营业额</strong>（钱在充值时已收），只记录消耗次数；
                      单价见下方批次。
                      {detailData.batches.length > 0 && (
                        <div className="mt8">
                          当前批次单次价值：
                          {detailData.batches.map((b) => `¥${(b.unitValueCents / 100).toFixed(0)}`).join(' / ')}
                        </div>
                      )}
                    </div>
                  </>
                ) : (
                  <>
                    <Field label="收现金（元）" required hint="已收定金会自动抵扣，这里填尾款">
                      <Input type="number" value={cashInput} onChange={setCashInput} />
                    </Field>
                    <div className="note">
                      总价 ¥{(detailData.listAmountCents / 100).toFixed(2)}
                      {detailData.depositPaidCents > 0 && ` · 已收定金 ¥${(detailData.depositPaidCents / 100).toFixed(2)}`}
                      {` · 本次应收 ¥${((detailData.listAmountCents - detailData.depositPaidCents) / 100).toFixed(2)}`}
                    </div>
                  </>
                )}
              </>
            )}
          </>
        )}
      </Modal>

      {/* 定金退还 / 没收 */}
      <Modal
        open={!!refundTarget}
        title={`处理定金 · ${refundTarget?.orderNo ?? ''}`}
        onClose={() => setRefundTarget(null)}
        footer={
          <>
            <Button variant="ghost" onClick={() => setRefundTarget(null)}>取消</Button>
            <Button
              variant={refundDecision === 'forfeit' ? 'danger' : 'primary'}
              onClick={async () => {
                if (!refundTarget) return
                const label = refundDecision === 'refund' ? '退还' : '没收'
                if (!confirm(`确认${label}定金 ¥${(refundTarget.depositPaid ?? 0).toFixed(2)}？预约会被置为已取消。`)) return
                try {
                  const r = await backendOps.refund(refundTarget.id, refundDecision, refundReason)
                  toast.push(`已${label}定金 ¥${(r.amountCents / 100).toFixed(2)}`)
                  setRefundTarget(null)
                  loadOrders()
                } catch (e) {
                  toast.push((e as Error).message, 'err')
                }
              }}
            >
              确认{refundDecision === 'refund' ? '退还' : '没收'}
            </Button>
          </>
        }
      >
        {refundTarget && (
          <>
            <div className="kv"><span className="k">订单号</span><span className="v code">{refundTarget.orderNo}</span></div>
            <div className="kv"><span className="k">客户</span><span className="v">{refundTarget.contactName} · {refundTarget.phone}</span></div>
            <div className="kv">
              <span className="k">已收定金</span>
              <span className="v gold">¥{(refundTarget.depositPaid ?? 0).toFixed(2)}</span>
            </div>
            <Field label="处理方式" required>
              <Select
                value={refundDecision}
                onChange={(v) => setRefundDecision(v as 'refund' | 'forfeit')}
                options={[
                  { value: 'refund', label: '全额退还定金' },
                  { value: 'forfeit', label: '没收定金（客户违约）' },
                ]}
              />
            </Field>
            <Field label="原因" hint="会写入操作日志">
              <Input value={refundReason} onChange={setRefundReason} placeholder="如：客户提前 3 天改期" />
            </Field>
            <div className="note">
              定金 7 天内可退（含第 7 天）。这里不做日期拦截，由店员按政策判断。
            </div>
          </>
        )}
      </Modal>

      {/* 影棚编辑（真实后端） */}
      <Modal
        open={!!bEditing}
        title={bEditing?.id ? '编辑影棚' : '新增影棚'}
        onClose={() => setBEditing(null)}
        footer={
          <>
            <Button variant="ghost" onClick={() => setBEditing(null)}>取消</Button>
            <Button onClick={async () => {
              if (!bEditing) return
              if (!bEditing.name.trim()) { toast.push('请填写影棚名称', 'err'); return }
              try {
                await backendStudios.save({
                  id: bEditing.id,
                  name: bEditing.name.trim(),
                  capacity: bEditing.capacity,
                  pricePerHour: bEditing.pricePerHour,
                  areaSqm: bEditing.areaSqm,
                  cover: bEditing.coverData ?? '',
                })
                toast.push('已保存')
                setBEditing(null)
                loadStudios()
              } catch (e) {
                toast.push((e as Error).message, 'err')
              }
            }}>保存</Button>
          </>
        }
      >
        {bEditing && (
          <>
            <Field label="影棚名称" required>
              <Input value={bEditing.name} onChange={(v) => setBEditing({ ...bEditing, name: v })} />
            </Field>
            <div className="form-2col" >
              <Field label="可容纳人数" required>
                <Input type="number" value={String(bEditing.capacity)}
                  onChange={(v) => setBEditing({ ...bEditing, capacity: Number(v) || 0 })} />
              </Field>
              <Field label="面积（㎡）">
                <Input type="number" value={String(bEditing.areaSqm)}
                  onChange={(v) => setBEditing({ ...bEditing, areaSqm: Number(v) || 0 })} />
              </Field>
              <Field label="单价（元/小时）" required hint="按 2 小时一档计价">
                <Input type="number" value={String(bEditing.pricePerHour)}
                  onChange={(v) => setBEditing({ ...bEditing, pricePerHour: Number(v) || 0 })} />
              </Field>
            </div>

            <Field label="封面预览图" hint="JPG / PNG / WebP，不超过 3MB">
              <div className="row" style={{ gap: 14, alignItems: 'center' }}>
                <div
                  style={{
                    width: 120, height: 80, borderRadius: 10, overflow: 'hidden', flexShrink: 0,
                    background: 'rgba(255,255,255,.05)',
                    display: 'flex', alignItems: 'center', justifyContent: 'center',
                  }}
                >
                  {bEditing.imageUrl
                    ? <img src={bEditing.imageUrl} alt="封面" style={{ width: '100%', height: '100%', objectFit: 'cover' }} />
                    : <span className="muted fs12">暂无图片</span>}
                </div>
                <div>
                  <input
                    type="file"
                    accept="image/png,image/jpeg,image/webp"
                    disabled={uploading}
                    onChange={(e) => {
                      const f = e.target.files?.[0]
                      e.target.value = ''
                      if (!f) return
                      if (f.size > 3 * 1024 * 1024) { toast.push('图片不能超过 3MB', 'err'); return }
                      if (bEditing.id) {
                        // 已存在的影棚：直接传到服务器
                        pickImage(f)
                        return
                      }
                      // 新建：先读成 dataURL 预览，保存时随表单一起提交
                      const reader = new FileReader()
                      reader.onload = () => setBEditing({
                        ...bEditing,
                        coverData: String(reader.result),
                        imageUrl: String(reader.result),
                      })
                      reader.readAsDataURL(f)
                    }}
                    style={{ fontSize: 13 }}
                  />
                  {!bEditing.id && (
                    <div className="muted fs12 mt8">选好的图片会跟影棚一起保存</div>
                  )}
                  {uploading && <div className="muted fs12 mt8">上传中…</div>}
                </div>
              </div>
            </Field>
            <div className="note">
              每个影棚的价格在新建/编辑弹窗里单独设置。
            </div>
          </>
        )}
      </Modal>

    </div>
  )
}
