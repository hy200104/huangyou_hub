import { useState } from 'react'
import { Link } from 'react-router-dom'
import { Search } from 'lucide-react'
import { backendOps } from '../services/backend'
import { Button, Field, Input, Tag } from '../components/ui'
import { useToast } from '../components/Toast'

type Result = Awaited<ReturnType<typeof backendOps.lookupOrder>>

const KIND_TEXT: Record<string, string> = { studio: '摄影棚', photo: '正片', event: '场照' }
const STATUS_TEXT: Record<string, string> = {
  pending_deposit: '待付定金', confirmed: '已确认', arrived: '已到店', served: '已核销',
  cancelled: '已取消', pending: '待确认', scheduled: '已排期', completed: '已完成',
}

export default function OrderLookup() {
  const toast = useToast()
  const [orderNo, setOrderNo] = useState('')
  const [phone, setPhone] = useState('')
  const [result, setResult] = useState<Result | null>(null)
  const [loading, setLoading] = useState(false)

  const submit = async () => {
    if (!orderNo.trim()) { toast.push('请填写订单号', 'err'); return }
    if (!/^1[3-9]\d{9}$/.test(phone)) { toast.push('请填写正确的手机号', 'err'); return }
    setLoading(true)
    setResult(null)
    try {
      setResult(await backendOps.lookupOrder(orderNo.trim(), phone))
    } catch (e) {
      toast.push((e as Error).message, 'err')
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className="page" style={{ maxWidth: 560 }}>
      <h1 className="h1 serif">查询订单</h1>
      <p className="sub mb16">没注册会员也能查：输入订单号和下单时的手机号。</p>

      <div className="card card-pad">
        <Field label="订单号" required hint="形如 B20261114-0001 / PH… / EV…">
          <Input value={orderNo} onChange={(v) => setOrderNo(v.toUpperCase())} placeholder="B20261114-0001" />
        </Field>
        <Field label="手机号" required>
          <Input value={phone} onChange={(v) => setPhone(v.replace(/\D/g, '').slice(0, 11))} placeholder="11 位手机号" />
        </Field>
        <Button block loading={loading} onClick={submit}>
          <Search size={14} /> 查询
        </Button>
      </div>

      {result && (
        <div className="card card-pad mt24">
          <div className="row-between mb12">
            <div className="row" style={{ gap: 10 }}>
              <b>{result.title}</b>
              <Tag tone="gold">{KIND_TEXT[result.kind]}</Tag>
              <Tag tone={result.status === 'cancelled' ? 'coral' : 'ok'}>
                {STATUS_TEXT[result.status] ?? result.status}
              </Tag>
            </div>
            <div className="gold" style={{ fontSize: 18, fontWeight: 600 }}>
              ¥{(result.amountCents / 100).toFixed(2)}
            </div>
          </div>
          <div className="kv"><span className="k">订单号</span><span className="v code">{result.orderNo}</span></div>
          {result.startAt && (
            <div className="kv">
              <span className="k">时间</span>
              <span className="v">
                {result.startAt.slice(0, 10)} {result.startAt.slice(11, 16)}
                {result.endAt ? `—${result.endAt.slice(11, 16)}` : ''}
              </span>
            </div>
          )}
          {result.date && <div className="kv"><span className="k">拍摄日期</span><span className="v">{result.date}</span></div>}
          {result.slotTime && <div className="kv"><span className="k">时段</span><span className="v">{result.slotTime}</span></div>}
          {result.voucherCode && (
            <div className="kv"><span className="k">场照凭证</span><span className="v gold code">{result.voucherCode}</span></div>
          )}
          {typeof result.depositPaidCents === 'number' && result.depositPaidCents > 0 && (
            <div className="kv">
              <span className="k">已付定金</span>
              <span className="v">¥{(result.depositPaidCents / 100).toFixed(2)}</span>
            </div>
          )}
        </div>
      )}

      <div className="center mt24 muted fs12">
        会员可直接 <Link to="/my-bookings" className="btn-link">登录查看全部预约</Link>
      </div>
    </div>
  )
}
