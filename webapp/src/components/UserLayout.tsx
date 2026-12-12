import { Link, NavLink, Outlet, useNavigate } from 'react-router-dom'
import { LayoutDashboard, Wallet, MessageCircle } from 'lucide-react'

const NAV = [
  { to: '/studio', label: '摄影棚预约' },
  { to: '/member', label: '会员充值' },
  { to: '/portrait', label: '正片预约' },
  { to: '/event', label: '场照预约' },
  { to: '/my-bookings', label: '我的预约/订单' },
  { to: '/redeem', label: '兑换码兑换' },
]

export default function UserLayout() {
  const nav = useNavigate()

  return (
    <>
      <header className="topbar">
        <Link to="/" className="brand">
          <img src="/brand/mark-gold.png" alt="" width={24} height={24} style={{ display: 'block' }} />
          尘光映画
        </Link>
        <nav className="topnav">
          {NAV.map((n) => (
            <NavLink key={n.to} to={n.to} className={({ isActive }) => (isActive ? 'on' : '')}>
              {n.label}
            </NavLink>
          ))}
        </nav>
        <a
          className="btn btn-ghost btn-sm"
          href="https://wpa.qq.com/msgrd?v=3&uin=3844659171&site=qq&menu=yes"
          target="_blank"
          rel="noreferrer"
          title="联系客服"
          style={{ marginRight: 8, whiteSpace: 'nowrap' }}
        >
          <MessageCircle size={14} />
          <span className="hide-sm">客服 QQ 3844659171</span>
          <span className="show-sm">客服</span>
        </a>
        <Link to="/member-login" className="balance-pill" title="会员登录">
          <Wallet size={14} />
          会员登录
        </Link>
        <button className="btn btn-ghost btn-sm" onClick={() => nav('/admin')}>
          <LayoutDashboard size={14} />
          后台
        </button>
      </header>
      <main>
        <Outlet />
        <div className="center muted fs12" style={{ padding: '24px 0 12px', opacity: 0.35 }}>
          版本 {typeof __BUILD_ID__ !== 'undefined' ? __BUILD_ID__ : 'dev'}
        </div>
      </main>
    </>
  )
}
