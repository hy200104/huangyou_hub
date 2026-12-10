import { useCallback, useEffect, useState } from 'react'
import { Trash2 } from 'lucide-react'
import { backendMembers, toUser } from '../../services/backend'
import type { User } from '../../types'
import {
  Button, Empty, Input, Pagination, StatusTag,
  TableSkeleton,
} from '../../components/ui'
import { DataTable, type Column } from '../../components/Table'
import { Modal } from '../../components/Modal'
import { useToast } from '../../components/Toast'
import { useSelection } from '../../components/useSelection'
import { BatchBar } from '../../components/BatchBar'

export default function UserAdmin() {
  const toast = useToast()
  const [rows, setRows] = useState<
    (User & { timesBalance?: number; sourceLabel?: string })[] | null
  >(null)
  const [total, setTotal] = useState(0)
  const [page, setPage] = useState(1)
  const [keyword, setKeyword] = useState('')
  const [detail, setDetail] = useState<User | null>(null)
  const sel = useSelection(rows)

  const load = useCallback(() => {
    setRows(null)
    backendMembers.list({ keyword, page, pageSize: 10 })
      .then((r) => { setRows(r.items.map(toUser)); setTotal(r.total) })
      .catch(() => setRows([]))
  }, [keyword, page])

  useEffect(() => { load() }, [load])

  const removeOne = async (u: User, silent = false) => {
    try {
      await backendMembers.remove(u.id)
      if (!silent) toast.push(`已删除用户「${u.nickname}」`)
      return true
    } catch (e) {
      toast.push(`${u.nickname}：${(e as Error).message}`, 'err')
      return false
    }
  }

  const batchDelete = async () => {
    const targets = rows?.filter((r) => sel.selected.includes(r.id)) ?? []
    if (targets.length === 0) return
    if (!confirm(`确认删除选中的 ${targets.length} 个用户？有账目记录的会被拒绝。`)) return
    let ok = 0
    for (const t of targets) {
      if (await removeOne(t, true)) ok++
    }
    sel.clear()
    load()
    const failed = targets.length - ok
    toast.push(
      failed === 0 ? `已删除 ${ok} 个用户` : `成功 ${ok} 个，${failed} 个因有账目记录未删除`,
      failed === 0 ? 'ok' : 'err',
    )
  }

  const columns: Column<User & { timesBalance?: number; sourceLabel?: string }>[] = [
    { key: 'id', title: '用户 ID', render: (u) => <span className="code fs12">{u.id.slice(0, 10)}…</span> },
    { key: 'name', title: '昵称', render: (u) => <b>{u.nickname}</b> },
    { key: 'phone', title: '手机号', render: (u) => u.phone },
    {
      key: 'times', title: '剩余次数', align: 'right',
      render: (u) => <b className="gold">{u.timesBalance ?? 0} 次</b>,
    },
    { key: 'source', title: '注册通道/会员身份', render: (u) => u.sourceLabel || '未知' },
    { key: 'status', title: '状态', render: (u) => <StatusTag status={u.status} /> },
    { key: 'created', title: '注册时间', render: (u) => u.createdAt.slice(0, 10) },
    {
      key: 'op', title: '操作', render: (u) => (
        <div className="actions">
          <Button size="xs" variant="ghost" onClick={() => setDetail(u)}>详情</Button>
          <>
              <Button
                size="xs"
                variant="ghost"
                onClick={async () => {
                  // 只有「已禁用」才是启用；正常和已冻结都执行停用（冻结的会员要能一键恢复）
                  const toDisable = u.status !== 'disabled'
                  try {
                    await backendMembers.setStatus(u.id, toDisable ? 'frozen' : 'normal')
                    toast.push(toDisable ? '已停用（次数保留）' : '已启用')
                    load()
                  } catch (e) {
                    toast.push((e as Error).message, 'err')
                  }
                }}
              >
                {u.status !== 'disabled' ? '停用' : '启用'}
              </Button>
              <Button
                size="xs"
                variant="danger"
                onClick={async () => {
                  if (!confirm(`确认删除用户「${u.nickname}」？`)) return
                  if (await removeOne(u)) load()
                }}
              >
                <Trash2 size={12} /> 删除
              </Button>
          </>
        </div>
      ),
    },
  ]

  return (
    <div>
      <div className="filters">
        <div className="f" style={{ flex: 1 }}>
          <label>搜索</label>
          <Input value={keyword} onChange={(v) => { setKeyword(v); setPage(1) }} placeholder="昵称 / 手机号 / 用户 ID" />
        </div>
      </div>

      <BatchBar count={sel.selected.length} onClear={sel.clear}>
        <Button size="xs" variant="danger" onClick={batchDelete}>
          <Trash2 size={12} /> 批量删除
        </Button>
      </BatchBar>

      {rows === null ? <TableSkeleton rows={6} cols={6} /> : rows.length === 0
        ? <Empty text="没有符合条件的用户" />
        : (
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
      <Pagination page={page} pageSize={10} total={total} onChange={setPage} />

      

      <Modal open={!!detail} title="用户详情" onClose={() => setDetail(null)}>
        {detail && (
          <>
            <div className="kv"><span className="k">用户 ID</span><span className="v code">{detail.id}</span></div>
            <div className="kv"><span className="k">昵称</span><span className="v">{detail.nickname}</span></div>
            <div className="kv"><span className="k">手机号</span><span className="v">{detail.phone}</span></div>
            <div className="kv">
              <span className="k">剩余次数</span>
              <span className="v gold">{(detail as User & { timesBalance?: number }).timesBalance ?? 0} 次</span>
            </div>
            <div className="kv"><span className="k">注册时间</span><span className="v">{detail.createdAt.slice(0, 19).replace('T', ' ')}</span></div>
            <div className="kv"><span className="k">状态</span><span className="v"><StatusTag status={detail.status} /></span></div>
            <div className="note mt12">
              有充值或次数记录的会员不能删除，只能停用。停用只冻结登录，<b>剩余次数原样保留</b>，随时可以启用。
            </div>
          </>
        )}
      </Modal>
    </div>
  )
}
