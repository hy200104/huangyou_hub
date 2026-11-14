/** 纯工具：不涉及任何数据存储 */
// 影棚按「2 小时一档」出租：9:00 起，最后一档 21:00-23:00
export const SLOT_HOURS = [9, 11, 13, 15, 17, 19, 21]
export const SLOT_HOURS_SPAN = 2

export const slotLabel = (h: number) => `${String(h).padStart(2, '0')}:00`
export const slotEndLabel = (h: number) => `${String(h + SLOT_HOURS_SPAN).padStart(2, '0')}:00`

export function csvDownload(filename: string, rows: (string | number)[][]) {
  const csv = rows
    .map((r) => r.map((c) => `"${String(c).replace(/"/g, '""')}"`).join(','))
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
