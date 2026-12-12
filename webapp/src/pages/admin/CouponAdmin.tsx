import { useEffect, useState } from 'react'
import { Plus, Copy, Check } from 'lucide-react'
import { backendCoupons, type CouponTemplate, type CouponCodeItem } from '../../services/backend'
import { Button, Field, Input, Select, StatusTag, TableSkeleton, Empty } from '../../components/ui'
import { DataTable, type Column } from '../../components/Table'
import { Modal } from '../../components/Modal'
import { useToast } from '../../components/Toast'

export default function CouponAdmin() {
  const toast = useToast()
  const [tab, setTab] = useState<'templates' | 'codes'>('templates')
  
  const [templates, setTemplates] = useState<CouponTemplate[] | null>(null)
  const [codes, setCodes] = useState<CouponCodeItem[] | null>(null)
  
  const [createOpen, setCreateOpen] = useState(false)
  const [tmplName, setTmplName] = useState('')
  const [tmplDesc, setTmplDesc] = useState('')
  const [tmplKind, setTmplKind] = useState<'studio' | 'event' | 'photo' | 'universal'>('studio')
  const [validDays, setValidDays] = useState('365')
  
  // 规则配置
  const [studioTimes, setStudioTimes] = useState('5')
  const [slotHours, setSlotHours] = useState('2')
  const [eventTimes, setEventTimes] = useState('3')
  const [shotsPerTime, setShotsPerTime] = useState('4')
  const [photoTimes, setPhotoTimes] = useState('2')
  const [hoursPerTime, setHoursPerTime] = useState('3')
  
  // 发码
  const [genOpen, setGenOpen] = useState(false)
  const [genTemplateId, setGenTemplateId] = useState('')
  const [genCount, setGenCount] = useState('10')
  const [generatedCodes, setGeneratedCodes] = useState<string[]>([])

  const [copiedCode, setCopiedCode] = useState<string | null>(null)

  const loadTemplates = () => {
    setTemplates(null)
    backendCoupons.templates().then(setTemplates).catch(() => setTemplates([]))
  }

  const loadCodes = () => {
    setCodes(null)
    backendCoupons.codes().then(setCodes).catch(() => setCodes([]))
  }

  useEffect(() => { loadTemplates() }, [])
  useEffect(() => { if (tab === 'codes') loadCodes() }, [tab])

  const handleCreateTemplate = async () => {
    if (!tmplName.trim()) { toast.push('请输入模版名称', 'err'); return }
    let rightsObj = {}
    if (tmplKind === 'studio') {
      rightsObj = { times: Number(studioTimes) || 1, slotHours: Number(slotHours) || 2 }
    } else if (tmplKind === 'event') {
      rightsObj = { times: Number(eventTimes) || 1, shotsPerTime: Number(shotsPerTime) || 4 }
    } else if (tmplKind === 'photo') {
      rightsObj = { times: Number(photoTimes) || 1, hoursPerTime: Number(hoursPerTime) || 3 }
    } else {
      rightsObj = { times: Number(studioTimes) || 1 }
    }

    try {
      await backendCoupons.createTemplate({
        name: tmplName,
        description: tmplDesc,
        kind: tmplKind,
        rightsJson: JSON.stringify(rightsObj),
        validDays: Number(validDays) || 365,
      })
      toast.push('兑换码模版创建成功')
      setCreateOpen(false)
      loadTemplates()
    } catch (e) {
      toast.push((e as Error).message, 'err')
    }
  }

  const handleGenerateCodes = async () => {
    if (!genTemplateId) { toast.push('请选择模版', 'err'); return }
    const cnt = Number(genCount) || 1
    try {
      const res = await backendCoupons.generateCodes(genTemplateId, cnt)
      setGeneratedCodes(res.codes)
      toast.push(`成功生成 ${res.count} 个兑换码`)
      loadTemplates()
    } catch (e) {
      toast.push((e as Error).message, 'err')
    }
  }

  const copyToClipboard = (text: string) => {
    navigator.clipboard.writeText(text)
    setCopiedCode(text)
    toast.push('已复制兑换码')
    setTimeout(() => setCopiedCode(null), 2000)
  }

  const tmplColumns: Column<CouponTemplate>[] = [
    { key: 'name', title: '模版名称', render: (r) => <div><b>{r.name}</b><div className="muted fs12">{r.description || '—'}</div></div> },
    { key: 'kind', title: '权益类型', render: (r) => <span className="tag">{r.kind}</span> },
    { key: 'rights', title: '权益配置', render: (r) => <span className="code fs12">{r.rightsJson}</span> },
    { key: 'valid', title: '到期天数', align: 'right', render: (r) => `${r.validDays} 天` },
    { key: 'qty', title: '发行 / 已兑换', align: 'right', render: (r) => <span><b>{r.redeemedCount}</b> / {r.totalQuantity}</span> },
    { key: 'time', title: '创建时间', render: (r) => r.createdAt.slice(0, 10) },
    {
      key: 'op', title: '操作', render: (r) => (
        <Button size="xs" onClick={() => { setGenTemplateId(r.id); setGenCount('10'); setGeneratedCodes([]); setGenOpen(true) }}>
          批量生成兑换码
        </Button>
      ),
    },
  ]

  const codeColumns: Column<CouponCodeItem>[] = [
    { key: 'code', title: '兑换码', render: (r) => (
        <span className="row" style={{ gap: 6 }}>
          <b className="code gold fs13">{r.code}</b>
          <button className="btn btn-ghost btn-xs" onClick={() => copyToClipboard(r.code)}>
            {copiedCode === r.code ? <Check size={12} color="#3FCF8E" /> : <Copy size={12} />}
          </button>
        </span>
      ) },
    { key: 'tmpl', title: '所属模版', render: (r) => r.templateName },
    { key: 'status', title: '状态', render: (r) => <StatusTag status={r.status} /> },
    { key: 'member', title: '绑定会员', render: (r) => r.memberPhone ? `${r.memberPhone}` : '—' },
    { key: 'redeemAt', title: '兑换时间', render: (r) => r.redeemedAt || '—' },
    { key: 'time', title: '创建时间', render: (r) => r.createdAt.slice(0, 16).replace('T', ' ') },
  ]

  return (
    <div>
      <div className="row-between mb16">
        <div className="tabs mb0">
          <button className={tab === 'templates' ? 'on' : ''} onClick={() => setTab('templates')}>兑换码模版</button>
          <button className={tab === 'codes' ? 'on' : ''} onClick={() => setTab('codes')}>兑换码明细</button>
        </div>
        {tab === 'templates' && (
          <Button onClick={() => setCreateOpen(true)}><Plus size={14} /> 新建模版</Button>
        )}
      </div>

      {tab === 'templates' && (
        templates === null ? <TableSkeleton rows={4} cols={6} /> : templates.length === 0 ? (
          <Empty text="暂无兑换码模版" />
        ) : (
          <DataTable columns={tmplColumns} rows={templates} />
        )
      )}

      {tab === 'codes' && (
        codes === null ? <TableSkeleton rows={6} cols={6} /> : codes.length === 0 ? (
          <Empty text="暂无兑换码记录" />
        ) : (
          <DataTable columns={codeColumns} rows={codes} />
        )
      )}

      {/* 新建模版 Modal */}
      <Modal open={createOpen} title="新建兑换码模版" onClose={() => setCreateOpen(false)}
        footer={
          <>
            <Button variant="ghost" onClick={() => setCreateOpen(false)}>取消</Button>
            <Button onClick={handleCreateTemplate}>创建模版</Button>
          </>
        }>
        <Field label="模版名称" required><Input value={tmplName} onChange={setTmplName} placeholder="例如：新春影棚 5 次卡" /></Field>
        <Field label="描述说明"><Input value={tmplDesc} onChange={setTmplDesc} placeholder="例如：含 5 次影棚体验" /></Field>
        <Field label="权益类型" required>
          <Select value={tmplKind} onChange={(v) => setTmplKind(v as any)} options={[
            { value: 'studio', label: '影棚预约权益' },
            { value: 'event', label: '展会场照权益' },
            { value: 'photo', label: '正片拍摄权益' },
            { value: 'universal', label: '通用/自定义权益' },
          ]} />
        </Field>

        {tmplKind === 'studio' && (
          <div className="form-2col">
            <Field label="兑换影棚次数" required><Input type="number" value={studioTimes} onChange={setStudioTimes} /></Field>
            <Field label="单次抵扣档数(2h/档)" required><Input type="number" value={slotHours} onChange={setSlotHours} /></Field>
          </div>
        )}
        {tmplKind === 'event' && (
          <div className="form-2col">
            <Field label="兑换场照次数" required><Input type="number" value={eventTimes} onChange={setEventTimes} /></Field>
            <Field label="单次包含张数" required><Input type="number" value={shotsPerTime} onChange={setShotsPerTime} /></Field>
          </div>
        )}
        {tmplKind === 'photo' && (
          <div className="form-2col">
            <Field label="兑换正片次数" required><Input type="number" value={photoTimes} onChange={setPhotoTimes} /></Field>
            <Field label="单次抵扣时长(小时)" required><Input type="number" value={hoursPerTime} onChange={setHoursPerTime} /></Field>
          </div>
        )}

        <Field label="兑换后生成的批次有效期(天)" required><Input type="number" value={validDays} onChange={setValidDays} /></Field>
      </Modal>

      {/* 批量生成 Modal */}
      <Modal open={genOpen} title="批量生成兑换码" onClose={() => setGenOpen(false)}
        footer={
          <>
            <Button variant="ghost" onClick={() => setGenOpen(false)}>关闭</Button>
            {generatedCodes.length === 0 && <Button onClick={handleGenerateCodes}>确认生成</Button>}
          </>
        }>
        {generatedCodes.length === 0 ? (
          <Field label="生成数量 (1-500)" required>
            <Input type="number" value={genCount} onChange={setGenCount} />
          </Field>
        ) : (
          <div>
            <div className="h4 mb8" style={{ color: '#3FCF8E' }}>成功生成 {generatedCodes.length} 个兑换码：</div>
            <div className="card card-pad" style={{ maxHeight: 200, overflowY: 'auto', background: '#0b0c0f' }}>
              {generatedCodes.map((c) => (
                <div key={c} className="row-between fs13 mb4">
                  <span className="code gold">{c}</span>
                  <button className="btn btn-ghost btn-xs" onClick={() => copyToClipboard(c)}>复制</button>
                </div>
              ))}
            </div>
          </div>
        )}
      </Modal>
    </div>
  )
}
