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
  deviceName: string
  osName: string
  deviceModel: string
  objectLabel: string
  detailText: string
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
  'auth.login': '登录',
  'auth.login_failed': '登录失败',
  'booking.create': '新建预约',
  'booking.update': '修改预约',
  'booking.collect': '预约收款',
  'studio.create': '新建影棚',
  'studio.update': '修改影棚',
  'studio.delete': '删除影棚',
  'show_event.create': '新建展会',
  'show_event.update': '修改展会',
  'show_event.delete': '删除展会',
  'show_event.show_slot': '调整时段',
  'show_slot.update': '修改时段',
  'show_slot.delete': '删除时段',
  'recharge_plan.create': '新建套餐',
  'recharge_plan.update': '修改套餐',
  'recharge_plan.delete': '删除套餐',
  'promotion.create': '新建活动',
  'promotion.update': '修改活动',
  'config.update': '修改系统配置',
  'member.create': '新建会员',
  'member.update': '修改会员',
  'staff.create': '新建员工',
  'staff.update': '修改员工',
  'dayclose.settle': '日结',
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
    // 对象与详情由后端统一转成中文业务描述（历史日志同样转换）
    { key: 'entity', title: '对象', render: (r) => <b>{r.objectLabel || '未知对象'}</b> },
    {
      key: 'detail', title: '详情',
      render: (r) => (
        <span className="muted fs12" style={{
          display: 'block', maxWidth: 420, overflow: 'hidden',
          textOverflow: 'ellipsis', whiteSpace: 'nowrap',
        }} title={r.detailText || ''}>
          {r.detailText || '未知操作'}
        </span>
      ),
    },
    { key: 'device', title: '设备', render: (r) => r.deviceName || '未知' },
    { key: 'os', title: '操作系统', render: (r) => r.osName || '未知' },
    { key: 'model', title: '机型', render: (r) => r.deviceModel || '未知' },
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
