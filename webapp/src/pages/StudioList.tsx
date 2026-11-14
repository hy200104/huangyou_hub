import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { Users2, Maximize2, SlidersHorizontal } from 'lucide-react'
import { backendStudios } from '../services/backend'
import type { Studio } from '../types'
import { Button, CardSkeletonGrid, Empty, Input, Tag } from '../components/ui'

export default function StudioList() {
  const [list, setList] = useState<Studio[] | null>(null)
  const [all, setAll] = useState<Studio[]>([])
  const [keyword, setKeyword] = useState('')
  const [style, setStyle] = useState('')
  const [min, setMin] = useState('')
  const [max, setMax] = useState('')
  const [cap, setCap] = useState('')

  useEffect(() => {
    {
      backendStudios.list()
        .then((list) => {
          const mapped: Studio[] = list
            .filter((x) => x.status === 'active')
            .map((x) => ({
              id: x.id,
              name: x.name,
              coverFrom: x.coverFrom ?? '#2A2F3A',
              coverTo: x.coverTo ?? '#12151C',
              area: x.areaSqm ?? 100,
              styles: x.styles && x.styles.length > 0 ? x.styles : ['影棚'],
              capacity: x.capacity,
              pricePerHour: Math.round((x.pricePerHourCents ?? 0) / 100),
              rating: 5,
              description: x.description ?? '',
              online: x.status === 'active',
            }))
          setAll(mapped)
        })
        .catch(() => setAll([]))
    }
  }, [])

  useEffect(() => {
    let alive = true
    setList(null)
    const t = setTimeout(() => {
      backendStudios.list()
        .then((rows) => {
          const mapped: Studio[] = rows
            .filter((x) => x.status === 'active')
            .map((x) => ({
              id: x.id,
              name: x.name,
              coverFrom: x.coverFrom ?? '#2A2F3A',
              coverTo: x.coverTo ?? '#12151C',
              area: x.areaSqm ?? 100,
              styles: x.styles && x.styles.length > 0 ? x.styles : ['影棚'],
              capacity: x.capacity,
              pricePerHour: Math.round((x.pricePerHourCents ?? 0) / 100),
              rating: 5,
              description: x.description ?? '',
              online: true,
              imageUrl: x.imageUrl ?? null,
            }))
          const kw = keyword.trim().toLowerCase()
          const filtered = mapped.filter((x) => {
            if (kw && !x.name.toLowerCase().includes(kw)
              && !x.description.toLowerCase().includes(kw)
              && !x.styles.some((t) => t.includes(kw))) return false
            if (style && !x.styles.includes(style)) return false
            if (min && x.pricePerHour < Number(min)) return false
            if (max && x.pricePerHour > Number(max)) return false
            if (cap && x.capacity < Number(cap)) return false
            return true
          })
          if (alive) setList(filtered)
        })
        .catch(() => { if (alive) setList([]) })
    }, 180)
    return () => { alive = false; clearTimeout(t) }
  }, [keyword, style, min, max, cap])

  const styles = useMemo(
    () => Array.from(new Set(all.flatMap((s) => s.styles))),
    [all],
  )

  return (
    <div className="page">
      <h1 className="h1 serif">摄影棚预约</h1>
      <p className="sub mb16">按风格、价格、容纳人数筛选，选好档期直接下单。</p>

      <div className="filters">
        <div className="f" style={{ flex: 1, minWidth: 200 }}>
          <label>关键词</label>
          <Input value={keyword} onChange={setKeyword} placeholder="棚名 / 风格，如「白棚」" />
        </div>
        <div className="f">
          <label>风格</label>
          <select className="select" value={style} onChange={(e) => setStyle(e.target.value)}>
            <option value="">全部风格</option>
            {styles.map((s) => <option key={s} value={s}>{s}</option>)}
          </select>
        </div>
        <div className="f">
          <label>最低价</label>
          <Input value={min} onChange={setMin} placeholder="¥" type="number" />
        </div>
        <div className="f">
          <label>最高价</label>
          <Input value={max} onChange={setMax} placeholder="¥" type="number" />
        </div>
        <div className="f">
          <label>至少容纳</label>
          <Input value={cap} onChange={setCap} placeholder="人数" type="number" />
        </div>
        <button
          className="btn btn-ghost btn-sm"
          onClick={() => { setKeyword(''); setStyle(''); setMin(''); setMax(''); setCap('') }}
        >
          <SlidersHorizontal size={14} /> 重置
        </button>
      </div>

      {list === null ? (
        <CardSkeletonGrid n={6} />
      ) : list.length === 0 ? (
        <Empty text="没有符合条件的影棚，试试放宽筛选" />
      ) : (
        <div className="grid-3">
          {list.map((s) => (
            <div key={s.id} className="card hoverable" style={{ overflow: 'hidden' }}>
              <div
                className="cover"
                style={{
                  background: s.imageUrl
                    ? `center/cover no-repeat url("${s.imageUrl}")`
                    : `linear-gradient(135deg, ${s.coverFrom}, ${s.coverTo})`,
                }}
              >
                {s.imageUrl && (
                  <div
                    aria-hidden
                    style={{
                      position: 'absolute', inset: 0,
                      background: 'linear-gradient(180deg, rgba(0,0,0,.05) 30%, rgba(0,0,0,.62))',
                    }}
                  />
                )}
                <div className="cover-txt">
                  <div className="cover-title">{s.name}</div>
                  <div className="cover-sub">{s.styles.join(' · ')}</div>
                </div>
                <div style={{ position: 'absolute', top: 14, right: 16, zIndex: 1 }}>
                  <span className="rating">★ {s.rating.toFixed(1)}</span>
                </div>
              </div>
              <div className="card-body">
                <div className="row" style={{ gap: 8, marginBottom: 10 }}>
                  {s.styles.map((t) => <Tag key={t}>{t}</Tag>)}
                </div>
                <div className="row muted fs12" style={{ gap: 16, marginBottom: 14 }}>
                  <span className="row" style={{ gap: 4 }}><Maximize2 size={13} /> {s.area} ㎡</span>
                  <span className="row" style={{ gap: 4 }}><Users2 size={13} /> 可容纳 {s.capacity} 人</span>
                </div>
                <div className="row-between">
                  <div>
                    <span className="gold serif" style={{ fontSize: 22 }}>¥{s.pricePerHour}</span>
                    <span className="muted fs12"> / 小时</span>
                  </div>
                  <Link to={`/studio/${s.id}`} className="btn btn-primary btn-sm">立即预约</Link>
                </div>
              </div>
            </div>
          ))}
        </div>
      )}
      <div className="mt24 center">
        <Link to="/my-bookings">
          <Button variant="ghost">查看我的预约</Button>
        </Link>
      </div>
    </div>
  )
}
