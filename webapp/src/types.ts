// ============ 枚举 ============
export type StudioBookingStatus = 'pending' | 'confirmed' | 'completed' | 'cancelled'
export type PhotoBookingStatus = 'pending' | 'scheduled' | 'completed' | 'cancelled'
export type EventBookingStatus = 'pending' | 'confirmed' | 'completed' | 'cancelled'
export type RechargeStatus = 'pending' | 'paid' | 'closed'
export type UserStatus = 'active' | 'disabled'

/** 支付方式（下单时） */
export type PayMethod = 'online' | 'offline' | 'times_card' | 'wechat' | 'alipay' | 'cash'
/** 充值时用的支付渠道 */
export type RechargeChannel = 'wechat' | 'alipay' | 'card'

// ============ 用户 / 会员（合并为一个账户） ============
export interface User {
  id: string
  nickname: string
  phone: string
  avatarColor: string
  balance: number // 元
  totalRecharge: number // 累计实充
  status: UserStatus
  createdAt: string
}

// ============ 摄影棚 ============
export interface Studio {
  imageUrl?: string | null
  id: string
  name: string
  coverFrom: string
  coverTo: string
  area: number // ㎡
  styles: string[] // 白棚 / 实景棚 / 暗黑风 …
  capacity: number
  pricePerHour: number
  rating: number
  description: string
  online: boolean
}

export interface StudioBooking {
  id: string
  orderNo: string
  studioId: string
  studioName: string
  userId: string
  contactName: string
  phone: string
  date: string // YYYY-MM-DD
  slots: string[] // ['09:00','10:00']
  hours: number
  people: number
  purpose: string
  remark: string
  amount: number
  payMethod: PayMethod
  balanceUsed: number // 余额抵扣金额
  cashPaid: number
  depositPaid?: number // 在线支付金额
  status: StudioBookingStatus
  adminRemark: string
  createdAt: string
}

// ============ 正片 ============
export interface PhotoShootBooking {
  id: string
  orderNo: string
  serviceName: string
  userId: string
  contactName: string
  phone: string
  wechat: string
  theme: string
  scene: 'indoor' | 'outdoor' | 'both'
  date: string
  startTime: string
  endTime: string
  period?: 'morning' | 'afternoon' | 'evening'
  costume: string
  referenceUrl: string
  paidAt?: string
  paidNotifiedAt?: string
  amount: number
  payMethod: PayMethod
  status: PhotoBookingStatus
  adminRemark: string
  createdAt: string
}

// ============ 场照 ============
export interface EventShow {
  pricePerShot?: number
  endDate?: string
  id: string
  name: string
  date: string
  venue: string
  city: string
  coverFrom: string
  coverTo: string
  slots: EventSlot[]
  open: boolean
}

export interface EventSlot {
  id: string
  time: string // '10:00-12:00'
  total: number
  left: number
}

export interface EventBooking {
  id: string
  orderNo: string
  voucherCode: string
  eventId: string
  eventName: string
  slotId: string
  slotTime: string
  userId: string
  contactName: string
  phone: string
  cosName: string
  series: string
  expectedShots: number
  remark: string
  isMutual?: boolean
  paidAt?: string
  paidNotifiedAt?: string
  amount: number
  payMethod: PayMethod
  status: EventBookingStatus
  adminRemark: string
  createdAt: string
}

// ============ 会员充值 ============
export interface RechargePackage {
  id: string
  name: string
  amount: number // 充值本金
  bonus: number // 赠送
  tag: string // 推荐 / 超值 …
  recommended: boolean
  online: boolean
}

export interface RechargeRecord {
  id: string
  orderNo: string
  userId: string
  userName: string
  amount: number
  bonus: number
  credited: number // 到账 = amount + bonus
  channel: RechargeChannel
  status: RechargeStatus
  remark: string
  createdAt: string
}

// ============ 管理端辅助 ============
export interface ListQuery {
  keyword?: string
  status?: string
  page?: number
  pageSize?: number
}
export interface PageResult<T> {
  items: T[]
  total: number
  page: number
  pageSize: number
}
