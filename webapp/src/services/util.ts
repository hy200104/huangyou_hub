/** 纯工具：不涉及任何数据存储 */
// 影棚按「2 小时一档」出租：9:00 起，最后一档 21:00-23:00
export const SLOT_HOURS = [9, 11, 13, 15, 17, 19, 21]
export const SLOT_HOURS_SPAN = 2

export const slotLabel = (h: number) => `${String(h).padStart(2, '0')}:00`
export const slotEndLabel = (h: number) => `${String(h + SLOT_HOURS_SPAN).padStart(2, '0')}:00`

export function csvDownload(filename: string, rows: (string | number)[][]) {
  const csv = rows
    .map((r) =>
      r
        .map((c) => {
          const s = String(c)
          // 以 = + - @ 制表符 回车 开头的单元格会被 Excel/WPS 当公式执行，先加前置单引号
          const safe = /^[=+\-@\t\r]/.test(s) ? `'${s}` : s
          return `"${safe.replace(/"/g, '""')}"`
        })
        .join(','),
    )
    .join('\r\n')
  const blob = new Blob([`\uFEFF${csv}`], { type: 'text/csv;charset=utf-8' })
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = filename
  a.click()
  URL.revokeObjectURL(url)
}

export function addDays(n: number, base = new Date()): Date {
  const d = new Date(base)
  d.setDate(d.getDate() + n)
  return d
}

export function ymd(d: Date): string {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

export function pad(n: number): string {
  return String(n).padStart(2, '0')
}

/** 逐日列出 [start, end] 之间的日期（YYYY-MM-DD，本地时区）
 *
 * 注意：不能用 toISOString().slice(0,10) —— 那会按 UTC 换算，
 * 在东八区会把日期整体前移一天。这里用 setDate 逐日推进，日期取本地年月日。
 */
export function daysBetween(start: string, end: string, cap = 60): string[] {
  const out: string[] = []
  if (!start) return out
  const last = end && end >= start ? end : start
  const cur = new Date(start + 'T00:00:00')
  const stop = new Date(last + 'T00:00:00')
  let guard = 0
  while (cur <= stop && guard < cap) {
    out.push(ymd(cur))
    cur.setDate(cur.getDate() + 1)
    guard++
  }
  return out.length ? out : [start]
}
