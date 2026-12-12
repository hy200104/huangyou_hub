/**
 * 真实后端适配层。
 *
 * 目标：让后台页面能读线上 Dart 服务的数据，而不是 mock。
 * 用法：在 .env.local 里设置
 *   VITE_API_BASE=https://huangyou.win
 * 不设置则退回 mock（便于离线开发）。
 *
 * ⚠️ 数据模型差异（重要）：
 *   线上后端是「次卡」模型（充 2000 得 10 次），没有金额余额；
 *   mock 是「储值余额」模型。适配器把「剩余次数」映射为 timesBalance，
 *   余额相关字段为 0 且页面不展示，避免误导。
 */
import type {
  EventShow, PhotoShootBooking, StudioBooking, User,
} from '../types'

// 同源部署时 VITE_API_BASE 为空串，因此单独用 VITE_BACKEND 作为开关
const RAW_BASE = import.meta.env.VITE_API_BASE as string | undefined
const BASE = (RAW_BASE ?? '').replace(/\/$/, '')



interface ApiOk<T> { ok: true; data: T }
interface ApiErr { ok: false; error: { code: string; message: string } }

async function call<T>(path: string, init?: RequestInit): Promise<T> {
  const res = await fetch(`${BASE}${path}`, {
    credentials: 'include',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    ...init,
  })
  const text = await res.text()
  let json: ApiOk<T> | ApiErr
  try {
    json = JSON.parse(text)
  } catch {
    throw new Error(`接口返回非 JSON（HTTP ${res.status}）`)
  }
  if (res.status === 401) {
    const hook = (globalThis as any).__studioOn401
    if (typeof hook === 'function') hook()
  }
  if (!json.ok) throw new Error(json.error?.message ?? `请求失败（HTTP ${res.status}）`)
  return json.data
}

const post = <T>(path: string, form: Record<string, string | number | undefined | null>) =>
  call<T>(path, {
    method: 'POST',
    body: new URLSearchParams(
      // undefined / null 必须直接丢掉：
      // 否则会被 String() 变成字面量 "undefined"，后端会当成一个真实的 id 去查。
      // 空字符串要保留，它表示"清空这个字段"。
      Object.entries(form)
        .filter(([, v]) => v !== undefined && v !== null)
        .map(([k, v]) => [k, String(v)]),
    ).toString(),
  })

// ---------------- 认证 ----------------
const MARK_KEY = 'studio_backend_admin'

/**
 * 真实后端的登录态。
 * Cookie 是 httpOnly 的，JS 读不到，所以另存一个非敏感标记用于路由守卫。
 * 真正的鉴权仍然由服务端 401 决定——标记只是避免刷新后被踢回登录页。
 */
export const backendStaff = {
  all: () => call<{
    whitelistEnabled: boolean
    items: { id: string; name: string; loginName: string; role: string; status: string; createdAt: string }[]
  }>('/api/v1/admin/staff'),
  save: (f: { id?: string; name: string; loginName: string; password?: string; role?: string }) =>
    post<{ id: string }>('/api/v1/admin/staff', {
      id: f.id ?? '', name: f.name, loginName: f.loginName,
      password: f.password ?? '', role: f.role ?? 'manager',
    }),
  toggle: (id: string) => post<{ id: string; status: string }>(`/api/v1/admin/staff/${id}/toggle`, {}),
  remove: (id: string) => post<{ id: string }>(`/api/v1/admin/staff/${id}/delete`, {}),
}

export const backendAuth = {
  async login(loginName: string, password: string, password2 = '') {
    const r = await post<{ id: string; firstLogin?: boolean }>('/api/v1/login', {
      loginName, password, password2,
    })
    try { localStorage.setItem(MARK_KEY, '1') } catch { /* 隐私模式忽略 */ }
    return r
  },
  async logout() {
    try { localStorage.removeItem(MARK_KEY) } catch { /* ignore */ }
    return post<boolean>('/api/v1/logout', {})
  },
  async me() {
    return call<{ id: string; name: string; role: string } | null>('/api/v1/me')
  },
  isMarked(): boolean {
    try { return localStorage.getItem(MARK_KEY) === '1' } catch { return false }
  },
  clearMark() {
    try { localStorage.removeItem(MARK_KEY) } catch { /* ignore */ }
  },
}

// ---------------- 会员自助（手机号 + 4 位取件码） ----------------
const MEMBER_MARK = 'studio_member_login'

export interface BackendMemberMe {
  id: string
  name: string
  phone: string
  status: string
  timesBalance: number
  nearestExpiry: string | null
  batches: {
    id: string; totalTimes: number; remainingTimes: number
    unitValueCents: number; expiryDate: string
  }[]
  recharges: {
    id: string; orderNo: string; payCents: number
    totalTimes: number; status: string; createdAt: string
  }[]
}

