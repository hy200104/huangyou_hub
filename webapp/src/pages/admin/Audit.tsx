import { useCallback, useEffect, useState } from 'react'
import { History } from 'lucide-react'
import { backendOps } from '../../services/backend'
import { Empty, Input, Pagination, TableSkeleton, Tag } from '../../components/ui'
import { DataTable, type Column } from '../../components/Table'

interface Row {
  id: string
  action: string
  entityType: string
  entityId: string
  staffName: string
  before: string | null
  after: string | null
  createdAt: string
}

const ACTION_TEXT: Record<string, string> = {
  'booking.settle': '核销',
  'booking.cancel': '取消预约',
  'booking.deposit_refund': '退还定金',
  'booking.deposit_forfeit': '没收定金',
  'booking.delete': '删除预约',
  'member.delete': '删除会员',
  'member.freeze': '停用会员',
  'member.unfreeze': '启用会员',
  'member.adjust_times': '调整次数',
  'member.self_recharge': '自助充值',
  'intake.delete': '删除登记',
}

const TONE: Record<string, 'ok' | 'coral' | 'gold' | 'info' | 'default'> = {
  'booking.settle': 'ok',
  'booking.deposit_refund': 'coral',
  'booking.deposit_forfeit': 'coral',
  'booking.delete': 'coral',
  'member.delete': 'coral',
  'member.freeze': 'gold',
  'member.unfreeze': 'ok',
  'member.adjust_times': 'info',
}

export default function Audit() {
  const [rows, setRows] = useState<Row[] | null>(null)
  const [total, setTotal] = useState(0)
  const [page, setPage] = useState(1)
  const [action, setAction] = useState('')
  const PAGE_SIZE = 20

  const load = useCallback(() => {
    setRows(null)
    backendOps.audit({ action, page, pageSize: PAGE_SIZE })
      .then((r) => { setRows(r.items); setTotal(r.total) })
      .catch(() => setRows([]))
  }, [action, page])
  useEffect(() => { load() }, [load])

  const columns: Column<Row>[] = [
    {
      key: 'action', title: '操作',
      render: (r) => <Tag tone={TONE[r.action] ?? 'default'}>{ACTION_TEXT[r.action] ?? r.action}</Tag>,
    },
    { key: 'staff', title: '操作人', render: (r) => r.staffName },
    { key: 'entity', title: '对象', render: (r) => <span className="code fs12">{r.entityType} · {r.entityId.slice(0, 8)}…</span> },
    {
      key: 'detail', title: '详情',
      render: (r) => (
        <span className="muted fs12" style={{ display: 'block', maxWidth: 380, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
          {r.after ?? r.before ?? '—'}
        </span>
      ),
    },
    { key: 'time', title: '时间', render: (r) => r.createdAt.slice(0, 19).replace('T', ' ') },
  ]

  return (
    <div>
      <div className="filters">
        <div className="f" style={{ flex: 1 }}>
          <label>按动作筛选</label>
          <Input value={action} onChange={(v) => { setAction(v); setPage(1) }}
            placeholder="如 refund / settle / delete" />
        </div>
        <div className="row" style={{ gap: 6, alignItems: 'center' }}>
          <History size={14} className="muted" />
          <span className="muted fs12">共 {total} 条</span>
        </div>
      </div>

      {rows === null ? <TableSkeleton rows={8} cols={5} /> : rows.length === 0
        ? <Empty text="没有符合条件的操作记录" />
        : <DataTable columns={columns} rows={rows} />}
      <Pagination page={page} pageSize={PAGE_SIZE} total={total} onChange={setPage} />
    </div>
  )
}
