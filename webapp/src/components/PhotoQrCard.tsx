import { useEffect, useState } from 'react'
import { Camera } from 'lucide-react'
import { backendConfig, backendUploads } from '../services/backend'
import { Tag } from './ui'
import { useToast } from './Toast'

/**
 * 正片 / 场照专用收款码（和会员充值那张分开存）。
 * 放在「正片/场照后台管理」页面里，管正片就在正片页面传码。
 */
export default function PhotoQrCard() {
  const toast = useToast()
  const [wechat, setWechat] = useState<string | null>(null)
  const [alipay, setAlipay] = useState<string | null>(null)
  const [busy, setBusy] = useState('')

  useEffect(() => {
    backendConfig.admin()
      .then((c) => {
        setWechat(c.photoQrWechat ?? null)
        setAlipay(c.photoQrAlipay ?? null)
      })
      .catch(() => { /* 未登录或接口异常时静默 */ })
  }, [])

  const items = [
    ['photo-wechat', '微信收款码（正片/场照）', wechat, setWechat] as const,
    ['photo-alipay', '支付宝收款码（正片/场照）', alipay, setAlipay] as const,
  ]

  return (
    <div className="card card-pad mb16">
      <div className="row" style={{ gap: 8, alignItems: 'center', flexWrap: 'wrap' }}>
        <Camera size={16} /> <span className="h3" style={{ margin: 0 }}>正片 / 场照收款码</span>
        <Tag tone={wechat || alipay ? 'ok' : 'default'}>{wechat || alipay ? '已上传' : '未上传'}</Tag>
      </div>
      <p className="sub mb16">
        顾客提交正片或场照预约后会弹出这里的收款码，扫完点「我已完成付款」通知你，
        你再在下面点「确认收款」。<b>这张码与会员充值的那张分开</b>，可以放不同账号。
      </p>
      <div className="row" style={{ gap: 24, flexWrap: 'wrap' }}>
        {items.map(([which, label, url, setter]) => (
          <div key={which} className="center">
            <div style={{
              width: 150, height: 150, borderRadius: 12, overflow: 'hidden',
              background: 'rgba(255,255,255,.05)', display: 'flex',
              alignItems: 'center', justifyContent: 'center', marginBottom: 8,
            }}>
              {url
                ? <img src={url} alt={label} style={{ width: '100%', height: '100%', objectFit: 'contain' }} />
                : <span className="muted fs12">未上传</span>}
            </div>
            <input
              type="file"
              accept="image/png,image/jpeg,image/webp"
              disabled={busy === which}
              onChange={(e) => {
                const file = e.target.files?.[0]
                e.target.value = ''
                if (!file) return
                if (file.size > 3 * 1024 * 1024) { toast.push('图片不能超过 3MB', 'err'); return }
                const reader = new FileReader()
                reader.onload = async () => {
                  setBusy(which)
                  try {
                    const r = await backendUploads.qrcode(which, String(reader.result))
                    setter(r.url)
                    toast.push('收款码已上传')
                  } catch (err) {
                    toast.push((err as Error).message, 'err')
                  } finally {
                    setBusy('')
                  }
                }
                reader.readAsDataURL(file)
              }}
              style={{ fontSize: 12, maxWidth: 150 }}
            />
            <div className="muted fs12">{label}</div>
          </div>
        ))}
      </div>
    </div>
  )
}