export const backendMemberAuth = {
  async login(phone: string, pin: string) {
    const r = await post<{ name: string }>('/api/v1/member/login', { phone, pin })
    try { localStorage.setItem(MEMBER_MARK, '1') } catch { /* ignore */ }
    return r
  },
  async register(phone: string, pin: string, name?: string) {
    const r = await post<{ id: string; name: string; pin: string }>('/api/v1/member/register', { phone, pin, name })
    try { localStorage.setItem(MEMBER_MARK, '1') } catch { /* ignore */ }
    return r
  },
  async logout() {
    try { localStorage.removeItem(MEMBER_MARK) } catch { /* ignore */ }
    return post<boolean>('/api/v1/member/logout', {})
  },
  me: () => call<BackendMemberMe>('/api/v1/member/me'),
  bookings: () => call<{
    studio: {
      id: string; orderNo: string; studioName: string
      startAt: string; endAt: string; amountCents: number
      depositPaidCents: number; status: string
    }[]
    photo: {
      id: string; orderNo: string; serviceName: string; theme: string
      date: string; period: string; amountCents: number; status: string
    }[]
    event: {
      id: string; orderNo: string; voucherCode: string; eventName: string
      slotTime: string; cosName: string; expectedShots: number
      amountCents: number; status: string
    }[]
  }>('/api/v1/member/bookings'),
  isMarked(): boolean {
    try { return localStorage.getItem(MEMBER_MARK) === '1' } catch { return false }
  },
  clearMark() {
    try { localStorage.removeItem(MEMBER_MARK) } catch { /* ignore */ }
  },
  redeemCoupon: (code: string) => post<{
    templateName: string; timesAdded: number; expiryDate: string; scope: Record<string, unknown>
  }>('/api/v1/member/coupons/redeem', { code }),
}

export interface CouponTemplate {
  id: string; name: string; description: string; kind: string; rightsJson: string
  validDays: number; expiryAt?: string; totalQuantity: number; redeemedCount: number; createdAt: string
}
export interface CouponCodeItem {
  id: string; code: string; templateId: string; templateName: string; status: string
  memberId?: string; memberPhone?: string; batchId?: string; redeemedAt?: string; createdAt: string
}

export const backendCoupons = {
  redeemByPin: (phone: string, pin: string, code: string) => post<{
    templateName: string; timesAdded: number; expiryDate: string; scope: Record<string, unknown>
  }>('/api/v1/coupons/redeem-by-pin', { phone, pin, code }),
  templates: () => call<CouponTemplate[]>('/api/v1/admin/coupons/templates'),
  createTemplate: (f: { name: string; description?: string; kind: string; rightsJson: string; validDays?: number; expiryAt?: string }) =>
    post<{ id: string; name: string }>('/api/v1/admin/coupons/templates', f),
  generateCodes: (templateId: string, count: number) =>
    post<{ count: number; codes: string[] }>('/api/v1/admin/coupons/generate', { templateId, count }),
  codes: (templateId?: string, status?: string) =>
    call<CouponCodeItem[]>('/api/v1/admin/coupons/codes?templateId=' + (templateId || '') + '&status=' + (status || '')),
}

// ---------------- 看板 ----------------
export interface BackendOverview {
  todayBookings: number
  pending: number
  monthRevenueCents: number
  monthCashCents: number
  liabilityTimes: number
  liabilityCents: number
  trend: { date: string; bookings: number; cashCents: number }[]
  recentBookings: {
    orderNo: string; customer: string; studio: string
    startAt: string; status: string; amountCents: number
  }[]
}

export const backendDashboard = {
  overview: () => call<BackendOverview>('/api/v1/overview'),
}

// ---------------- 会员 ----------------
export interface BackendMember {
  id: string
  name: string
  phone: string
  note: string | null
  status: 'normal' | 'frozen' | 'closed'
  timesBalance: number
  nearestExpiry: string | null
  /** 注册通道：track2=场照/正片，studio=预约影棚，null=未知 */
  source?: string | null
  sourceLabel?: string
  createdAt: string
}

export interface BackendMemberPage {
  total: number; page: number; pageSize: number; items: BackendMember[]
}

export interface BackendPlan {
  id: string; name: string; payCents: number; totalTimes: number; expiryMonths: number
}

export const backendConfig = {
  public: () => call<{
    turnstileSiteKey: string; shopName: string
    photoPriceCents: number; photoServiceName: string
    payQrWechat: string | null; payQrAlipay: string | null; payNotice: string
    shopAddress: string; shopLat: string; shopLng: string; shopPhone: string
    photoQrWechat: string | null; photoQrAlipay: string | null
  }>('/api/v1/public/config'),
  admin: () => call<{
    turnstileSiteKey: string; turnstileSecretSet: boolean
    photoQrWechat: string | null; photoQrAlipay: string | null
    turnstileEnabled: boolean; gatePassHours: number
    photoPriceCents: number; photoServiceName: string
    payQrWechat: string | null; payQrAlipay: string | null; payNotice: string
    shopName: string; shopAddress: string; shopLat: string; shopLng: string; shopPhone: string
  }>('/api/v1/admin/config'),
  save: (f: {
    photoPriceCents?: number; photoServiceName?: string
    shopName?: string; shopAddress?: string; shopLat?: string; shopLng?: string; shopPhone?: string
    payNotice?: string
    turnstileSiteKey?: string; turnstileSecret?: string; disable?: string
    turnstileEnabled?: string; gatePassHours?: string
  }) =>
    post<{
      turnstileSiteKey: string; turnstileSecretSet: boolean
      turnstileEnabled: boolean; gatePassHours: number
    }>('/api/v1/admin/config', f),
}

