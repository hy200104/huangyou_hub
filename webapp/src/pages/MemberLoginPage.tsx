import { useState, useEffect, useCallback } from 'react'
import { Link } from 'react-router-dom'
import { ArrowLeft, LogOut, Ticket } from 'lucide-react'
import { backendMemberAuth, type BackendMemberMe } from '../services/backend'
import MemberGate from './MemberGate'
import { Button, Empty, Tag } from '../components/ui'

const STATUS_TEXT: Record<string, string> = {
  paid: '已支付', pending: '待支付', revoked: '已撤销', refunded: '已退款',
}

export default function MemberLoginPage() {

  const [logged, setLogged] = useState(backendMemberAuth.isMarked())
  const [me, setMe] = useState<BackendMemberMe | null>(null)

  const loadMe = useCallback(() => {
    backendMemberAuth.me()
      .then(setMe)
      .catch(() => { backendMemberAuth.clearMark(); setLogged(false) })
  }, [])

  useEffect(() => {
    if (logged) loadMe()
  }, [logged, loadMe])

  if (!logged) {
    return (
      <div className="page" style={{ maxWidth: 460 }}>
        <Link to="/" className="row fs13 mb16" style={{ gap: 6, color: 'var(--muted)' }}>
          <ArrowLeft size={14} /> 返回首页
        </Link>
        <MemberGate onDone={() => { setLogged(true); loadMe() }} />
      </div>
    )
  }

  return (
    <div className="page">
      <Link to="/" className="row fs13 mb16" style={{ gap: 6, color: 'var(--muted)' }}>
        <ArrowLeft size={14} /> 返回首页
      </Link>

      <div className="row-between mb16">
        <h1 className="h1 serif mb0">会员中心</h1>
        <Button size="sm" variant="ghost" onClick={async () => {
          await backendMemberAuth.logout()
          setLogged(false); setMe(null)
        }}>
          <LogOut size={14} /> 退出登录
        </Button>
      </div>

      {!me ? (
        <div className="sk" style={{ height: 180, borderRadius: 16 }} />
      ) : (
        <>
          <div className="member-hero">
            <div className="row-between" style={{ position: 'relative', zIndex: 1 }}>
              <div className="row" style={{ gap: 16 }}>
                <div className="avatar" style={{ background: 'linear-gradient(135deg,#E0B060,#A97B2F)', width: 52, height: 52, fontSize: 18 }}>
                  {me.name.slice(0, 1)}
                </div>
                <div>
                  <div style={{ fontSize: 18, fontWeight: 600 }}>{me.name}</div>
                  <div className="muted fs12">{me.phone}</div>
                </div>
              </div>
              <div style={{ textAlign: 'right' }}>
                <div className="muted fs12">剩余次数</div>
                <div className="member-balance">{me.timesBalance}</div>
                {me.nearestExpiry && <div className="muted fs12">最近到期 {me.nearestExpiry}</div>}
              </div>
            </div>
          </div>

          <div className="card card-pad mt24">
            <div className="h3 row" style={{ gap: 8 }}><Ticket size={16} className="gold" /> 我的次数</div>
            {me.batches.length === 0 ? <Empty text="暂无可用次数" /> : (
              <table className="tbl">
                <thead><tr><th>批次</th><th className="num">总次数</th><th className="num">剩余</th><th className="num">单次价值</th><th>有效期至</th></tr></thead>
                <tbody>
                  {me.batches.map((b, i) => (
                    <tr key={b.id}>
                      <td data-label="批次">第 {i + 1} 批</td>
                      <td data-label="总次数" className="num">{b.totalTimes}</td>
                      <td data-label="剩余" className="num gold"><b>{b.remainingTimes}</b></td>
                      <td data-label="单次价值" className="num">¥{(b.unitValueCents / 100).toFixed(2)}</td>
                      <td data-label="有效期至">{b.expiryDate}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </div>

          <div className="card card-pad mt16">
            <div className="h3">充值记录</div>
            {me.recharges.length === 0 ? <Empty text="还没有充值记录" /> : (
              <table className="tbl">
                <thead><tr><th>单号</th><th className="num">金额</th><th className="num">次数</th><th>状态</th><th>时间</th></tr></thead>
                <tbody>
                  {me.recharges.map((r) => (
                    <tr key={r.id}>
                      <td data-label="单号" className="code fs13">{r.orderNo}</td>
                      <td data-label="金额" className="num">¥{(r.payCents / 100).toFixed(2)}</td>
                      <td data-label="次数" className="num gold">+{r.totalTimes} 次</td>
                      <td data-label="状态">
                        <Tag tone={r.status === 'paid' ? 'ok' : r.status === 'revoked' ? 'coral' : 'default'}>
                          {STATUS_TEXT[r.status] ?? r.status}
                        </Tag>
                      </td>
                      <td data-label="时间">{r.createdAt.slice(0, 16).replace('T', ' ')}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </div>
        </>
      )}
    </div>
  )
}
