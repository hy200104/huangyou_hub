import { lazy, Suspense } from 'react'
import { Navigate, Route, Routes } from 'react-router-dom'
import UserLayout from './components/UserLayout'
import AdminLayout from './components/AdminLayout'

import Home from './pages/Home'
import StudioList from './pages/StudioList'
import StudioBookingPage from './pages/StudioBooking'
import Member from './pages/Member'
import MemberLoginPage from './pages/MemberLoginPage'
import Portrait from './pages/Portrait'
import EventPage from './pages/Event'
import MyBookings from './pages/MyBookings'

const AdminLogin = lazy(() => import('./pages/admin/Login'))
const RedeemCouponPage = lazy(() => import('./pages/RedeemCouponPage'))
const Privacy = lazy(() => import('./pages/Privacy'))
const Dashboard = lazy(() => import('./pages/admin/Dashboard'))
const AdminTodos = lazy(() => import('./pages/admin/Todos'))
const StudioAdmin = lazy(() => import('./pages/admin/StudioAdmin'))
const PhotoEventAdmin = lazy(() => import('./pages/admin/PhotoEventAdmin'))
const MemberAdmin = lazy(() => import('./pages/admin/MemberAdmin'))
const UserAdmin = lazy(() => import('./pages/admin/UserAdmin'))
const Settings = lazy(() => import('./pages/admin/Settings'))
const PromotionAdmin = lazy(() => import('./pages/admin/PromotionAdmin'))
const DayClose = lazy(() => import('./pages/admin/DayClose'))
const Audit = lazy(() => import('./pages/admin/Audit'))
const CouponAdmin = lazy(() => import('./pages/admin/CouponAdmin'))
export default function App() {
  return (
    <Suspense fallback={<div className="page"><div className="sk" style={{ height: 260 }} /></div>}>
    <Routes>
      {/* 用户端 */}
      <Route element={<UserLayout />}>
        <Route path="/" element={<Home />} />
        <Route path="/studio" element={<StudioList />} />
        <Route path="/studio/:id" element={<StudioBookingPage />} />
        <Route path="/member" element={<Member />} />
        <Route path="/member-login" element={<MemberLoginPage />} />
        <Route path="/portrait" element={<Portrait />} />
        <Route path="/event" element={<EventPage />} />
        <Route path="/my-bookings" element={<MyBookings />} />
        <Route path="/redeem" element={<RedeemCouponPage />} />
        <Route path="/lookup" element={<Navigate to="/my-bookings" replace />} />
        <Route path="/privacy" element={<Privacy />} />
      </Route>

      {/* 管理端 */}
      <Route path="/admin/login" element={<AdminLogin />} />
      <Route path="/admin" element={<AdminLayout />}>
        <Route index element={<Dashboard />} />
        <Route path="todos" element={<AdminTodos />} />
        <Route path="studio" element={<StudioAdmin />} />
        <Route path="photo-event" element={<PhotoEventAdmin />} />
        <Route path="member" element={<MemberAdmin />} />
        <Route path="promotion" element={<PromotionAdmin />} />
        <Route path="coupons" element={<CouponAdmin />} />
        <Route path="dayclose" element={<DayClose />} />
        <Route path="audit" element={<Audit />} />
        <Route path="user" element={<UserAdmin />} />
        <Route path="settings" element={<Settings />} />
      </Route>

      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
    </Suspense>
  )
}