export interface BackendRechargeRow {
  id: string; orderNo: string; memberId: string; memberName: string; memberPhone: string
  payCents: number; totalTimes: number; unitValueCents: number
  expiryDate: string; channel: string; status: string; createdAt: string
}

export interface BackendPlanAdmin {
  id: string; name: string; payCents: number; totalTimes: number
  expiryMonths: number; active: boolean
}

export const backendMemberAdmin = {
  recharges: (q: {
    keyword?: string; from?: string; to?: string
    channel?: string; status?: string; page?: number; pageSize?: number
  } = {}) => {
    const p = new URLSearchParams()
    Object.entries(q).forEach(([k, v]) => {
      if (v !== undefined && v !== null && v !== '') p.set(k, String(v))
    })
    p.set('page', String(q.page ?? 1))
    p.set('pageSize', String(q.pageSize ?? 10))
    return call<{ total: number; page: number; pageSize: number; items: BackendRechargeRow[] }>(
      `/api/v1/admin/recharges?${p}`)
  },
  plans: () => call<BackendPlanAdmin[]>('/api/v1/admin/plans'),
  savePlan: (f: { id?: string; name: string; pay: number; times: number; months: number }) =>
    post<{ id: string }>('/api/v1/admin/plans', {
      id: f.id ?? '',
      name: f.name,
      pay: f.pay,
      times: f.times,
      months: f.months,
    }),
  togglePlan: (id: string) =>
    post<{ active: boolean }>(`/api/v1/admin/plans/${id}/toggle`, {}),
  removePlan: (id: string) =>
    post<{ id: string }>(`/api/v1/admin/plans/${id}/delete`, {}),
  rechargeOrders: (status = 'pending') =>
    call<{
      id: string; orderNo: string; phone: string; contactName: string
      planName: string; payCents: number; times: number; confirmCode: string
      status: string; createdAt: string; paidAt: string | null
    }[]>(`/api/v1/admin/recharge-orders?status=${status}`),
  confirmOrder: (id: string, channel = 'wechat') =>
    post<{ id: string; orderNo: string; memberId: string; times: number; pin: string | null }>(
      `/api/v1/admin/recharge-orders/${id}/confirm`, { channel }),
  cancelOrder: (id: string, reason = '顾客未付款') =>
    post<{ id: string; status: string }>(`/api/v1/admin/recharge-orders/${id}/cancel`, { reason }),
  stats: () => call<{
    todayAmountCents: number; monthAmountCents: number
    totalAmountCents: number; paidMembers: number
  }>('/api/v1/admin/member-stats'),
}

export const backendMembers = {
  plans: () => call<BackendPlan[]>('/api/v1/recharge-plans'),
  createRechargeOrder: (f: {
    phone: string; planId: string; name?: string; turnstileToken?: string
  }) =>
    post<{
      orderNo: string; payCents: number; times: number; planName: string
      confirmCode: string; status: string; reused: boolean
      qrWechat: string | null; qrAlipay: string | null; payNotice: string
    }>('/api/v1/public/recharge-order', f),
  rechargeOrderStatus: (f: { orderNo: string; phone: string }) =>
    post<{
      orderNo: string; status: string; payCents: number; times: number
      confirmedAt: string | null; pin: string | null
    }>('/api/v1/public/recharge-order/status', f),
  selfRecharge: (f: {
    phone: string; planId: string; name?: string; channel?: string; turnstileToken?: string
  }) =>
    post<{
      memberId: string; isNewMember: boolean; pin: string | null
      timesAdded: number; expiryDate: string; timesBalance: number
    }>('/api/v1/public/recharge', f),
  recharge: (id: string, f: {
    planId?: string; pay?: number; times?: number; months?: number
    channel?: string; requestId?: string
  }) =>
    post<{ timesAdded: number; expiryDate: string; timesBalance: number }>(
      `/api/v1/members/${id}/recharge`, f),
  adjust: (id: string, delta: number, reason: string) =>
    post<{ delta: number; timesBalance: number }>(`/api/v1/members/${id}/adjust`, { delta, reason }),
  remove: (id: string) => post<{ id: string; name: string }>(`/api/v1/members/${id}/delete`, {}),
  setStatus: (id: string, status: 'normal' | 'frozen') =>
    post<{ id: string; status: string; timesBalance: number }>(
      `/api/v1/members/${id}/status`, { status }),
  create: (f: { name: string; phone: string; note?: string; pin?: string }) =>
    post<{ id: string; name: string; phone: string }>('/api/v1/members', f),
  setPin: (id: string, pin: string) =>
    post<{ id: string }>(`/api/v1/members/${id}/pin`, { pin }),
  list: (q: { keyword?: string; page?: number; pageSize?: number } = {}) => {
    const p = new URLSearchParams()
    if (q.keyword) p.set('keyword', q.keyword)
    p.set('page', String(q.page ?? 1))
    p.set('pageSize', String(q.pageSize ?? 10))
    return call<BackendMemberPage>(`/api/v1/members?${p}`)
  },
  detail: (id: string) =>
    call<{
      id: string; name: string; phone: string; status: string
      batches: { id: string; totalTimes: number; remainingTimes: number; unitValueCents: number; expiryDate: string; status: string }[]
      recharges: { id: string; orderNo: string; payCents: number; totalTimes: number; status: string; createdAt: string }[]
    }>(`/api/v1/members/${id}`),
}

