import { useCallback, useMemo, useState } from 'react'

/** 表格多选状态。只按 id 记，切换页/重载数据后自动丢弃失效项。 */
export function useSelection<T extends { id: string }>(rows: T[] | null) {
  const [ids, setIds] = useState<string[]>([])

  // 只保留当前页里还存在的行
  const valid = useMemo(() => {
    if (!rows) return []
    const set = new Set(rows.map((r) => r.id))
    return ids.filter((id) => set.has(id))
  }, [ids, rows])

  const toggle = useCallback((id: string) => {
    setIds((prev) => (prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]))
  }, [])

  const toggleAll = useCallback(() => {
    if (!rows) return
    setIds((prev) => (prev.length === rows.length ? [] : rows.map((r) => r.id)))
  }, [rows])

  const clear = useCallback(() => setIds([]), [])

  return { selected: valid, toggle, toggleAll, clear, isSelected: (id: string) => valid.includes(id) }
}
