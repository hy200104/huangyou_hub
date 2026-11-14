import type { ReactNode } from 'react'
import { X } from 'lucide-react'

/** 批量操作条：只有选中时才出现，避免平时占地方 */
export function BatchBar({
  count, onClear, children,
}: { count: number; onClear: () => void; children: ReactNode }) {
  if (count === 0) return null
  return (
    <div
      style={{
        display: 'flex', alignItems: 'center', gap: 10, flexWrap: 'wrap',
        padding: '10px 14px', marginBottom: 12, borderRadius: 12,
        border: '1px solid rgba(224,176,96,.35)', background: 'rgba(224,176,96,.10)',
      }}
    >
      <span className="fs13" style={{ color: 'var(--gold)' }}>
        已选 <b>{count}</b> 项
      </span>
      <span style={{ width: 1, height: 16, background: 'rgba(255,255,255,.15)' }} />
      {children}
      <div className="spacer" />
      <button className="btn btn-ghost btn-xs" onClick={onClear}>
        <X size={12} /> 取消选择
      </button>
    </div>
  )
}