/** 后端会员 → 前端 User 形状（余额字段置 0，用 timesBalance 表达） */
export function toUser(m: BackendMember): User & { timesBalance: number; sourceLabel: string } {
  return {
    id: m.id,
    nickname: m.name,
    phone: m.phone,
    avatarColor: '#E0B060',
    balance: 0,
    totalRecharge: 0,
    status: m.status === 'closed' ? 'disabled' : m.status === 'frozen' ? 'frozen' : 'active',
    createdAt: m.createdAt,
    timesBalance: m.timesBalance,
    sourceLabel: m.sourceLabel ?? '未知',
  }
}

// ---------------- 预约 ----------------
export interface BackendBooking {
  id: string; orderNo: string; studioName: string; serviceName: string | null
  memberName: string | null; customerName: string; customerPhone: string | null
  startAt: string; endAt: string; settleMode: string
  totalCents: number; depositPaidCents: number; status: string
  remark: string | null; createdAt: string
}

export const backendBookings = {
  list: (
    q: { status?: string; keyword?: string; from?: string; to?: string; page?: number; pageSize?: number } = {},
  ) => {
    const p = new URLSearchParams()
    if (q.status) p.set('status', q.status)
    if (q.keyword) p.set('keyword', q.keyword)
    if (q.from) p.set('from', q.from)
    if (q.to) p.set('to', q.to)
    p.set('page', String(q.page ?? 1))
    p.set('pageSize', String(q.pageSize ?? 10))
    return call<{ total: number; page: number; pageSize: number; items: BackendBooking[] }>(
      `/api/v1/bookings?${p}`,
    )
  },
  deposit: (id: string, amountCents: number, channel = 'wechat') =>
    post<{ ok: boolean }>(`/api/v1/bookings/${id}/deposit`, { amountCents, channel }),
  cancel: (id: string) => post<{ ok: boolean }>(`/api/v1/bookings/${id}/cancel`, {}),
  setStatus: (id: string, status: string) =>
    post<{ id: string; status: string }>(`/api/v1/bookings/${id}/status`, { status }),
  remark: (id: string, remark: string) =>
    post<{ id: string }>(`/api/v1/bookings/${id}/remark`, { remark }),
}

/** 后端预约 → 前端 StudioBooking 形状，让现有表格组件不用改 */
export function toStudioBooking(b: BackendBooking): StudioBooking {
  const date = b.startAt.slice(0, 10)
  const startHour = b.startAt.slice(11, 16)
  const endHour = b.endAt.slice(11, 16)
  const h1 = Number(startHour.slice(0, 2))
  const h2 = Number(endHour.slice(0, 2))
  const slots: string[] = []
  for (let h = h1; h < Math.max(h2, h1 + 1); h++) {
    slots.push(`${String(h).padStart(2, '0')}:00`)
  }
  return {
    id: b.id,
    orderNo: b.orderNo,
    studioId: '',
    studioName: b.studioName,
    userId: '',
    contactName: b.customerName,
    phone: b.customerPhone ?? '',
    date,
    slots,
    hours: slots.length,
    people: 0,
    purpose: b.serviceName ?? '',
    remark: b.remark ?? '',
    amount: b.totalCents / 100,
    payMethod: 'online',
    balanceUsed: 0,
    cashPaid: b.totalCents / 100,
    depositPaid: b.depositPaidCents / 100,
    status: (b.status === 'pending_deposit' ? 'pending'
      // arrived（顾客已到店）此前落成 pending，列表会显示「待确认」并露出确认按钮；
      // 前端状态模型没有 arrived，按已确认处理才符合语义。
      : b.status === 'confirmed' || b.status === 'arrived' ? 'confirmed'
        : b.status === 'served' ? 'completed'
          : b.status === 'cancelled' ? 'cancelled' : 'pending') as StudioBooking['status'],
    adminRemark: '',
    createdAt: b.createdAt,
  }
}


// ---------------- 轨道二：正片 / 场照 ----------------
export interface BackendService {
  id: string
  name: string
  category: string
  pricingMode: 'per_hour' | 'per_package' | 'per_time'
  unitPriceCents: number
  timesCost: number
  durationMin: number
}

export interface BackendShowEvent {
  id: string; name: string; date: string; endDate?: string; venue: string; city: string
  pricePerShotCents: number
  slots: { id: string; date?: string; time: string; total: number; left: number }[]
}

