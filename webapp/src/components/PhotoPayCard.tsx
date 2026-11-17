import { useEffect, useState } from 'react'
import { backendConfig, backendTrack2 } from '../services/backend'
import { Button } from './ui'
import { useToast } from './Toast'

/**
 * 正片 / 场照的扫码付款卡片。
 *
 * 用的是后台单独上传的「正片/场照收款码」，和会员充值那张互不影响。
 * 顾客扫完点「我已完成付款」→ 通知店家，店家在后台点「确认收款」才真正入账。
 */
export default function PhotoPayCard({
  orderKind, orderId, amountYuan, phone, isMutual,
}: {
  orderKind: 'photo' | 'event'
  orderId: string
  amountYuan: number
  phone: string
  isMutual?: boolean
}) {
  const toast = useToast()
  const [qr, setQr] = useState<{ wechat: string | null; alipay: string | null } | null>(null)
  const [tab, setTab] = useState<'wechat' | 'alipay'>('wechat')
  const [done, setDone] = useState(false)
  const [busy, setBusy] = useState(false)

  useEffect(() => {
    backendConfig.public()
      .then((c) => setQr({ wechat: c.photoQrWechat, alipay: c.photoQrAlipay }))
      .catch(() => setQr({ wechat: null, alipay: null }))
  }, [])

  if (isMutual || amountYuan <= 0) return null

  const current = tab === 'wechat' ? qr?.wechat : qr?.alipay
  const hasAny = !!(qr?.wechat || qr?.alipay)

  return (
    <div className="card card-pad mt16">
      <div className="row-between mb12" style={{ flexWrap: 'wrap', gap: 10 }}>
        <div className="h3" style={{ margin: 0 }}>扫码付款</div>
        <div className="gold" style={{ fontSize: 22, fontWeight: 600 }}>¥{amountYuan.toFixed(2)}</div>
      </div>

      {qr === null ? (
        <div className="sk" style={{ height: 180, borderRadius: 12 }} />
      ) : !hasAny ? (
        <div className="muted fs13">
          店家还没上传收款码，请联系客服付款（QQ 3844659171），付完店家会帮你确认。
        </div>
      ) : done ? (
        <div className="note" style={{ borderColor: 'rgba(63,207,142,.45)' }}>
          <b>已通知店家</b>
          <div className="muted fs12 mt8">
            店家核对到账后会确认你的订单。如果长时间没确认，直接联系店家即可。
          </div>
        </div>
      ) : (
        <>
          <div className="row mb12" style={{ gap: 8 }}>
            {qr.wechat && (
              <button className={`btn btn-sm ${tab === 'wechat' ? 'btn-primary' : 'btn-ghost'}`}
                onClick={() => setTab('wechat')}>微信支付</button>
            )}
            {qr.alipay && (
              <button className={`btn btn-sm ${tab === 'alipay' ? 'btn-primary' : 'btn-ghost'}`}
                onClick={() => setTab('alipay')}>支付宝</button>
            )}
          </div>

          {current ? (
            <>
              <div className="center">
                <img src={current} alt="收款码" className="qr-img"
                  style={{ background: '#fff', borderRadius: 12, padding: 8 }} />
              </div>
              <div className="center muted fs12 mt8">
                打开{tab === 'wechat' ? '微信' : '支付宝'}扫一扫，付款 ¥{amountYuan.toFixed(2)}
              </div>
              <div className="center muted fs12">付款后点下面的按钮告诉店家</div>
              <Button block className="mt12" disabled={busy} onClick={async () => {
                setBusy(true)
                try {
                  const r = orderKind === 'photo'
                    ? await backendTrack2.notifyPaidPhoto(orderId, phone)
                    : await backendTrack2.notifyPaidEvent(orderId, phone)
                  setDone(true)
                  toast.push(r.alreadyConfirmed ? '店家已确认收款' : '已通知店家核对到账')
                } catch (e) {
                  toast.push((e as Error).message, 'err')
                } finally { setBusy(false) }
              }}>我已完成付款</Button>
            </>
          ) : (
            <div className="muted fs13">这个渠道没配置收款码，换另一个试试</div>
          )}
        </>
      )}
    </div>
  )
}
