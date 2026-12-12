import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { backendConfig, backendPromotions, type BackendPromotion } from '../services/backend'
import HumanGate from '../components/HumanGate'
import { Aperture, ArrowRight, Camera, CalendarClock, MapPin, Megaphone, Navigation, Phone, Sparkles, Ticket, Wallet } from 'lucide-react'

const MODULES = [
  {
    to: '/studio', icon: Aperture, title: '摄影棚预约',
    tone: '#E0B060',
  },
  {
    to: '/member', icon: Wallet, title: '影棚会员充值',
    tone: '#FF6B5B',
  },
  {
    to: '/portrait', icon: Camera, title: '正片预约',
    tone: '#5B9BFF',
  },
  {
    to: '/event', icon: CalendarClock, title: '场照预约',
    tone: '#3FCF8E',
  },
  {
    to: '/redeem', icon: Ticket, title: '兑换码兑换',
    tone: '#E0B060',
  },
]

function HomePage() {
  const [promos, setPromos] = useState<BackendPromotion[] | null>(null)
  const [shop, setShop] = useState<{
    name: string; address: string; lat: string; lng: string; phone: string
  } | null>(null)

  useEffect(() => {
    backendPromotions.list().then(setPromos).catch(() => setPromos([]))
    backendConfig.public()
      .then((c) => setShop({
        name: c.shopName || '尘光映画摄影工作室',
        address: c.shopAddress || '',
        lat: c.shopLat || '',
        lng: c.shopLng || '',
        phone: c.shopPhone || '',
      }))
      .catch(() => setShop(null))
  }, [])

  // 腾讯地图 URI：免 key，手机端会直接唤起 App
  const navUrl = (type: 'drive' | 'walk') => {
    if (!shop?.lat || !shop?.lng) return ''
    const q = new URLSearchParams({
      type,
      to: shop.name,
      tocoord: `${shop.lat},${shop.lng}`,
    })
    return `https://apis.map.qq.com/uri/v1/routeplan?${q.toString()}`
  }
  const mapUrl = shop?.lat && shop?.lng
    ? `https://apis.map.qq.com/uri/v1/marker?${new URLSearchParams({
        marker: `coord:${shop.lat},${shop.lng};title:${shop.name};addr:${shop.address}`,
      }).toString()}`
    : ''
  // 没有坐标时退化成「按名称搜索」，同样打开腾讯地图
  const searchUrl = shop
    ? `https://map.qq.com/search?keyword=${encodeURIComponent(shop.address || shop.name)}`
    : ''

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
            <div className="row mt12" style={{ color: m.tone, fontSize: 13 }}>
              立即前往 <ArrowRight size={14} />
            </div>
          </Link>
        ))}
      </div>

      {/* 门店地址 + 腾讯地图导航 */}
      <div className="card card-pad mt24">
        <div className="row-between mb12" style={{ flexWrap: 'wrap', gap: 10 }}>
          <div className="h2 serif mb0 row" style={{ gap: 8 }}>
            <MapPin size={17} className="gold" /> 门店地址
          </div>
          {shop?.phone && (
            <a href={`tel:${shop.phone}`} className="btn btn-ghost btn-sm">
              <Phone size={14} /> {shop.phone}
            </a>
          )}
        </div>

        {!shop ? (
          <div className="sk" style={{ height: 60, borderRadius: 12 }} />
        ) : shop.address ? (
          <>
            <div style={{ fontSize: 15, lineHeight: 1.7 }}>{shop.address}</div>
            <div className="muted fs12 mt8">{shop.name}</div>
            <div className="row mt16" style={{ gap: 10, flexWrap: 'wrap' }}>
              {mapUrl ? (
                <a className="btn btn-ghost btn-sm" href={mapUrl} target="_blank" rel="noreferrer">
                  <MapPin size={14} /> 在地图中查看
                </a>
              ) : searchUrl && (
                <a className="btn btn-ghost btn-sm" href={searchUrl} target="_blank" rel="noreferrer">
                  <MapPin size={14} /> 在腾讯地图中搜索
                </a>
              )}
              {navUrl('drive') && (
                <a className="btn btn-primary btn-sm" href={navUrl('drive')} target="_blank" rel="noreferrer">
                  <Navigation size={14} /> 驾车导航
                </a>
              )}
              {navUrl('walk') && (
                <a className="btn btn-ghost btn-sm" href={navUrl('walk')} target="_blank" rel="noreferrer">
                  <Navigation size={14} /> 步行导航
                </a>
              )}
            </div>
            {(!shop.lat || !shop.lng) && (
              <div className="muted fs12 mt12">导航按钮需要门店坐标，请到后台「系统设置 → 门店信息」填写。</div>
            )}
          </>
        ) : (
          <div className="muted fs13">
            门店地址还没填写，请到后台「系统设置 → 门店信息」设置。
          </div>
        )}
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
            <Link to="/member-login" className="btn btn-ghost btn-sm">
              会员登录 <ArrowRight size={14} />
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

      <div className="center mt24" style={{ paddingBottom: 8 }}>
        <Link to="/privacy" className="fs12 muted">隐私政策与免责条款</Link>
      </div>
    </div>
  )
}

/** 首页：先过人机验证，再渲染内容 */
export default function Home() {
  return (
    <HumanGate>
      <HomePage />
    </HumanGate>
  )
}