export interface BackendPhotoOrder {
  id: string; orderNo: string; serviceName: string
  customerName: string; phone: string; theme: string; date: string
  period: string; startTime?: string; endTime?: string
  amountCents: number; status: string
  adminRemark: string; createdAt: string
}

export interface BackendEventOrder {
  id: string; orderNo: string; voucherCode: string; eventName: string
  slotTime: string; customerName: string; phone: string; cosName: string
  /** 多天多时段汇总，如「01-01 9:30 / 01-02 14:00」 */
  slotSummary?: string
  lineCount?: number
  series: string; expectedShots: number; amountCents: number
    isMutual?: boolean; paidAt?: string; paidNotifiedAt?: string; payChannel?: string; status: string
  adminRemark: string; createdAt: string
}

export const backendTrack2 = {
  events: () => call<BackendShowEvent[]>('/api/v1/track2/events'),

  createPhotoOrder: (f: {
    customerName: string; phone: string
    theme: string; scene: string; date: string
    startTime: string; endTime: string
    costume: string; hours: number; wechat: string
  }) => post<{
    id: string; orderNo: string; amountCents: number
    hours: number; unitPriceCents: number
  }>('/api/v1/track2/photo-orders', f),

  createEventOrder: (f: {
    customerName: string; phone: string; cosName: string; series: string
    remark: string; mutual?: string
    /** 多天多时段：每个选中项一行，角色按天各自填写 */
    items: { slotId: string; series: string; shots: number }[]
  }) =>
    post<{
      id: string; orderNo: string; voucherCode: string
      amountCents: number; unitPriceCents: number; shots: number
      isMutual: boolean; slotTime: string
      lines: { slotId: string; date: string; time: string; shots: number; amountCents: number }[]
      /** 只回传本次新生成的取件码；老会员为空串，不要当成错误 */
      pickupCode: string
    }>('/api/v1/track2/event-orders', {
      customerName: f.customerName, phone: f.phone,
      cosName: f.cosName, series: f.series, remark: f.remark,
      mutual: f.mutual ?? '',
      items: JSON.stringify(f.items),
    }),

  collectPhoto: (id: string, channel = 'wechat') =>
    post<{ id: string; amountCents: number; channel: string; paidAt: string }>(
      `/api/v1/track2/photo-orders/${id}/collect`, { channel }),

  notifyPaidPhoto: (id: string, phone: string) =>
    post<{ notified?: boolean; alreadyConfirmed?: boolean; message?: string }>(
      `/api/v1/track2/photo-orders/${id}/notify-paid`, { phone }),

  notifyPaidEvent: (id: string, phone: string) =>
    post<{ notified?: boolean; alreadyConfirmed?: boolean; message?: string }>(
      `/api/v1/track2/event-orders/${id}/notify-paid`, { phone }),

  collectEvent: (id: string, channel = 'wechat') =>
    post<{ id: string; amountCents: number; channel: string; paidAt: string }>(
      `/api/v1/track2/event-orders/${id}/collect`, { channel }),

  photoOrders: (q: { status?: string; keyword?: string; page?: number; pageSize?: number } = {}) => {
    const p = new URLSearchParams()
    if (q.status) p.set('status', q.status)
    if (q.keyword) p.set('keyword', q.keyword)
    p.set('page', String(q.page ?? 1))
    p.set('pageSize', String(q.pageSize ?? 10))
    return call<{ total: number; page: number; pageSize: number; items: BackendPhotoOrder[] }>(
      `/api/v1/track2/photo-orders?${p}`)
  },

  eventOrders: (q: { status?: string; keyword?: string; page?: number; pageSize?: number } = {}) => {
    const p = new URLSearchParams()
    if (q.status) p.set('status', q.status)
    if (q.keyword) p.set('keyword', q.keyword)
    p.set('page', String(q.page ?? 1))
    p.set('pageSize', String(q.pageSize ?? 10))
    return call<{ total: number; page: number; pageSize: number; items: BackendEventOrder[] }>(
      `/api/v1/track2/event-orders?${p}`)
  },

  setPhotoStatus: (id: string, status: string) =>
    post<{ id: string; status: string }>(`/api/v1/track2/photo-orders/${id}/status`, { status }),
  setPhotoRemark: (id: string, remark: string) =>
    post<{ id: string }>(`/api/v1/track2/photo-orders/${id}/remark`, { remark }),
  setEventRemark: (id: string, remark: string) =>
    post<{ id: string }>(`/api/v1/track2/event-orders/${id}/remark`, { remark }),
  setEventStatus: (id: string, status: string) =>
    post<{ id: string; status: string }>(`/api/v1/track2/event-orders/${id}/status`, { status }),

  overview: () => call<{
    photoOrders: number; eventOrders: number; pending: number
    todayOrders: number; todayIncomeCents: number
    monthIncomeCents: number; totalIncomeCents: number; ledger: string
  }>('/api/v1/track2/overview'),
}

