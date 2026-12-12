import { useCallback, useEffect, useState } from 'react'
import { Coins, Download, Plus, Users, Wallet } from 'lucide-react'
import {
  backendMemberAdmin, backendMembers,
  type BackendPlanAdmin, type BackendRechargeRow,
} from '../../services/backend'
import { toUser } from '../../services/backend'
import type { User } from '../../types'
import {
  Button, CHANNEL_TEXT, Empty, Field, Input, Pagination, Select,
  StatusTag, TableSkeleton,
} from '../../components/ui'
import { DataTable, type Column } from '../../components/Table'
import { Modal } from '../../components/Modal'
import { useToast } from '../../components/Toast'
import { csvDownload } from '../../services/util'

const CHANNEL_OPTIONS = [
  { value: '', label: '全部方式' },
  { value: 'wechat', label: '微信支付' },
  { value: 'alipay', label: '支付宝' },
  { value: 'cash', label: '现金' },
]
const STATUS_OPTIONS = [
  { value: '', label: '全部状态' },
  { value: 'paid', label: '已支付' },
  { value: 'pending', label: '待支付' },
  { value: 'revoked', label: '已撤销' },
]

type MemberRow = User & { timesBalance?: number }

export default function MemberAdmin() {
  const toast = useToast()
  const [tab, setTab] = useState<'members' | 'records' | 'pending' | 'plans'>('members')

  // ---- 统计 ----
  const [stats, setStats] = useState<{
    todayAmountCents: number; monthAmountCents: number
    totalAmountCents: number; paidMembers: number
  } | null>(null)

  // ---- 会员 ----
  const [members, setMembers] = useState<MemberRow[] | null>(null)
  const [mTotal, setMTotal] = useState(0)
  const [mPage, setMPage] = useState(1)
  const [mKeyword, setMKeyword] = useState('')
  const [detail, setDetail] = useState<User | null>(null)
  const [creating, setCreating] = useState(false)
  const [newMember, setNewMember] = useState({ name: '', phone: '', note: '', pin: '' })
  const [pinTarget, setPinTarget] = useState<User | null>(null)
  const [pinValue, setPinValue] = useState('')
  const [rechargeTarget, setRechargeTarget] = useState<User | null>(null)
  /** 每次打开充值弹窗生成一次，后端凭它防双击重复落单 */
  const [rechargeReqId, setRechargeReqId] = useState('')
  const [recharging, setRecharging] = useState(false)
  const [planId, setPlanId] = useState('')
  const [customPay, setCustomPay] = useState('')
  const [customTimes, setCustomTimes] = useState('')
  const [channel, setChannel] = useState('wechat')
  const [adjustTarget, setAdjustTarget] = useState<User | null>(null)
  const [adjustDelta, setAdjustDelta] = useState('')
  const [adjustWhy, setAdjustWhy] = useState('')

  // ---- 充值记录 ----
  const [records, setRecords] = useState<BackendRechargeRow[] | null>(null)
  const [rTotal, setRTotal] = useState(0)
  const [rPage, setRPage] = useState(1)
  const [rKeyword, setRKeyword] = useState('')
  const [rFrom, setRFrom] = useState('')
  const [rTo, setRTo] = useState('')
  const [rChannel, setRChannel] = useState('')
  const [rStatus, setRStatus] = useState('')
  const [rDetail, setRDetail] = useState<BackendRechargeRow | null>(null)

  const loadStats = useCallback(() => {
    backendMemberAdmin.stats().then(setStats).catch(() => {})
  }, [])
  const loadMembers = useCallback(() => {
    setMembers(null)
    backendMembers.list({ keyword: mKeyword, page: mPage, pageSize: 8 })
      .then((r) => { setMembers(r.items.map(toUser)); setMTotal(r.total) })
      .catch(() => setMembers([]))
  }, [mKeyword, mPage])
  const loadRecords = useCallback(() => {
    setRecords(null)
    backendMemberAdmin.recharges({
      keyword: rKeyword, from: rFrom, to: rTo,
      channel: rChannel, status: rStatus, page: rPage, pageSize: 8,
    }).then((r) => { setRecords(r.items); setRTotal(r.total) }).catch(() => setRecords([]))
  }, [rKeyword, rFrom, rTo, rChannel, rStatus, rPage])
  // 充值套餐配置
  const [planEdit, setPlanEdit] = useState<{
    id?: string; name: string; pay: number; times: number; months: number
  } | null>(null)

  // 待确认充值：顾客已付款、等店员核对
  const [pendingOrders, setPendingOrders] = useState<Awaited<ReturnType<typeof backendMemberAdmin.rechargeOrders>>>([])
  const loadPending = useCallback(() => {
    backendMemberAdmin.rechargeOrders('pending').then(setPendingOrders).catch(() => setPendingOrders([]))
  }, [])
  useEffect(() => { loadPending() }, [loadPending])

  // 充值弹窗要用到「当前上架套餐」下拉
  const [plans, setPlans] = useState<BackendPlanAdmin[]>([])
  const loadPlans = useCallback(() => {
    backendMemberAdmin.plans().then(setPlans).catch(() => setPlans([]))
  }, [])
  useEffect(() => { loadStats(); loadPlans() }, [loadStats, loadPlans])
  useEffect(() => { loadMembers() }, [loadMembers])
  useEffect(() => { loadRecords() }, [loadRecords])

  const memberColumns: Column<MemberRow>[] = [
    { key: 'id', title: '会员 ID', render: (u) => <span className="code fs12">{u.id.slice(0, 10)}…</span> },
    { key: 'name', title: '姓名', render: (u) => <b>{u.nickname}</b> },
    { key: 'phone', title: '手机号', render: (u) => u.phone },
    { key: 'times', title: '剩余次数', align: 'right', render: (u) => <b className="gold">{u.timesBalance ?? 0} 次</b> },
    { key: 'status', title: '状态', render: (u) => <StatusTag status={u.status} /> },
    {
      key: 'op', title: '操作', render: (u) => (
        <div className="actions">
          <Button size="xs" variant="ghost" onClick={() => setDetail(u)}>详情</Button>
          <Button size="xs" onClick={() => {
            setRechargeTarget(u); setPlanId(''); setCustomPay(''); setCustomTimes('')
            setRechargeReqId(crypto.randomUUID())
          }}>充值</Button>
          <Button size="xs" variant="ghost" onClick={() => { setAdjustTarget(u); setAdjustDelta(''); setAdjustWhy('') }}>调次数</Button>
          <Button size="xs" variant="ghost" onClick={() => { setPinTarget(u); setPinValue('') }}>取件码</Button>
          <Button
            size="xs"
            variant="ghost"
            onClick={async () => {
              // 只有「已禁用」才是启用；正常和已冻结都执行停用（冻结的会员要能一键恢复）
              const toDisable = u.status !== 'disabled'
              try {
                await backendMembers.setStatus(u.id, toDisable ? 'frozen' : 'normal')
                toast.push(toDisable ? '已停用（次数保留）' : '已启用')
                loadMembers()
              } catch (e) { toast.push((e as Error).message, 'err') }
            }}
          >
            {u.status !== 'disabled' ? '停用' : '启用'}
          </Button>
          <Button
            size="xs"
            variant="danger"
            onClick={async () => {
              if (!confirm(`确认删除会员「${u.nickname}」？有充值记录的会被拒绝。`)) return
              try {
                await backendMembers.remove(u.id)
                toast.push('已删除')
                loadMembers(); loadStats()
              } catch (e) { toast.push((e as Error).message, 'err') }
            }}
          >
            删除
          </Button>
        </div>
      ),
    },
  ]

  const recordColumns: Column<BackendRechargeRow>[] = [
    { key: 'no', title: '充值单号', render: (r) => <span className="code fs13">{r.orderNo}</span> },
    { key: 'user', title: '会员', render: (r) => <div>{r.memberName}<div className="muted fs12">{r.memberPhone}</div></div> },
    { key: 'amount', title: '充值', align: 'right', render: (r) => `¥${(r.payCents / 100).toFixed(2)}` },
    { key: 'times', title: '次数', align: 'right', render: (r) => <b className="gold">+{r.totalTimes} 次</b> },
    { key: 'unit', title: '单次价值', align: 'right', render: (r) => `¥${(r.unitValueCents / 100).toFixed(2)}` },
    { key: 'channel', title: '方式', render: (r) => CHANNEL_TEXT[r.channel] ?? r.channel },
    { key: 'status', title: '状态', render: (r) => <StatusTag status={r.status} /> },
    { key: 'time', title: '时间', render: (r) => r.createdAt.slice(0, 16).replace('T', ' ') },
    { key: 'op', title: '操作', render: (r) => (
      <div className="actions"><Button size="xs" variant="ghost" onClick={() => setRDetail(r)}>详情</Button></div>
    ) },
  ]

  return (
    <div>
      <div className="grid-4 mb16">
        {[
          { k: '今日充值', v: stats ? `¥${(stats.todayAmountCents / 100).toLocaleString()}` : '—', i: Coins, c: '#E0B060' },
          { k: '本月充值', v: stats ? `¥${(stats.monthAmountCents / 100).toLocaleString()}` : '—', i: Wallet, c: '#FF6B5B' },
          { k: '累计充值', v: stats ? `¥${(stats.totalAmountCents / 100).toLocaleString()}` : '—', i: Wallet, c: '#3FCF8E' },
          { k: '付费会员', v: stats ? stats.paidMembers : '—', i: Users, c: '#5B9BFF' },
        ].map((s) => (
          <div className="stat" key={s.k}>
            <div className="k"><s.i size={14} style={{ color: s.c }} />{s.k}</div>
            <div className="v" style={{ color: s.c }}>{s.v}</div>
          </div>
        ))}
      </div>

      <div className="tabs">
        <button className={tab === 'members' ? 'on' : ''} onClick={() => setTab('members')}>会员列表</button>
        <button className={tab === 'records' ? 'on' : ''} onClick={() => setTab('records')}>充值记录</button>
        <button className={tab === 'plans' ? 'on' : ''} onClick={() => setTab('plans')}>充值套餐</button>
        <button className={tab === 'pending' ? 'on' : ''} onClick={() => setTab('pending')}>
          待确认充值{pendingOrders.length > 0 ? `（${pendingOrders.length}）` : ''}
        </button>
      </div>

      {tab === 'members' && (
        <>
          <div className="filters">
            <div className="f" style={{ flex: 1 }}>
              <label>搜索</label>
              <Input value={mKeyword} onChange={(v) => { setMKeyword(v); setMPage(1) }} placeholder="姓名 / 手机号" />
            </div>
            <Button size="sm" onClick={() => { setNewMember({ name: '', phone: '', note: '', pin: '' }); setCreating(true) }}>
              <Plus size={14} /> 新增会员
            </Button>
          </div>
          {members === null ? <TableSkeleton rows={6} cols={6} /> : members.length === 0
            ? <Empty text="没有符合条件的会员" />
            : <DataTable columns={memberColumns} rows={members} />}
          <Pagination page={mPage} pageSize={8} total={mTotal} onChange={setMPage} />
        </>
      )}

      {tab === 'plans' && (
        <>
          <div className="row-between mb16">
            <div className="sub">套餐展示在用户端充值页，下架后不可见；有充值记录的套餐不能删除。</div>
            <Button size="sm" onClick={() => setPlanEdit({ name: '', pay: 600, times: 3, months: 12 })}>
              <Plus size={14} /> 新增套餐
            </Button>
          </div>
          {plans.length === 0 ? (
            <Empty text="还没有充值套餐" />
          ) : (
            <div className="table-wrap">
              <table className="tbl">
                <thead>
                  <tr>
                    <th>套餐名称</th><th className="num">金额</th><th className="num">次数</th>
                    <th className="num">单次</th><th className="num">有效期</th><th>状态</th><th>操作</th>
                  </tr>
                </thead>
                <tbody>
                  {plans.map((p) => (
                    <tr key={p.id}>
                      <td data-label="套餐名称"><b>{p.name}</b></td>
                      <td data-label="金额" className="num gold">¥{(p.payCents / 100).toFixed(0)}</td>
                      <td data-label="次数" className="num">{p.totalTimes} 次</td>
                      <td data-label="单次" className="num">
                        ¥{(p.payCents / 100 / p.totalTimes).toFixed(0)}
                      </td>
                      <td data-label="有效期" className="num">{p.expiryMonths} 个月</td>
                      <td data-label="状态">
                        {p.active ? <span className="tag tag-ok">上架</span> : <span className="tag">下架</span>}
                      </td>
                      <td data-label="操作">
                        <div className="actions">
                          <Button size="xs" variant="ghost" onClick={() => setPlanEdit({
                            id: p.id, name: p.name, pay: p.payCents / 100,
                            times: p.totalTimes, months: p.expiryMonths,
                          })}>编辑</Button>
                          <Button size="xs" variant="ghost" onClick={async () => {
                            await backendMemberAdmin.togglePlan(p.id)
                            toast.push(p.active ? '已下架' : '已上架')
                            loadPlans()
                          }}>{p.active ? '下架' : '上架'}</Button>
                          <Button size="xs" variant="danger" onClick={async () => {
                            if (!confirm(`删除套餐「${p.name}」？`)) return
                            try {
                              await backendMemberAdmin.removePlan(p.id)
                              toast.push('已删除')
                              loadPlans()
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

      <Modal
        open={!!planEdit}
        title={planEdit?.id ? '编辑套餐' : '新增套餐'}
        onClose={() => setPlanEdit(null)}
        footer={
          <>
            <Button variant="ghost" onClick={() => setPlanEdit(null)}>取消</Button>
            <Button onClick={async () => {
              if (!planEdit) return
              if (!planEdit.name.trim()) { toast.push('请填写套餐名称', 'err'); return }
              if (!(planEdit.pay > 0) || !(planEdit.times > 0)) {
                toast.push('金额和次数都必须大于 0', 'err'); return
              }
              try {
                await backendMemberAdmin.savePlan(planEdit)
                toast.push('已保存')
                setPlanEdit(null)
                loadPlans()
              } catch (e) {
                toast.push((e as Error).message, 'err')
              }
            }}>保存</Button>
          </>
        }
      >
        {planEdit && (
          <>
            <Field label="套餐名称" required>
              <Input value={planEdit.name} onChange={(v) => setPlanEdit({ ...planEdit, name: v })} />
            </Field>
            <div className="form-2col" >
              <Field label="充值金额（元）" required>
                <Input type="number" value={String(planEdit.pay)}
                  onChange={(v) => setPlanEdit({ ...planEdit, pay: Number(v) || 0 })} />
              </Field>
              <Field label="可得次数" required>
                <Input type="number" value={String(planEdit.times)}
                  onChange={(v) => setPlanEdit({ ...planEdit, times: Number(v) || 0 })} />
              </Field>
              <Field label="有效期（月）">
                <Input type="number" value={String(planEdit.months)}
                  onChange={(v) => setPlanEdit({ ...planEdit, months: Number(v) || 12 })} />
              </Field>
            </div>
            <div className="note">
              单次单价 = 金额 ÷ 次数，会锁定到批次里，后续改价不影响已有次数。
            </div>
          </>
        )}
      </Modal>

      {tab === 'pending' && (
        <>
          <div className="row-between mb16">
            <div className="sub">
              顾客扫收款码付款后，核对到账再点「确认到账」。确认后才会计入次数并发取件码。
            </div>
            <Button size="sm" variant="ghost" onClick={loadPending}>刷新</Button>
          </div>
          {pendingOrders.length === 0 ? (
            <Empty text="没有待确认的充值" />
          ) : (
            <div className="table-wrap">
              <table className="tbl">
                <thead>
                  <tr>
                    <th>订单号</th><th>手机号</th><th>套餐</th>
                    <th className="num">应付</th><th className="num">次数</th>
                    <th>付款备注码</th><th>下单时间</th><th>操作</th>
                  </tr>
                </thead>
                <tbody>
                  {pendingOrders.map((o) => (
                    <tr key={o.id}>
                      <td data-label="订单号" className="code fs13">{o.orderNo}</td>
                      <td data-label="手机号">
                        {o.phone}
                        {o.contactName && <span className="muted fs12"> · {o.contactName}</span>}
                      </td>
                      <td data-label="套餐">{o.planName}</td>
                      <td data-label="应付" className="num gold">¥{(o.payCents / 100).toFixed(2)}</td>
                      <td data-label="次数" className="num">{o.times} 次</td>
                      <td data-label="付款备注码" className="code gold">{o.confirmCode || '—'}</td>
                      <td data-label="下单时间">{o.createdAt.slice(5, 16).replace('T', ' ')}</td>
                      <td data-label="操作">
                        <div className="actions">
                          <Button size="xs" onClick={async () => {
                            if (!confirm(`确认「${o.phone}」已付款 ¥${(o.payCents / 100).toFixed(2)}？确认后立即开通 ${o.times} 次。`)) return
                            try {
                              const r = await backendMemberAdmin.confirmOrder(o.id, 'wechat')
                              toast.push(`已开通 ${r.times} 次${r.pin ? `，取件码 ${r.pin}` : ''}`)
                              loadPending(); loadRecords(); loadStats()
                            } catch (e) {
                              toast.push((e as Error).message, 'err')
                            }
                          }}>确认到账</Button>
                          <Button size="xs" variant="danger" onClick={async () => {
                            if (!confirm('作废这笔订单？顾客付款后仍可重新下单。')) return
                            try {
                              await backendMemberAdmin.cancelOrder(o.id)
                              toast.push('已作废')
                              loadPending()
                            } catch (e) {
                              toast.push((e as Error).message, 'err')
                            }
                          }}>作废</Button>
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

      {tab === 'records' && (
        <>
          <div className="filters">
            <div className="f" style={{ flex: 1 }}>
              <label>搜索</label>
              <Input value={rKeyword} onChange={(v) => { setRKeyword(v); setRPage(1) }} placeholder="充值单号 / 姓名 / 手机号" />
            </div>
            <div className="f"><label>开始</label>
              <input className="input" type="date" value={rFrom} onChange={(e) => { setRFrom(e.target.value); setRPage(1) }} /></div>
            <div className="f"><label>结束</label>
              <input className="input" type="date" value={rTo} onChange={(e) => { setRTo(e.target.value); setRPage(1) }} /></div>
            <div className="f"><label>方式</label>
              <Select value={rChannel} onChange={(v) => { setRChannel(v); setRPage(1) }} options={CHANNEL_OPTIONS} /></div>
            <div className="f"><label>状态</label>
              <Select value={rStatus} onChange={(v) => { setRStatus(v); setRPage(1) }} options={STATUS_OPTIONS} /></div>
            <Button size="sm" variant="ghost" onClick={() => {
              if (!records) return
              csvDownload('充值记录.csv', [
                ['充值单号', '会员', '手机号', '金额', '次数', '方式', '状态', '时间'],
                ...records.map((r) => [
                  r.orderNo, r.memberName, r.memberPhone, (r.payCents / 100).toFixed(2),
                  r.totalTimes, CHANNEL_TEXT[r.channel] ?? r.channel, r.status,
                  r.createdAt.slice(0, 19).replace('T', ' '),
                ]),
              ])
              toast.push('已导出 CSV')
            }}><Download size={14} /> 导出</Button>
          </div>
          {records === null ? <TableSkeleton rows={6} cols={7} /> : records.length === 0
            ? <Empty text="没有符合条件的记录" />
            : <DataTable columns={recordColumns} rows={records} />}
          <Pagination page={rPage} pageSize={8} total={rTotal} onChange={setRPage} />
        </>
      )}



      {/* 新增 / 编辑套餐 */}
      
      {/* 新增会员 */}
      <Modal open={creating} title="新增会员" onClose={() => setCreating(false)}
        footer={<>
          <Button variant="ghost" onClick={() => setCreating(false)}>取消</Button>
          <Button onClick={async () => {
            if (!newMember.name.trim()) { toast.push('请填写姓名', 'err'); return }
            if (!/^1[3-9]\d{9}$/.test(newMember.phone)) { toast.push('手机号格式不正确', 'err'); return }
            try {
              await backendMembers.create(newMember)
              toast.push('会员已创建'); setCreating(false); loadMembers(); loadStats()
            } catch (e) { toast.push((e as Error).message, 'err') }
          }}>创建</Button>
        </>}>
        <Field label="姓名" required>
          <Input value={newMember.name} onChange={(v) => setNewMember({ ...newMember, name: v })} />
        </Field>
        <Field label="手机号" required hint="会员唯一标识">
          <Input value={newMember.phone} onChange={(v) => setNewMember({ ...newMember, phone: v.replace(/\D/g, '').slice(0, 11) })} />
        </Field>
        <Field label="4 位取件码" hint="会员用它自助查询；留空则之后再设">
          <Input value={newMember.pin} onChange={(v) => setNewMember({ ...newMember, pin: v.replace(/\D/g, '').slice(0, 4) })} />
        </Field>
        <Field label="备注">
          <Input value={newMember.note} onChange={(v) => setNewMember({ ...newMember, note: v })} />
        </Field>
      </Modal>

      {/* 充值 */}
      <Modal open={!!rechargeTarget} title={`会员充值 · ${rechargeTarget?.nickname ?? ''}`}
        onClose={() => setRechargeTarget(null)}
        footer={<>
          <Button variant="ghost" onClick={() => setRechargeTarget(null)}>取消</Button>
          <Button loading={recharging} onClick={async () => {
            if (!rechargeTarget || recharging) return
            setRecharging(true)
            try {
              const r = planId
                ? await backendMembers.recharge(rechargeTarget.id,
                    { planId, channel, requestId: rechargeReqId })
                : await backendMembers.recharge(rechargeTarget.id, {
                    pay: Number(customPay), times: Number(customTimes), months: 12,
                    channel, requestId: rechargeReqId,
                  })
              toast.push(`充值成功：+${r.timesAdded} 次，有效期至 ${r.expiryDate}，现有 ${r.timesBalance} 次`)
              setRechargeTarget(null); loadMembers(); loadStats()
            } catch (e) { toast.push((e as Error).message, 'err') } finally {
              setRecharging(false)
            }
          }}>确认充值</Button>
        </>}>
        {rechargeTarget && (
          <>
            <div className="kv"><span className="k">会员</span><span className="v">{rechargeTarget.nickname} · {rechargeTarget.phone}</span></div>
            <Field label="选择套餐" hint="充多少钱换多少次，有效期见套餐">
              <Select value={planId} onChange={setPlanId}
                options={[
                  { value: '', label: '自定义次数' },
                  ...plans.filter((p) => p.active).map((p) => ({
                    value: p.id,
                    label: `${p.name}（¥${(p.payCents / 100).toFixed(0)} / ${p.totalTimes} 次）`,
                  })),
                ]} />
            </Field>
            {!planId && (
              <div className="form-2col" >
                <Field label="充值金额（元）" required>
                  <Input type="number" value={customPay} onChange={setCustomPay} placeholder="如 1200" />
                </Field>
                <Field label="给几次" required>
                  <Input type="number" value={customTimes} onChange={setCustomTimes} placeholder="如 6" />
                </Field>
              </div>
            )}
            <Field label="收款方式">
              <Select value={channel} onChange={setChannel} options={[
                { value: 'wechat', label: '微信支付' },
                { value: 'alipay', label: '支付宝' },
                { value: 'cash', label: '现金' },
              ]} />
            </Field>
          </>
        )}
      </Modal>

      {/* 调次数 */}
      <Modal open={!!adjustTarget} title={`调整次数 · ${adjustTarget?.nickname ?? ''}`}
        onClose={() => setAdjustTarget(null)}
        footer={<>
          <Button variant="ghost" onClick={() => setAdjustTarget(null)}>取消</Button>
          <Button onClick={async () => {
            if (!adjustTarget) return
            const d = Number(adjustDelta)
            if (!d) { toast.push('调整次数不能为 0', 'err'); return }
            if (!adjustWhy.trim()) { toast.push('必须填写原因', 'err'); return }
            try {
              const r = await backendMembers.adjust(adjustTarget.id, d, adjustWhy)
              toast.push(`已调整 ${d > 0 ? '+' : ''}${d} 次，现有 ${r.timesBalance} 次`)
              setAdjustTarget(null); loadMembers()
            } catch (e) { toast.push((e as Error).message, 'err') }
          }}>确认调整</Button>
        </>}>
        {adjustTarget && (
          <>
            <div className="kv"><span className="k">当前次数</span>
              <span className="v gold">{(adjustTarget as MemberRow).timesBalance ?? 0} 次</span></div>
            <Field label="调整次数（正数补发，负数扣减）" required>
              <Input value={adjustDelta} onChange={setAdjustDelta} type="number" placeholder="如 2 或 -1" />
            </Field>
            <Field label="调整原因" required hint="会写入审计日志">
              <Input value={adjustWhy} onChange={setAdjustWhy} placeholder="如：补发漏给的次数" />
            </Field>
          </>
        )}
      </Modal>

      {/* 取件码 */}
      <Modal open={!!pinTarget} title={`设置取件码 · ${pinTarget?.nickname ?? ''}`}
        onClose={() => setPinTarget(null)}
        footer={<>
          <Button variant="ghost" onClick={() => setPinTarget(null)}>取消</Button>
          <Button onClick={async () => {
            if (!pinTarget) return
            if (!/^\d{4}$/.test(pinValue)) { toast.push('取件码必须是 4 位数字', 'err'); return }
            try {
              await backendMembers.setPin(pinTarget.id, pinValue)
              toast.push('取件码已设置，该会员已登录的设备会被下线')
              setPinTarget(null)
            } catch (e) { toast.push((e as Error).message, 'err') }
          }}>保存</Button>
        </>}>
        {pinTarget && (
          <>
            <div className="kv"><span className="k">会员</span><span className="v">{pinTarget.nickname} · {pinTarget.phone}</span></div>
            <Field label="4 位取件码" required>
              <Input value={pinValue} onChange={(v) => setPinValue(v.replace(/\D/g, '').slice(0, 4))} placeholder="如 3721" />
            </Field>
          </>
        )}
      </Modal>

      {/* 详情 */}
      <Modal open={!!detail} title="会员详情" onClose={() => setDetail(null)}>
        {detail && (
          <>
            <div className="kv"><span className="k">会员 ID</span><span className="v code">{detail.id}</span></div>
            <div className="kv"><span className="k">姓名</span><span className="v">{detail.nickname}</span></div>
            <div className="kv"><span className="k">手机号</span><span className="v">{detail.phone}</span></div>
            <div className="kv"><span className="k">剩余次数</span>
              <span className="v gold">{(detail as MemberRow).timesBalance ?? 0} 次</span></div>
            <div className="kv"><span className="k">状态</span><span className="v"><StatusTag status={detail.status} /></span></div>
          </>
        )}
      </Modal>

      {/* 充值记录详情 */}
      <Modal open={!!rDetail} title="充值记录" onClose={() => setRDetail(null)}>
        {rDetail && (
          <>
            <div className="kv"><span className="k">单号</span><span className="v code">{rDetail.orderNo}</span></div>
            <div className="kv"><span className="k">会员</span><span className="v">{rDetail.memberName} · {rDetail.memberPhone}</span></div>
            <div className="kv"><span className="k">金额</span><span className="v">¥{(rDetail.payCents / 100).toFixed(2)}</span></div>
            <div className="kv"><span className="k">次数</span><span className="v gold">+{rDetail.totalTimes} 次</span></div>
            <div className="kv"><span className="k">单次价值</span><span className="v">¥{(rDetail.unitValueCents / 100).toFixed(2)}</span></div>
            <div className="kv"><span className="k">有效期至</span><span className="v">{rDetail.expiryDate}</span></div>
            <div className="kv"><span className="k">方式</span><span className="v">{CHANNEL_TEXT[rDetail.channel] ?? rDetail.channel}</span></div>
            <div className="kv"><span className="k">状态</span><span className="v"><StatusTag status={rDetail.status} /></span></div>
            <div className="kv"><span className="k">时间</span><span className="v">{rDetail.createdAt.slice(0, 19).replace('T', ' ')}</span></div>
          </>
        )}
      </Modal>
    </div>
  )
}
