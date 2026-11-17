import { useEffect, useRef, useState } from 'react'
import { backendPay } from '../services/backend'
import { Modal } from './Modal'
import { Button } from './ui'
import { useToast } from './Toast'

/**
 * 扫码支付弹窗：出码 → 轮询状态 → 成功回调。
 * 手机端（同一台设备）也可以直接点「在手机上打开」跳转。
 */
export default function PayModal({
  open, orderKind, orderId, title, amountYuan, onSuccess, onClose,
}: {
  open: boolean
  orderKind: 'event' | 'photo'
  orderId: string
  title?: string
  amountYuan: number
  onSuccess: () => void
  onClose: () => void
}) {
  const toast = useToast()
  const [channel, setChannel] = useState('wechat')
  const [channels, setChannels] = useState<{ code: string; name: string; ready: boolean }[]>([])
  const [intent, setIntent] = useState<{ outTradeNo: string; qrContent: string; expireAt: string } | null>(null)
  const [loading, setLoading] = useState(false)
  const [error, setError] = useState('')
  const timer = useRef<number | null>(null)

  useEffect(() => {
    if (!open) return
    backendPay.channels().then((r) => {
      // 总开关关闭时一个通道都不会就绪，弹窗自然走不到出码
      if (!r.enabled) { setChannels([]); setError('在线支付未开启'); return }
      const usable = r.channels.filter((c) => c.ready)
      setChannels(usable)
      if (usable.length > 0 && !usable.some((c) => c.code === channel)) setChannel(usable[0].code)
    }).catch(() => setChannels([]))
  }, [open])

  // 出码
  useEffect(() => {
    if (!open || !orderId) return
    setLoading(true); setError(''); setIntent(null)
    backendPay.createIntent({ orderKind, orderId, channel })
      .then((r) => setIntent({ outTradeNo: r.outTradeNo, qrContent: r.qrContent, expireAt: r.expireAt }))
      .catch((e) => setError((e as Error).message))
      .finally(() => setLoading(false))
  }, [open, orderId, orderKind, channel])

  // 轮询
  useEffect(() => {
    if (!open || !intent) return
    const tick = async () => {
      try {
        const s = await backendPay.status(intent.outTradeNo)
        if (s.status === 'paid') {
          if (timer.current) window.clearInterval(timer.current)
          toast.push('支付成功')
          onSuccess()
        }
      } catch { /* 忽略，继续轮询 */ }
    }
    timer.current = window.setInterval(tick, 2000)
    return () => { if (timer.current) window.clearInterval(timer.current) }
  }, [open, intent, onSuccess])

  return (
    <Modal open={open} onClose={onClose} title={title ?? '扫码支付'}>
      <div className="col" style={{ gap: 14 }}>
        {channels.length > 1 && (
          <div className="row" style={{ gap: 8 }}>
            {channels.map((c) => (
              <button
                key={c.code}
                className={`btn btn-sm ${channel === c.code ? 'btn-primary' : 'btn-ghost'}`}
                onClick={() => setChannel(c.code)}
              >{c.name}</button>
            ))}
          </div>
        )}

        <div className="center">
          <div className="gold" style={{ fontSize: 26, fontWeight: 600 }}>¥{amountYuan.toFixed(2)}</div>
          {intent && <div className="muted fs12 mt8">订单号 {intent.outTradeNo}</div>}
        </div>

        {loading && <div className="sk" style={{ height: 220, borderRadius: 12 }} />}

        {error && (
          <div className="err-msg">
            {error}
            <div className="muted fs12 mt8">需要先在后台「系统设置 → 支付配置」里填好商户密钥</div>
          </div>
        )}

        {intent && !error && (
          <>
            <div className="center">
              <img
                className="qr-img"
                src={`/api/v1/pay/qr?text=${encodeURIComponent(intent.qrContent)}`}
                alt="支付二维码"
                style={{ background: '#fff', borderRadius: 12, padding: 8 }}
              />
            </div>
            <div className="center muted fs12">
              {channel === 'mock' ? '联调通道：用手机打开下面链接即视为付款成功' : '用微信或支付宝扫一扫完成支付'}
            </div>
            {channel === 'mock' && (
              <Button variant="ghost" size="sm" onClick={() => window.open(intent.qrContent, '_blank')}>
                模拟付款（联调）
              </Button>
            )}
            <div className="center muted fs12">付款后页面会自动刷新，请勿关闭</div>
          </>
        )}

        {channels.length === 0 && !loading && (
          <div className="err-msg">
            还没有可用的支付通道。请到后台「系统设置 → 支付配置」填写微信/支付宝商户密钥，
            或在联调时打开「模拟支付」。
          </div>
        )}
      </div>
    </Modal>
  )
}