export function toEventShow(e: BackendShowEvent): EventShow {
  return {
    id: e.id,
    name: e.name,
    date: e.date,
    endDate: e.endDate ?? e.date,
    venue: e.venue,
    city: e.city,
    pricePerShot: (e.pricePerShotCents ?? 0) / 100,
    coverFrom: '#3B4C8C',
    coverTo: '#1B2340',
    open: true,
    slots: e.slots.map((s) => ({
      id: s.id, date: s.date ?? e.date, time: s.time, total: s.total, left: s.left,
    })),
  }
}

const PERIOD_TEXT: Record<string, PhotoShootBooking['period']> = {
  morning: 'morning', afternoon: 'afternoon', evening: 'evening',
}

export function toPhotoBooking(o: BackendPhotoOrder): PhotoShootBooking {
  return {
    id: o.id,
    orderNo: o.orderNo,
    serviceName: o.serviceName,
    userId: '',
    contactName: o.customerName,
    phone: o.phone,
    wechat: '',
    theme: o.theme,
    scene: 'both',
    date: o.date,
    period: PERIOD_TEXT[o.period] ?? 'afternoon',
    startTime: o.startTime ?? '',
    endTime: o.endTime ?? '',
    costume: '',
    referenceUrl: '',
    amount: o.amountCents / 100,
    payMethod: 'online',
    status: (o.status === 'scheduled' ? 'scheduled'
      : o.status === 'completed' ? 'completed'
        : o.status === 'cancelled' ? 'cancelled' : 'pending'),
    adminRemark: o.adminRemark,
    createdAt: o.createdAt,
  }
}

// ---------------- 上传 ----------------

// ---------------- 影棚预约 + 核销 ----------------
export interface BackendBusy { start: string; end: string }

export interface BackendBookingDetail {
  id: string
  orderNo: string
  studioName: string
  memberName: string | null
  memberPhone: string | null
  customerName: string
  customerPhone: string | null
  startAt: string
  endAt: string
  settleMode: 'full' | 'deposit_balance'
  payMethod: 'online' | 'times_card'
  listAmountCents: number
  depositPaidCents: number
  status: string
  settled: boolean
  timesHeld: number
  timesBalance: number
  batches: { id: string; remainingTimes: number; unitValueCents: number; expiryDate: string }[]
}

export const backendBooking = {
  busy: (studioId: string, date: string) =>
    call<BackendBusy[]>(`/api/v1/bookings/busy?studioId=${studioId}&date=${date}`),
  memberByPhone: (phone: string) =>
    call<{
      isMember: boolean; memberId?: string; name?: string
      timesBalance: number; nearestExpiry?: string | null
    }>(`/api/v1/bookings/member-by-phone?phone=${phone}`),
  create: (f: {
    studioId: string; date: string; start: string; hours: number
    customerName: string; phone: string; mode: 'full' | 'deposit_balance'; deposit?: number
    payMethod?: 'online' | 'times_card'
  }) => post<{
    id: string; orderNo: string; amountCents: number
    depositRequiredCents: number; refundDeadline: string | null; memberId: string | null
  }>('/api/v1/bookings', f),
  detail: (id: string) => call<BackendBookingDetail>(`/api/v1/bookings/${id}`),
  settle: (id: string, f: { method: 'times' | 'cash'; timesNeeded?: number; cash?: number; channel?: string }) =>
    post<{
      method: string; timesUsed: number; timesValueCents: number
      cashAmountCents: number; revenueCents: number; depositAppliedCents: number
    }>(`/api/v1/bookings/${id}/settle`, f),
}

// ---------------- 影棚（后台管理） ----------------
export interface BackendStudioAdmin {
  id: string
  name: string
  capacity: number
  status: string
  styles: string[]
  areaSqm: number
  description: string
  coverFrom?: string
  coverTo?: string
  pricePerHourCents?: number
  imageUrl?: string | null
}

export const backendUploads = {
  qrcode: (which: 'wechat' | 'alipay' | 'photo-wechat' | 'photo-alipay', dataUrl: string) =>
    post<{ path: string; url: string; which: string }>(
      '/api/v1/admin/uploads/qrcode', { which, image: dataUrl }),
  studioCover: (studioId: string, dataUrl: string) =>
    post<{ path: string; url: string }>('/api/v1/admin/uploads/studio', {
      studioId,
      image: dataUrl,
    }),
}

export const backendStudios = {
  /** 用户端：只返回上架影棚，无需登录 */
  list: () => call<BackendStudioAdmin[]>('/api/v1/public/studios'),
  /** 后台：含下架影棚，需要登录 */
  all: () => call<BackendStudioAdmin[]>('/api/v1/studios'),
  save: (f: {
    id?: string; name: string; capacity: number
    pricePerHour?: number; areaSqm?: number
    /** 新建时直接带的封面（dataURL） */
    cover?: string
  }) =>
    post<{ id: string; coverImage: string | null }>("/api/v1/admin/studios", {
      id: f.id ?? '',
      name: f.name,
      capacity: f.capacity,
      pricePerHour: f.pricePerHour ?? 0,
      areaSqm: f.areaSqm ?? 0,
      cover: f.cover ?? '',
    }),
  setPrice: (id: string, pricePerHour: number) =>
    post<{ id: string; pricePerHourCents: number }>(
      `/api/v1/admin/studios/${id}/price`, { pricePerHour }),
  toggle: (id: string) => post<{ status: string }>(`/api/v1/admin/studios/${id}/toggle`, {}),
  remove: (id: string) =>
    post<{ id: string; name: string }>(`/api/v1/admin/studios/${id}/delete`, {}),
}

