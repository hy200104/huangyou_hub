import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { backendPromotions, type BackendPromotion } from '../services/backend'
import { Aperture, ArrowRight, Camera, CalendarClock, Megaphone, Sparkles, Wallet } from 'lucide-react'

const MODULES = [
  {
    to: '/studio', icon: Aperture, title: '摄影棚预约',
    desc: '六大风格影棚，按小时预约，白棚 / 实景 / 暗黑随选。',
    tone: '#E0B060',
  },
  {
    to: '/member', icon: Wallet, title: '影棚会员充值',
    desc: '充值换次数，12 个月有效，到店核销。',
    tone: '#FF6B5B',
  },
  {
    to: '/portrait', icon: Camera, title: '正片预约',
    desc: '按摄影师 + 套餐预约，基础 / 精修 / 全套含妆造。',
    tone: '#5B9BFF',
  },
  {
    to: '/event', icon: CalendarClock, title: '场照预约',
    desc: '漫展现场跟拍，选时段锁定名额，到场出示凭证。',
    tone: '#3FCF8E',
  },
]

export default function Home() {
  const [promos, setPromos] = useState<BackendPromotion[] | null>(null)

  useEffect(() => {
    backendPromotions.list().then(setPromos).catch(() => setPromos([]))
  }, [])

  return (
    <div className="page">
      <div style={{ padding: '26px 0 8px' }}>
        <div className="tag tag-gold mb16"><Sparkles size={12} /> 南阳 · 尘光映画摄影工作室</div>
        <h1 className="h1 serif" style={{ fontSize: 38, lineHeight: 1.25, marginBottom: 4 }}>
          预约拍摄
        </h1>
      </div>

      <div className="grid-4 mt24">
        {MODULES.map((m) => (
          <Link key={m.to} to={m.to} className="card card-pad hoverable" style={{ textAlign: 'left' }}>
            <div
              style={{
                width: 40, height: 40, borderRadius: 12, display: 'flex',
                alignItems: 'center', justifyContent: 'center',
                background: `${m.tone}1f`, color: m.tone, marginBottom: 14,
              }}
            >
              <m.icon size={20} />
            </div>
            <div className="h3">{m.title}</div>
            <div className="sub" style={{ lineHeight: 1.7 }}>{m.desc}</div>
            <div className="row mt12" style={{ color: m.tone, fontSize: 13 }}>
              立即前往 <ArrowRight size={14} />
            </div>
          </Link>
        ))}
      </div>

      {/* 充值活动：内容由后台维护，没有活动时给默认提醒 */}
      <div className="mt24">
        {promos === null ? (
          <div className="sk" style={{ height: 118, borderRadius: 16 }} />
        ) : promos.length === 0 ? (
          <div className="card card-pad row-between" style={{ borderColor: 'rgba(255,255,255,.08)' }}>
            <div className="row" style={{ gap: 14 }}>
              <div
                style={{
                  width: 40, height: 40, borderRadius: 12, display: 'flex',
                  alignItems: 'center', justifyContent: 'center',
                  background: 'rgba(255,255,255,.05)', color: 'var(--gold)',
                }}
              >
                <Megaphone size={18} />
              </div>
              <div>
                <div style={{ fontWeight: 600 }}>当前没有进行中的充值活动</div>
                <div className="muted fs12">
                  最新优惠请到店咨询，或查看现有充值套餐
                </div>
              </div>
            </div>
            <Link to="/member" className="btn btn-ghost btn-sm">
              查看会员登录 <ArrowRight size={14} />
            </Link>
          </div>
        ) : (
          <div className="col" style={{ gap: 12 }}>
            <div className="row-between">
              <div className="h2 serif mb0" style={{ fontSize: 20 }}>充值活动</div>
              <span className="muted fs12">共 {promos.length} 个进行中</span>
            </div>
            {promos.map((p) => (
              <div
                key={p.id}
                className="card card-pad row-between"
                style={{ borderColor: 'rgba(224,176,96,.28)', gap: 16, flexWrap: 'wrap' }}
              >
                <div style={{ flex: 1, minWidth: 240 }}>
                  <div className="row" style={{ gap: 8, marginBottom: 6 }}>
                    {p.badge && <span className="tag tag-coral">{p.badge}</span>}
                    <span style={{ fontWeight: 600, fontSize: 16 }}>{p.title}</span>
                  </div>
                  {p.subtitle && <div className="muted fs13">{p.subtitle}</div>}
                  {p.detail && <div className="muted fs12 mt8">{p.detail}</div>}
                </div>
                {p.ctaLabel && (
                  <Link to={p.ctaLink || '/member'} className="btn btn-primary btn-sm">
                    {p.ctaLabel} <ArrowRight size={14} />
                  </Link>
                )}
              </div>
            ))}
          </div>
        )}
      </div>
    </div>
  )
}
