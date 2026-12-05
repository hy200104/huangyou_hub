import { useCallback, useEffect, useState } from 'react'
import { Download, Wallet } from 'lucide-react'
import { backendOps, type BackendDayClose } from '../../services/backend'
import { Button, Empty, Skeleton } from '../../components/ui'
import { useToast } from '../../components/Toast'
import { csvDownload, ymd } from '../../services/util'

const CHANNEL: Record<string, string> = {
  wechat: '微信', alipay: '支付宝', cash: '现金', mock: '模拟', card: '充值卡',
}

export default function DayClose({ embedded = false }: { embedded?: boolean } = {}) {
  const toast = useToast()
  const [date, setDate] = useState(ymd(new Date()))
  const [data, setData] = useState<BackendDayClose | null>(null)

  const load = useCallback(() => {
    setData(null)
    backendOps.dayClose(date).then(setData).catch(() => {})
  }, [date])
  useEffect(() => { load() }, [load])

  return (
    <div style={embedded ? undefined : { paddingTop: 0 }}>
      <div className="filters">
        <div className="f">
          <label>日期</label>
          <input className="input" type="date" value={date} onChange={(e) => setDate(e.target.value)} />
        </div>
        <div className="row" style={{ gap: 6 }}>
          <Button size="sm" variant="ghost" onClick={() => setDate(ymd(new Date()))}>今天</Button>
          <Button size="sm" variant="ghost" onClick={() => {
            const d = new Date(date); d.setDate(d.getDate() - 1); setDate(ymd(d))
          }}>前一天</Button>
          <Button size="sm" variant="ghost" onClick={() => {
            const d = new Date(date); d.setDate(d.getDate() + 1); setDate(ymd(d))
          }}>后一天</Button>
        </div>
        <div className="spacer" />
        <Button size="sm" variant="ghost" onClick={() => {
          if (!data) return
          csvDownload(`日结-${data.date}.csv`, [
            ['日期', data.date],
            ['现金流入', (data.cashInCents / 100).toFixed(2)],
            ['营业收入', (data.revenueCents / 100).toFixed(2)],
            ['消耗次数', data.timesUsed],
            ['充值笔数', data.rechargeCount],
            ['核销笔数', data.settleCount],
            [],
            ['订单号', '客户', '影棚', '营业额', '用次数', '定金抵扣', '收现金', '核销时间'],
            ...data.items.map((x) => [
              x.orderNo, x.customerName, x.studioName,
              (x.revenueCents / 100).toFixed(2), x.timesUsed,
              (x.depositAppliedCents / 100).toFixed(2),
              (x.cashCents / 100).toFixed(2),
              x.settledAt.slice(0, 19).replace('T', ' '),
            ]),
          ])
          toast.push('已导出日结表')
        }}>
          <Download size={14} /> 导出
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
            {[
              { k: '现金流入', v: `¥${(data.cashInCents / 100).toFixed(2)}`, c: '#E0B060' },
              { k: '营业收入', v: `¥${(data.revenueCents / 100).toFixed(2)}`, c: '#3FCF8E' },
              { k: '消耗次数', v: `${data.timesUsed} 次`, c: '#5B9BFF' },
              { k: '充值 / 核销', v: `${data.rechargeCount} / ${data.settleCount}`, c: '#FF6B5B' },
            ].map((s) => (
              <div className="stat" key={s.k}>
                <div className="k"><Wallet size={14} style={{ color: s.c }} />{s.k}</div>
                <div className="v" style={{ color: s.c }}>{s.v}</div>
              </div>
            ))}
          </div>

          {data.byChannel.length > 0 && (
            <div className="note mb16">
              收款构成：
              {data.byChannel.map((c) => `${CHANNEL[c.channel] ?? c.channel} ¥${(c.amountCents / 100).toFixed(2)}`).join(' · ')}
            </div>
          )}

          {data.items.length === 0 ? (
            <Empty text={`${data.date} 没有核销记录`} />
          ) : (
            <div className="table-wrap">
              <table className="tbl">
                <thead>
                  <tr>
                    <th>订单号</th><th>客户</th><th>影棚</th>
                    <th className="num">营业额</th><th className="num">用次数</th>
                    <th className="num">定金抵扣</th><th className="num">收现金</th><th>核销时间</th>
                  </tr>
                </thead>
                <tbody>
                  {data.items.map((x) => (
                    <tr key={x.id}>
                      <td data-label="订单号" className="code fs13">{x.orderNo}</td>
                      <td data-label="客户">{x.customerName}</td>
                      <td data-label="影棚">{x.studioName}</td>
                      <td data-label="营业额" className="num gold">¥{(x.revenueCents / 100).toFixed(2)}</td>
                      <td data-label="用次数" className="num">{x.timesUsed}</td>
                      <td data-label="定金抵扣" className="num">¥{(x.depositAppliedCents / 100).toFixed(2)}</td>
                      <td data-label="收现金" className="num">¥{(x.cashCents / 100).toFixed(2)}</td>
                      <td data-label="核销时间">{x.settledAt.slice(11, 16)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </>
      )}
    </div>
  )
}