// ---------------- 展会与名额（后台） ----------------
export interface BackendEventAdmin {
  id: string
  name: string
  date: string
  endDate?: string
  venue: string
  city: string
  open: boolean
  pricePerShotCents: number
  slots: { id: string; date?: string; time: string; total: number; left: number }[]
}

export const backendEvents = {
  all: () => call<BackendEventAdmin[]>('/api/v1/track2/events/all'),
  save: (f: {
    id?: string; name: string; date: string; endDate?: string
    venue?: string; city?: string; pricePerShot: number
  }) =>
    post<{ id: string }>('/api/v1/admin/events', {
      id: f.id ?? '',
      name: f.name,
      date: f.date,
      endDate: f.endDate ?? f.date,
      venue: f.venue ?? '',
      city: f.city ?? '',
      pricePerShot: f.pricePerShot,
    }),
  toggle: (id: string) => post<{ open: boolean }>(`/api/v1/admin/events/${id}/toggle`, {}),
  remove: (id: string) => post<{ id: string }>(`/api/v1/admin/events/${id}/delete`, {}),
  /** 把某一天的时段一键套用到展会范围内的其他天 */
  copySlots: (eventId: string, from: string) =>
    post<{ copied: number; days: number }>(
      `/api/v1/admin/events/${eventId}/slots/copy`, { from }),

  addSlot: (eventId: string, f: { time: string; total: number; date?: string }) =>
    post<{ id: string }>(`/api/v1/admin/events/${eventId}/slots`, f),
  updateSlot: (slotId: string, f: { total: number; time?: string }) =>
    post<{ total: number; left: number }>(`/api/v1/admin/slots/${slotId}`, f),
  removeSlot: (slotId: string) => post<{ id: string }>(`/api/v1/admin/slots/${slotId}/delete`, {}),
}

// ---------------- 运营：日结 / 退款 / 审计 / 订单查询 ----------------
export interface BackendDayClose {
  date: string
  cashInCents: number
  revenueCents: number
  timesUsed: number
  rechargeCount: number
  settleCount: number
  bookingCount: number
  byChannel: { channel: string; amountCents: number }[]
  items: {
    id: string; orderNo: string; customerName: string; studioName: string
    revenueCents: number; timesUsed: number; depositAppliedCents: number
    cashCents: number; settledAt: string
  }[]
}

export const backendOps = {
  dayClose: (date: string) => call<BackendDayClose>(`/api/v1/admin/dayclose?date=${date}`),
  refund: (bookingId: string, decision: 'refund' | 'forfeit', reason: string) =>
    post<{ id: string; decision: string; amountCents: number }>(
      `/api/v1/bookings/${bookingId}/refund`, { decision, reason }),
  audit: (q: { action?: string; page?: number; pageSize?: number } = {}) => {
    const p = new URLSearchParams()
    if (q.action) p.set('action', q.action)
    p.set('page', String(q.page ?? 1))
    p.set('pageSize', String(q.pageSize ?? 20))
    return call<{
      total: number; page: number; pageSize: number
      items: {
        id: string; action: string; entityType: string; entityId: string
        staffName: string; before: string | null; after: string | null; createdAt: string
        deviceName: string; osName: string; deviceModel: string
        objectLabel: string; detailText: string
      }[]
    }>(`/api/v1/admin/audit?${p}`)
  },
  /** 顾客自助查询：手机号 + 取件码，一次拿到全部单据 */
  myOrders: (phone: string, pin: string) =>
    post<{
      member: { name: string; phone: string; timesBalance: number; status: string }
      bookings: {
        id: string; orderNo: string; title: string; startAt: string; endAt: string
        amountCents: number; depositPaidCents: number; status: string
      }[]
      photoOrders: {
        id: string; orderNo: string; title: string; date: string
        startTime: string; endTime: string; amountCents: number
        paidAt: string; paidNotifiedAt: string; status: string
      }[]
      eventOrders: {
        id: string; orderNo: string; title: string; date: string; slotTime: string
        voucherCode: string; expectedShots: number; amountCents: number
        isMutual: boolean; paidAt: string; paidNotifiedAt: string; status: string
      }[]
      recharges: {
        id: string; orderNo: string; title: string
        amountCents: number; status: string; createdAt: string
      }[]
    }>('/api/v1/orders/lookup', { phone, pin }),
}

// ---------------- 充值活动 ----------------
export interface BackendPromotion {
  id: string
  title: string
  subtitle: string
  detail: string
  badge: string
  ctaLabel: string
  ctaLink: string
  active?: boolean
  sortNo?: number
}

