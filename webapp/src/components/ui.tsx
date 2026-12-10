import type { ChangeEvent, ReactNode } from 'react'
import { ChevronLeft, ChevronRight, Loader2, PackageOpen } from 'lucide-react'

// ---------------- Button ----------------
export function Button({
  children, onClick, variant = 'primary', size, disabled, loading, type = 'button', block, title, className,
}: {
  children: ReactNode
  onClick?: () => void
  variant?: 'primary' | 'ghost' | 'coral' | 'danger'
  size?: 'sm' | 'xs'
  disabled?: boolean
  loading?: boolean
  type?: 'button' | 'submit'
  block?: boolean
  title?: string
  className?: string
}) {
  const cls = [
    'btn',
    variant === 'primary' ? 'btn-primary' : '',
    variant === 'ghost' ? 'btn-ghost' : '',
    variant === 'coral' ? 'btn-coral' : '',
    variant === 'danger' ? 'btn-danger' : '',
    size === 'sm' ? 'btn-sm' : size === 'xs' ? 'btn-xs' : '',
    block ? 'btn-block' : '',
    className ?? '',
  ].filter(Boolean).join(' ')
  return (
    <button className={cls} onClick={onClick} disabled={disabled || loading} type={type} title={title}>
      {loading && <Loader2 size={14} className="spin" style={{ animation: 'spin 1s linear infinite' }} />}
      {children}
    </button>
  )
}

// ---------------- Field 容器 ----------------
export function Field({
  label, required, error, hint, children,
}: { label?: string; required?: boolean; error?: string; hint?: string; children: ReactNode }) {
  return (
    <div className="field">
      {label && (
        <label>
          {label}
          {required && <span className="req">*</span>}
        </label>
      )}
      {children}
      {error && <span className="err-msg">{error}</span>}
      {!error && hint && <span className="hint">{hint}</span>}
    </div>
  )
}

// ---------------- Input ----------------
export function Input({
  value, onChange, placeholder, error, type = 'text', maxLength, disabled, min, step,
}: {
  value: string | number
  onChange: (v: string) => void
  placeholder?: string
  error?: boolean
  type?: string
  maxLength?: number
  disabled?: boolean
  min?: number
  step?: number
}) {
  return (
    <input
      className={`input${error ? ' err' : ''}`}
      value={value}
      type={type}
      min={min}
      step={step}
      maxLength={maxLength}
      disabled={disabled}
      placeholder={placeholder}
      onChange={(e: ChangeEvent<HTMLInputElement>) => onChange(e.target.value)}
    />
  )
}

export function Textarea({
  value, onChange, placeholder, maxLength, error,
}: { value: string; onChange: (v: string) => void; placeholder?: string; maxLength?: number; error?: boolean }) {
  return (
    <textarea
      className={`textarea${error ? ' err' : ''}`}
      value={value}
      maxLength={maxLength}
      placeholder={placeholder}
      onChange={(e) => onChange(e.target.value)}
    />
  )
}

export function Select({
  value, onChange, options, disabled,
}: {
  value: string
  onChange: (v: string) => void
  options: { value: string; label: string }[]
  disabled?: boolean
}) {
  return (
    <select className="select" value={value} disabled={disabled}
      onChange={(e) => onChange(e.target.value)}>
      {options.map((o) => (
        <option key={o.value} value={o.value}>{o.label}</option>
      ))}
    </select>
  )
}

// ---------------- Tag ----------------
export function Tag({ children, tone = 'default' }: {
  children: ReactNode
  tone?: 'default' | 'gold' | 'coral' | 'ok' | 'info' | 'danger'
}) {
  const m: Record<string, string> = {
    default: 'tag', gold: 'tag tag-gold', coral: 'tag tag-coral',
    ok: 'tag tag-ok', info: 'tag tag-info', danger: 'tag tag-danger',
  }
  return <span className={m[tone]}>{children}</span>
}

// ---------------- Card ----------------
export function Card({ children, className = '', pad }: {
  children: ReactNode; className?: string; pad?: boolean
}) {
  return <div className={`card ${pad ? 'card-pad' : ''} ${className}`}>{children}</div>
}

