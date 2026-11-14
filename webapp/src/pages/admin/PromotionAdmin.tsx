import { useCallback, useEffect, useState } from 'react'
import { Megaphone, Plus } from 'lucide-react'
import { backendPromotions, type BackendPromotion } from '../../services/backend'
import { Button, Empty, Field, Input, TableSkeleton, Tag } from '../../components/ui'
import { Modal } from '../../components/Modal'
import { useToast } from '../../components/Toast'

const EMPTY: Partial<BackendPromotion> = {
  title: '', subtitle: '', detail: '', badge: '',
  ctaLabel: '查看我的会员卡', ctaLink: '/member', sortNo: 0,
}

export default function PromotionAdmin() {
  const toast = useToast()
  const [rows, setRows] = useState<BackendPromotion[] | null>(null)
  const [edit, setEdit] = useState<Partial<BackendPromotion> | null>(null)

  const load = useCallback(() => {
    backendPromotions.adminList().then(setRows).catch(() => setRows([]))
  }, [])

  useEffect(() => { load() }, [load])

  const save = async () => {
    if (!edit) return
    if (!edit.title?.trim()) { toast.push('请填写活动标题', 'err'); return }
    try {
      await backendPromotions.save({
        id: edit.id,
        title: edit.title.trim(),
        subtitle: edit.subtitle ?? '',
        detail: edit.detail ?? '',
        badge: edit.badge ?? '',
        ctaLabel: edit.ctaLabel ?? '',
        ctaLink: edit.ctaLink ?? '/member',
        sortNo: edit.sortNo ?? 0,
      })
      toast.push('活动已保存')
      setEdit(null)
      load()
    } catch (e) {
      toast.push((e as Error).message, 'err')
    }
  }

  return (
    <div>
      <div className="row-between mb16">
        <div>
          <div className="h3 mb0 row" style={{ gap: 8 }}><Megaphone size={16} /> 充值活动</div>
          <div className="sub">这里配置的内容会显示在用户端首页「充值活动」板块；没有启用的活动时，首页显示默认提醒。</div>
        </div>
        <Button size="sm" onClick={() => setEdit({ ...EMPTY })}>
          <Plus size={14} /> 新增活动
        </Button>
      </div>

      {rows === null ? <TableSkeleton rows={3} cols={5} /> : rows.length === 0 ? (
        <Empty text="还没有充值活动">
          <div className="sub" style={{ marginBottom: 12 }}>
            用户端首页现在显示的是默认提醒：「当前没有进行中的充值活动」。
          </div>
          <Button size="sm" onClick={() => setEdit({ ...EMPTY })}>
            <Plus size={14} /> 创建第一个活动
          </Button>
        </Empty>
      ) : (
        <div className="table-wrap">
          <table className="tbl">
            <thead>
              <tr>
                <th>标题</th><th>副标题</th><th>角标</th>
                <th className="num">排序</th><th>状态</th><th>操作</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={r.id}>
                  <td data-label="标题"><b>{r.title}</b></td>
                  <td data-label="副标题" className="muted fs13">{r.subtitle || '—'}</td>
                  <td data-label="角标">{r.badge ? <Tag tone="coral">{r.badge}</Tag> : '—'}</td>
                  <td data-label="排序" className="num">{r.sortNo}</td>
                  <td data-label="状态">
                    {r.active ? <Tag tone="ok">展示中</Tag> : <Tag>已下架</Tag>}
                  </td>
                  <td data-label="操作">
                    <div className="actions">
                      <Button size="xs" variant="ghost" onClick={() => setEdit(r)}>编辑</Button>
                      <Button
                        size="xs"
                        variant="ghost"
                        onClick={async () => {
                          await backendPromotions.toggle(r.id)
                          toast.push(r.active ? '已下架' : '已上架')
                          load()
                        }}
                      >
                        {r.active ? '下架' : '上架'}
                      </Button>
                      <Button
                        size="xs"
                        variant="danger"
                        onClick={async () => {
                          if (!confirm(`确认删除活动「${r.title}」？`)) return
                          await backendPromotions.remove(r.id)
                          toast.push('已删除')
                          load()
                        }}
                      >
                        删除
                      </Button>
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <Modal
        open={!!edit}
        title={edit?.id ? '编辑活动' : '新增活动'}
        onClose={() => setEdit(null)}
        footer={
          <>
            <Button variant="ghost" onClick={() => setEdit(null)}>取消</Button>
            <Button onClick={save}>保存</Button>
          </>
        }
      >
        {edit && (
          <>
            <Field label="活动标题" required hint="首页主文案，如「充 2000 得 10 次，再送 1 次」">
              <Input value={edit.title ?? ''} onChange={(v) => setEdit({ ...edit, title: v })} />
            </Field>
            <Field label="副标题" hint="补充说明，如「限时到本月底」">
              <Input value={edit.subtitle ?? ''} onChange={(v) => setEdit({ ...edit, subtitle: v })} />
            </Field>
            <Field label="详细说明" hint="可选，展示在标题下方">
              <Input value={edit.detail ?? ''} onChange={(v) => setEdit({ ...edit, detail: v })} />
            </Field>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 14 }}>
              <Field label="角标" hint="如「限时」「新客」，留空不显示">
                <Input value={edit.badge ?? ''} onChange={(v) => setEdit({ ...edit, badge: v })} />
              </Field>
              <Field label="排序" hint="数字小的排前面">
                <Input type="number" value={String(edit.sortNo ?? 0)}
                  onChange={(v) => setEdit({ ...edit, sortNo: Number(v) || 0 })} />
              </Field>
            </div>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 14 }}>
              <Field label="按钮文字" hint="留空则不显示按钮">
                <Input value={edit.ctaLabel ?? ''} onChange={(v) => setEdit({ ...edit, ctaLabel: v })} />
              </Field>
              <Field label="按钮跳转">
                <Input value={edit.ctaLink ?? ''} onChange={(v) => setEdit({ ...edit, ctaLink: v })} />
              </Field>
            </div>
            <div className="note">保存后立即在用户端首页生效（已上架的活动）。</div>
          </>
        )}
      </Modal>
    </div>
  )
}