export const backendPromotions = {
  list: () => call<BackendPromotion[]>('/api/v1/promotions'),
  adminList: () => call<BackendPromotion[]>('/api/v1/admin/promotions'),
  save: (p: Partial<BackendPromotion>) =>
    post<{ id: string }>('/api/v1/admin/promotions', {
      id: p.id ?? '',
      title: p.title ?? '',
      subtitle: p.subtitle ?? '',
      detail: p.detail ?? '',
      badge: p.badge ?? '',
      ctaLabel: p.ctaLabel ?? '',
      ctaLink: p.ctaLink ?? '/member',
      sortNo: p.sortNo ?? 0,
    }),
  toggle: (id: string) => post<{ active: boolean }>(`/api/v1/admin/promotions/${id}/toggle`, {}),
  remove: (id: string) => post<{ id: string }>(`/api/v1/admin/promotions/${id}/delete`, {}),
}

// ---------------- 客户登记 ----------------
export const backendIntakes = {
  list: () => call<{
    id: string; code: string; name: string; phone: string; wechat: string | null
    preferDate: string | null; note: string | null; createdAt: string
  }[]>('/api/v1/intakes'),
}

// ---------------- 日结 ----------------
export const backendDayClose = {
  get: (date: string) =>
    call<{
      date: string; cashCents: number; revenueCents: number
      byChannel: { channel: string; amountCents: number }[]
    }>(`/api/v1/dayclose?date=${date}`),
}

/** 数据库备份 */
/** 支付 */
export const backendPay = {
  channels: () => call<{
    enabled: boolean
    channels: { code: string; name: string; ready: boolean }[]
  }>('/api/v1/pay/channels'),

  createIntent: (f: { orderKind: 'event' | 'photo'; orderId: string; channel: string }) =>
    post<{
      outTradeNo: string; channel: string; amountCents: number
      qrContent: string; expireAt: string
    }>('/api/v1/pay/intent', f),

  status: (outTradeNo: string) =>
    call<{ status: string; orderKind: string; orderId: string; amountCents: number; channel: string }>(
      `/api/v1/pay/intent/${outTradeNo}`),

  config: () => call<{
    enabled: boolean; mockEnabled: boolean; publicBaseUrl: string
    wechat: { mchId: string; appId: string; serialNo: string; apiV3KeySet: boolean; privateKeySet: boolean; ready: boolean }
    alipay: { appId: string; privateKeySet: boolean; publicKeySet: boolean; ready: boolean }
  }>('/api/v1/admin/pay-config'),

  saveConfig: (f: Record<string, string>) => post<{
    enabled: boolean; wechatReady: boolean; alipayReady: boolean; mockEnabled: boolean
  }>(
    '/api/v1/admin/pay-config', f),

  refund: (outTradeNo: string, reason = '', amountCents?: number) =>
    post<{ outTradeNo: string; refundCents: number; refundId: string; message: string | null }>(
      '/api/v1/admin/pay/refund',
      { outTradeNo, reason, ...(amountCents ? { amountCents } : {}) }),

  reconcile: (f: { channel: string; date?: string }) => post<{
    date: string; channel: string
    localCount: number; remoteCount: number
    localTotalCents: number; remoteTotalCents: number; diffCents: number
    balanced: boolean
    onlyLocal: string[]; onlyRemote: string[]
    amountMismatch: { outTradeNo: string; local: number; remote: number }[]
    checkedAt: string
  }>('/api/v1/admin/pay/reconcile', f),

  lastReconcile: () => call<{
    date: string; channel: string; localCount: number; remoteCount: number
    localTotalCents: number; remoteTotalCents: number; diffCents: number
    balanced: boolean; onlyLocal: string[]; onlyRemote: string[]
    amountMismatch: { outTradeNo: string; local: number; remote: number }[]
    checkedAt: string
  } | null>('/api/v1/admin/pay/reconcile'),

  intents: () => call<{
    outTradeNo: string; orderKind: string; orderId: string; channel: string
    amountCents: number; status: string; createdAt: string; paidAt: string | null
  }[]>('/api/v1/admin/pay-intents'),
}

// ---------------- 待办事项 ----------------

export interface TodoItem {
  id: string
  orderNo: string
  customerName: string
  phone: string
  when: string
  title: string
  amountCents: number
  paidCents: number
  unpaidCents: number
  status: string
  note: string
  overdue?: boolean
  paid?: boolean
  isMutual?: boolean
  paidNotifiedAt?: string
  endAt?: string
}

export interface TodoGroup {
  kind: 'studio' | 'photo' | 'event' | 'recharge' | 'anomaly'
  title: string
  hint: string
  link: string
  items: TodoItem[]
}

export interface TodoBoard {
  counts: Record<string, number>
  total: number
  generatedAt: string
  groups: TodoGroup[]
}

export const backendTodos = {
  list: () => call<TodoBoard>('/api/v1/admin/todos'),
}

// ---------------- 进站人机验证 ----------------

export interface GateStatus {
  required: boolean
  passed: boolean
  siteKey: string
  passHours: number
}

export const backendGate = {
  status: () => call<GateStatus>('/api/v1/gate/status'),
  verify: (token: string) => post<{ ok?: boolean }>('/api/v1/gate/verify', { token }),
}