// ---------------- 骨架 ----------------
export function Skeleton({ h = 16, w = '100%', r = 8 }: { h?: number; w?: string | number; r?: number }) {
  return <div className="sk" style={{ height: h, width: w, borderRadius: r }} />
}

export function CardSkeletonGrid({ n = 6 }: { n?: number }) {
  return (
    <div className="grid-3">
      {Array.from({ length: n }).map((_, i) => (
        <div key={i} className="card" style={{ overflow: 'hidden' }}>
          <Skeleton h={180} r={0} />
          <div style={{ padding: 18 }}>
            <Skeleton h={16} w="55%" />
            <div style={{ height: 10 }} />
            <Skeleton h={12} w="80%" />
            <div style={{ height: 16 }} />
            <Skeleton h={34} />
          </div>
        </div>
      ))}
    </div>
  )
}

export function TableSkeleton({ rows = 5, cols = 6 }: { rows?: number; cols?: number }) {
  return (
    <div style={{ padding: 16, display: 'flex', flexDirection: 'column', gap: 10 }}>
      {Array.from({ length: rows }).map((_, i) => (
        <div key={i} style={{ display: 'flex', gap: 10 }}>
          {Array.from({ length: cols }).map((__, j) => (
            <Skeleton key={j} h={30} w={`${100 / cols}%`} r={6} />
          ))}
        </div>
      ))}
    </div>
  )
}

// ---------------- 空状态 ----------------
export function Empty({ text = '暂无数据', children }: { text?: string; children?: ReactNode }) {
  return (
    <div className="empty">
      <PackageOpen size={34} />
      <div>{text}</div>
      {children && <div className="mt12">{children}</div>}
    </div>
  )
}

// ---------------- 分页 ----------------
export function Pagination({
  page, pageSize, total, onChange,
}: { page: number; pageSize: number; total: number; onChange: (p: number) => void }) {
  const pages = Math.max(1, Math.ceil(total / pageSize))
  const nums: number[] = []
  const start = Math.max(1, Math.min(page - 2, pages - 4))
  for (let i = start; i < start + 5 && i <= pages; i++) nums.push(i)
  return (
    <div className="pager">
      <span className="muted fs12">共 {total} 条 · 第 {page}/{pages} 页</span>
      <button className="pg" disabled={page <= 1} onClick={() => onChange(page - 1)}>
        <ChevronLeft size={14} />
      </button>
      {nums.map((n) => (
        <button key={n} className={`pg${n === page ? ' on' : ''}`} onClick={() => onChange(n)}>
          {n}
        </button>
      ))}
      <button className="pg" disabled={page >= pages} onClick={() => onChange(page + 1)}>
        <ChevronRight size={14} />
      </button>
    </div>
  )
}

// ---------------- 状态标签 ----------------
const STATUS_MAP: Record<string, { text: string; tone: 'default' | 'gold' | 'coral' | 'ok' | 'info' | 'danger' }> = {
  pending: { text: '待确认', tone: 'gold' },
  confirmed: { text: '已确认', tone: 'info' },
  scheduled: { text: '已排期', tone: 'info' },
  completed: { text: '已完成', tone: 'ok' },
  cancelled: { text: '已取消', tone: 'danger' },
  paid: { text: '已支付', tone: 'ok' },
  closed: { text: '已关闭', tone: 'danger' },
  active: { text: '正常', tone: 'ok' },
  frozen: { text: '已冻结', tone: 'danger' },
  disabled: { text: '已禁用', tone: 'danger' },
}

export function StatusTag({ status }: { status: string }) {
  const s = STATUS_MAP[status] ?? { text: status, tone: 'default' as const }
  return <Tag tone={s.tone}>{s.text}</Tag>
}

export const PAY_TEXT: Record<string, string> = {
  online: '在线支付', balance: '余额支付', balance_partial: '余额抵扣',
}
export const CHANNEL_TEXT: Record<string, string> = {
  wechat: '微信支付', alipay: '支付宝', card: '充值卡',
}
