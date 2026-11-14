import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { backendStudios } from '../services/backend'
import type { Studio } from '../types'
import { Button, CardSkeletonGrid, Empty, Tag } from '../components/ui'

export default function StudioList() {
  const [list, setList] = useState<Studio[] | null>(null)

  useEffect(() => {
    let alive = true
    backendStudios.list()
      .then((rows) => {
        if (!alive) return
        setList(rows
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
          })))
      })
      .catch(() => { if (alive) setList([]) })
    return () => { alive = false }
  }, [])

  return (
    <div className="page">
      <h1 className="h1 serif">摄影棚预约</h1>
      <p className="sub mb16">选好档期直接下单，到店拍摄。</p>

      {list === null ? (
        <CardSkeletonGrid n={6} />
      ) : list.length === 0 ? (
        <Empty text="还没有可预约的影棚" />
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
                  <Tag>{s.area} ㎡</Tag>
                  <Tag>容纳 {s.capacity} 人</Tag>
                </div>
                <p className="sub" style={{ minHeight: 38 }}>{s.description || '—'}</p>
                <div className="row-between mt12">
                  <div>
                    <span className="gold" style={{ fontSize: 20, fontWeight: 600 }}>
                      ¥{s.pricePerHour}
                    </span>
                    <span className="muted fs12"> /档（2 小时）</span>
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
