import { useState } from 'react'
import { Link, Navigate, NavLink, Outlet, useLocation, useNavigate } from 'react-router-dom'
import {
  Aperture, CalendarClock, History, ImageIcon, LayoutDashboard, LogOut,
  Megaphone, Menu, Settings, Ticket, Users, Wallet,
} from 'lucide-react'
import { useEffect } from 'react'
import { backendAuth, backendTodos } from '../services/backend'

const ITEMS = [
  { to: '/admin', label: '数据看板', icon: LayoutDashboard, exact: true },
  { to: '/admin/member', label: '会员充值后台管理', icon: Wallet },
  { to: '/admin/studio', label: '影棚预约后台管理', icon: Aperture },
  { to: '/admin/photo-event', label: '正片/场照后台管理', icon: CalendarClock },
  { to: '/admin/promotion', label: '充值活动', icon: Megaphone },
  { to: '/admin/coupons', label: '兑换码管理', icon: Ticket },
  { to: '/admin/user', label: '用户管理', icon: Users },
  { to: '/admin/settings', label: '系统设置', icon: Settings },
  { to: '/admin/audit', label: '操作日志', icon: History },
]

export default function AdminLayout() {
  const [open, setOpen] = useState(false)
  const [todoCount, setTodoCount] = useState(0)

  // 侧栏徽标：有待办时显示数量，进页面处理完会自动变
  useEffect(() => {
    if (!backendAuth.isMarked()) return
    let alive = true
    backendTodos.list().then((d) => { if (alive) setTodoCount(d.total) }).catch(() => {})
    const t = setInterval(() => {
      backendTodos.list().then((d) => { if (alive) setTodoCount(d.total) }).catch(() => {})
    }, 60000)
    return () => { alive = false; clearInterval(t) }
  }, [])
  const nav = useNavigate()
  const loc = useLocation()

  // 会话过期（刷新太慢/后台重启）时，任何 401 都回到登录页。
  // 必须装/卸成对：渲染体里赋值且不清理的话，从后台走到前台后，
  // 顾客端的任何 401 都会被整页跳到 /admin/login。
  useEffect(() => {
    (window as any).__studioOn401 = () => {
      backendAuth.clearMark()
      nav('/admin/login', { replace: true })
    }
    return () => { delete (window as any).__studioOn401 }
  }, [nav])

  // 未登录：直接渲染重定向。不能用 nav() + return null，
  // 那样页面会白屏一瞬间（甚至看起来就是空的）。
  if (!backendAuth.isMarked()) {
    return <Navigate to={`/admin/login?next=${encodeURIComponent(loc.pathname)}`} replace />
  }

  const logout = async () => {
    await backendAuth.logout()
    nav('/admin/login')
  }

  const title = ITEMS.find((i) => (i.exact ? loc.pathname === i.to : loc.pathname.startsWith(i.to)))?.label ?? '后台'

  return (
    <div className="admin">
      <aside className={`sidebar${open ? ' open' : ''}`}>
        <div className="sb-brand row" style={{ gap: 8 }}>
          <img src="/brand/mark-gold.png" alt="" width={20} height={20} style={{ display: 'block' }} />
          尘光映画 <span className="fs12 muted">· 管理后台</span>
        </div>
        <nav onClick={() => setOpen(false)}>
          {ITEMS.map((i) => (
            <NavLink
              key={i.to}
              to={i.to}
              end={i.exact}
              className={({ isActive }) => (isActive ? 'on' : '')}
            >
              <i.icon size={16} />
              {i.label}
              {i.to === '/admin' && todoCount > 0 && (
                <span className="sb-badge">{todoCount > 99 ? '99+' : todoCount}</span>
              )}
            </NavLink>
          ))}
        </nav>
        <div className="sb-foot">
          <Link to="/" className="btn btn-ghost btn-sm btn-block mb8">
            <ImageIcon size={14} /> 返回前台
          </Link>
          <button className="btn btn-ghost btn-sm btn-block" onClick={logout}>
            <LogOut size={14} /> 退出登录
          </button>
        </div>
      </aside>

      <div className="admin-main">
        <div className="admin-top">
          <button className="btn btn-ghost btn-sm sb-toggle" onClick={() => setOpen((v) => !v)}>
            <Menu size={16} />
          </button>
          <div className="h3 mb0">{title}</div>
          <div className="spacer" />
          <span className="tag tag-ok">真实数据</span>
          <span className="tag tag-gold">管理员</span>
        </div>
        <div className="admin-body">
          <Outlet />
        <div className="center muted fs12" style={{ padding: '18px 0 8px', opacity: 0.5 }}>
          后台版本 {typeof __BUILD_ID__ !== 'undefined' ? __BUILD_ID__ : 'dev'}
        </div>
        </div>
      </div>
    </div>
  )
}
