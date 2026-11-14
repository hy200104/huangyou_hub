import type { ReactNode } from 'react'

export interface Column<T> {
  key: string
  title: string
  width?: string
  align?: 'left' | 'right'
  render: (row: T) => ReactNode
}

export interface SelectionProps {
  isSelected: (id: string) => boolean
  toggle: (id: string) => void
  toggleAll: () => void
  allSelected: boolean
}

export function DataTable<T extends { id: string }>({
  columns, rows, empty, selection,
}: {
  columns: Column<T>[]
  rows: T[]
  empty?: ReactNode
  selection?: SelectionProps
}) {
  if (rows.length === 0) return <>{empty}</>
  return (
    <div className="table-wrap">
      <table className="tbl">
        <thead>
          <tr>
            {selection && (
              <th style={{ width: 40 }}>
                <input
                  type="checkbox"
                  aria-label="全选"
                  checked={selection.allSelected}
                  onChange={selection.toggleAll}
                  style={{ width: 15, height: 15, accentColor: '#E0B060' }}
                />
              </th>
            )}
            {columns.map((c) => (
              <th key={c.key} className={c.align === 'right' ? 'num' : ''} style={c.width ? { width: c.width } : undefined}>
                {c.title}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map((row) => (
            <tr key={row.id} style={selection?.isSelected(row.id) ? { background: 'rgba(224,176,96,.06)' } : undefined}>
              {selection && (
                <td data-label="选择">
                  <input
                    type="checkbox"
                    aria-label="选择该行"
                    checked={selection.isSelected(row.id)}
                    onChange={() => selection.toggle(row.id)}
                    style={{ width: 15, height: 15, accentColor: '#E0B060' }}
                  />
                </td>
              )}
              {columns.map((c) => (
                <td key={c.key} data-label={c.title} className={c.align === 'right' ? 'num' : ''}>
                  {c.render(row)}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}
