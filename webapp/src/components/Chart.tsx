export function BarChart({
  data, alt, unit,
}: { data: { label: string; value: number }[]; alt?: boolean; unit?: string }) {
  const max = Math.max(1, ...data.map((d) => d.value))
  return (
    <div className="chart">
      {data.map((d) => (
        <div className="bar-wrap" key={d.label}>
          <div className="bar-val">{d.value > 0 ? `${d.value}${unit ?? ''}` : ''}</div>
          <div
            className={`bar${alt ? ' alt' : ''}`}
            style={{ height: `${Math.max(3, (d.value / max) * 100)}%` }}
            title={`${d.label}：${d.value}${unit ?? ''}`}
          />
          <div className="bar-label">{d.label}</div>
        </div>
      ))}
    </div>
  )
}
