import { useCallback, useEffect, useState } from 'react'
import { Camera, CreditCard, DatabaseBackup, MapPin, Plus, ShieldCheck, Users, Wallet } from 'lucide-react'
import { backendBackup, backendConfig, backendPay, backendStaff, backendUploads } from '../../services/backend'
import { Button, Empty, Field, Input, Tag } from '../../components/ui'
import { Modal } from '../../components/Modal'
import { useToast } from '../../components/Toast'

export default function Settings() {
  const toast = useToast()
  const [siteKey, setSiteKey] = useState('')
  const [secret, setSecret] = useState('')
  const [secretSet, setSecretSet] = useState(false)
  const [gateOn, setGateOn] = useState(false)
  const [gateHours, setGateHours] = useState('12')

  // 收款码
  const [qrWechat, setQrWechat] = useState<string | null>(null)
  const [qrAlipay, setQrAlipay] = useState<string | null>(null)
  // 正片/场照专用收款码（和会员充值那张分开）
  const [photoQrWechat, setPhotoQrWechat] = useState<string | null>(null)
  const [photoQrAlipay, setPhotoQrAlipay] = useState<string | null>(null)
  const [payNotice, setPayNotice] = useState('')
  // 门店信息（首页地址与腾讯地图导航用）
  const [shopName, setShopName] = useState('')
  const [shopAddress, setShopAddress] = useState('')
  const [shopLat, setShopLat] = useState('')
  const [shopLng, setShopLng] = useState('')
  const [shopPhone, setShopPhone] = useState('')
  const [uploadingQr, setUploadingQr] = useState('')
  // 数据库备份
  const [bk, setBk] = useState<Awaited<ReturnType<typeof backendBackup.status>> | null>(null)
  const [bkBusy, setBkBusy] = useState(false)
  const [bkResult, setBkResult] = useState<Awaited<ReturnType<typeof backendBackup.create>> | null>(null)
  // 支付配置
  const [pay, setPay] = useState<Awaited<ReturnType<typeof backendPay.config>> | null>(null)
  const [payForm, setPayForm] = useState<Record<string, string>>({})
  const [paySaving, setPaySaving] = useState(false)
  const [rec, setRec] = useState<Awaited<ReturnType<typeof backendPay.lastReconcile>>>(null)
  const [recBusy, setRecBusy] = useState(false)

  // 后台账号（白名单）
  const [staff, setStaff] = useState<{
    whitelistEnabled: boolean
    items: { id: string; name: string; loginName: string; role: string; status: string; createdAt: string }[]
  } | null>(null)
  const [staffEdit, setStaffEdit] = useState<{
    id?: string; name: string; loginName: string; password: string; role: string
  } | null>(null)

  const loadStaff = useCallback(() => {
    backendStaff.all().then(setStaff).catch(() => setStaff(null))
  }, [])
  useEffect(() => { loadStaff() }, [loadStaff])

  const loadBackup = useCallback(() => {
    backendBackup.status().then(setBk).catch(() => setBk(null))
  }, [])
  useEffect(() => { loadBackup() }, [loadBackup])

  const loadPay = useCallback(() => {
    backendPay.config().then((c) => {
      setPay(c)
      setPayForm((prev) => ({ ...prev, publicBaseUrl: c.publicBaseUrl || 'https://huangyou.win' }))
    }).catch(() => setPay(null))
  }, [])
  useEffect(() => { loadPay() }, [loadPay])
  useEffect(() => { backendPay.lastReconcile().then(setRec).catch(() => setRec(null)) }, [])





  useEffect(() => {
    backendConfig.admin()
      .then((c) => {
        setSiteKey(c.turnstileSiteKey)
        setGateOn(!!c.turnstileEnabled)
        setGateHours(String(c.gatePassHours ?? 12))
        setSecretSet(c.turnstileSecretSet)
        setQrWechat(c.payQrWechat)
        setQrAlipay(c.payQrAlipay)
        setPayNotice(c.payNotice ?? '')
        setShopName(c.shopName ?? '')
        setShopAddress(c.shopAddress ?? '')
        setShopLat(c.shopLat ?? '')
        setShopLng(c.shopLng ?? '')
        setShopPhone(c.shopPhone ?? '')
      })
      .catch(() => {})
  }, [])

  return (
    <div className="col" style={{ gap: 16, maxWidth: 860 }}>
      {/* ---------- 正片 / 场照收款码（与会员充值分开） ---------- */}
      <div className="card card-pad">
        <div className="h3 row" style={{ gap: 8 }}>
          <Camera size={16} /> 正片 / 场照收款码
        </div>
        <p className="sub mb16">
          顾客提交正片或场照预约后，会弹出这里的收款码付款，扫完点「我已完成付款」通知你，
          你再在「正片/场照后台管理」点确认收款。<b>这张码和下面「收款码（会员充值）」那张是分开的</b>，
          可以放不同账号。
        </p>
        <div className="row" style={{ gap: 24, flexWrap: 'wrap' }}>
          {([
            ['photo-wechat', '微信收款码（正片/场照）', photoQrWechat],
            ['photo-alipay', '支付宝收款码（正片/场照）', photoQrAlipay],
          ] as const).map(([which, label, url]) => (
            <div key={which} className="center">
              <div style={{
                width: 150, height: 150, borderRadius: 12, overflow: 'hidden',
                background: 'rgba(255,255,255,.05)', display: 'flex',
                alignItems: 'center', justifyContent: 'center', marginBottom: 8,
              }}>
                {url
                  ? <img src={url} alt={label} style={{ width: '100%', height: '100%', objectFit: 'contain' }} />
                  : <span className="muted fs12">未上传</span>}
              </div>
              <input
                type="file"
                accept="image/png,image/jpeg,image/webp"
                disabled={uploadingQr === which}
                onChange={(e) => {
                  const f = e.target.files?.[0]
                  e.target.value = ''
                  if (!f) return
                  if (f.size > 3 * 1024 * 1024) { toast.push('图片不能超过 3MB', 'err'); return }
                  const reader = new FileReader()
                  reader.onload = async () => {
                    setUploadingQr(which)
                    try {
                      const r = await backendUploads.qrcode(which, String(reader.result))
                      if (which === 'photo-wechat') setPhotoQrWechat(r.url)
                      else setPhotoQrAlipay(r.url)
                      toast.push('收款码已上传')
                    } catch (err) {
                      toast.push((err as Error).message, 'err')
                    } finally {
                      setUploadingQr('')
                    }
                  }
                  reader.readAsDataURL(f)
                }}
                style={{ fontSize: 12, maxWidth: 150 }}
              />
              <div className="muted fs12">{label}</div>
            </div>
          ))}
        </div>
      </div>

      {/* ---------- 后台账号（白名单） ---------- */}
      <div className="card card-pad">
        <div className="row-between mb12">
          <div className="h3 row" style={{ gap: 8 }}>
            <Users size={16} /> 后台账号（白名单）
            <Tag tone={staff?.whitelistEnabled ? 'ok' : 'default'}>
              {staff?.whitelistEnabled ? `已启用 · ${staff.items.length} 个` : '未启用'}
            </Tag>
          </div>
          <Button size="sm" onClick={() => setStaffEdit({ name: '', loginName: '', password: '', role: 'manager' })}>
            <Plus size={14} /> 新增账号
          </Button>
        </div>
        <p className="sub mb12">
          一旦配了账号，登录后台就必须用「账号 + 密码」；没在名单里的账号进不来。
        </p>
        {!staff ? null : staff.items.length === 0 ? (
          <Empty text="还没有后台账号，当前仍用老板密码登录" />
        ) : (
          <div className="table-wrap">
            <table className="tbl">
              <thead>
                <tr><th>名称</th><th>登录账号</th><th>角色</th><th>状态</th><th>操作</th></tr>
              </thead>
              <tbody>
                {staff.items.map((x) => (
                  <tr key={x.id}>
                    <td data-label="名称"><b>{x.name}</b></td>
                    <td data-label="登录账号" className="code">{x.loginName}</td>
                    <td data-label="角色">
                      {x.role === 'owner' ? '老板' : x.role === 'manager' ? '店长' : '店员'}
                    </td>
                    <td data-label="状态">
                      {x.status === 'active'
                        ? <span className="tag tag-ok">可登录</span>
                        : <span className="tag">已停用</span>}
                    </td>
                    <td data-label="操作">
                      <div className="actions">
                        <Button size="xs" variant="ghost" onClick={() => setStaffEdit({
                          id: x.id, name: x.name, loginName: x.loginName, password: '', role: x.role,
                        })}>编辑</Button>
                        <Button size="xs" variant="ghost" onClick={async () => {
                          try {
                            await backendStaff.toggle(x.id)
                            toast.push(x.status === 'active' ? '已停用' : '已启用')
                            loadStaff()
                          } catch (e) {
                            toast.push((e as Error).message, 'err')
                          }
                        }}>{x.status === 'active' ? '停用' : '启用'}</Button>
                        <Button size="xs" variant="danger" onClick={async () => {
                          if (!confirm(`删除账号「${x.loginName}」？`)) return
                          try {
                            await backendStaff.remove(x.id)
                            toast.push('已删除')
                            loadStaff()
                          } catch (e) {
                            toast.push((e as Error).message, 'err')
                          }
                        }}>删除</Button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      {/* ---------- 门店信息 ---------- */}
      <div className="card card-pad">
        <div className="h3 row" style={{ gap: 8 }}>
          <MapPin size={16} /> 门店信息（首页地址 + 腾讯地图导航）
        </div>
        <p className="sub mb12">
          填了地址和经纬度后，首页会显示地址卡片和「驾车导航 / 步行导航」按钮，点击直接打开腾讯地图。
        </p>
        <Field label="门店名称">
          <Input value={shopName} onChange={setShopName} placeholder="如 尘光映画摄影工作室" />
        </Field>
        <Field label="门店地址" hint="越详细越好，会显示在首页并可被地图搜索">
          <Input value={shopAddress} onChange={setShopAddress} placeholder="如 河南省南阳市宛城区 XX 路 XX 号 X 楼" />
        </Field>
        <div className="form-2col">
          <Field label="纬度（latitude）" hint="腾讯地图里长按店铺位置可复制坐标">
            <Input value={shopLat} onChange={setShopLat} placeholder="如 32.990" />
          </Field>
          <Field label="经度（longitude）">
            <Input value={shopLng} onChange={setShopLng} placeholder="如 112.530" />
          </Field>
        </div>
        <Field label="联系电话（可选）" hint="首页显示为可拨打按钮">
          <Input value={shopPhone} onChange={setShopPhone} placeholder="如 13800000000" />
        </Field>
        <Button size="sm" onClick={async () => {
          const lat = shopLat.trim(); const lng = shopLng.trim()
          if ((lat && !/^-?\d+(\.\d+)?$/.test(lat)) || (lng && !/^-?\d+(\.\d+)?$/.test(lng))) {
            toast.push('经纬度必须是数字，例如 32.990', 'err'); return
          }
          try {
            await backendConfig.save({
              shopName: shopName.trim(),
              shopAddress: shopAddress.trim(),
              shopLat: lat,
              shopLng: lng,
              shopPhone: shopPhone.trim(),
            })
            toast.push('门店信息已保存')
          } catch (e) {
            toast.push((e as Error).message, 'err')
          }
        }}>保存门店信息</Button>
        <div className="note mt12">
          怎么拿经纬度：打开腾讯地图 → 找到店铺位置 → 长按出现大头针 → 点「复制坐标」，粘贴到这里（先纬度后经度，逗号分隔的通常是「纬度,经度」）。
        </div>
      </div>


      {/* ---------- 支付配置 ---------- */}
      <div className="card card-pad">
        <div className="row-between mb12" style={{ flexWrap: 'wrap', gap: 10 }}>
          <div className="h3 row" style={{ gap: 8, margin: 0 }}>
            <CreditCard size={16} /> 支付配置（微信 / 支付宝）
          </div>
          <div className="row" style={{ gap: 6 }}>
            <Tag tone={pay?.enabled ? 'ok' : 'danger'}>{pay?.enabled ? '在线支付已开启' : '在线支付已关闭'}</Tag>
            <Tag tone={pay?.wechat.ready ? 'ok' : 'danger'}>微信{pay?.wechat.ready ? '已就绪' : '未配置'}</Tag>
            <Tag tone={pay?.alipay.ready ? 'ok' : 'danger'}>支付宝{pay?.alipay.ready ? '已就绪' : '未配置'}</Tag>
            <Tag tone={pay?.mockEnabled ? 'info' : 'danger'}>模拟{pay?.mockEnabled ? '已开' : '关闭'}</Tag>
          </div>
        </div>

        <div className="note mb12" style={{ borderColor: pay?.enabled ? 'rgba(63,207,142,.4)' : 'rgba(224,176,96,.45)' }}>
          <div className="row-between" style={{ flexWrap: 'wrap', gap: 10 }}>
            <div style={{ flex: 1, minWidth: 220 }}>
              <b>{pay?.enabled ? '当前：在线扫码支付' : '当前：线下收款（手动确认）'}</b>
              <div className="muted fs12 mt8">
                {pay?.enabled
                  ? '顾客下单会出二维码，付款后系统自动记账。'
                  : '顾客提交预约后等店家确认，收到钱在订单列表点「确认收款」。功能代码都在，随时可以打开。'}
              </div>
            </div>
            <label className="row fs13" style={{ gap: 8, cursor: 'pointer', flex: 'none' }}>
              <input type="checkbox" checked={!!pay?.enabled}
                style={{ width: 18, height: 18, accentColor: 'var(--gold)' }}
                onChange={(e) => setPayForm({ ...payForm, payEnabled: e.target.checked ? '1' : '0' })} />
              启用在线支付
            </label>
          </div>
        </div>

        <Field label="公开访问地址" hint="拼回调地址用，必须外网能访问且是 HTTPS">
          <Input value={payForm.publicBaseUrl ?? ''} onChange={(v) => setPayForm({ ...payForm, publicBaseUrl: v })}
            placeholder="https://huangyou.win" />
        </Field>

        <div className="h3 mt16" style={{ fontSize: 14 }}>微信支付（Native 扫码）</div>
        <div className="form-2col">
          <Field label="商户号 mchid"><Input value={payForm.wechatMchId ?? pay?.wechat.mchId ?? ''}
            onChange={(v) => setPayForm({ ...payForm, wechatMchId: v })} placeholder="1900000001" /></Field>
          <Field label="AppID"><Input value={payForm.wechatAppId ?? pay?.wechat.appId ?? ''}
            onChange={(v) => setPayForm({ ...payForm, wechatAppId: v })} placeholder="wx..." /></Field>
          <Field label="证书序列号"><Input value={payForm.wechatSerialNo ?? pay?.wechat.serialNo ?? ''}
            onChange={(v) => setPayForm({ ...payForm, wechatSerialNo: v })} placeholder="商户 API 证书序列号" /></Field>
          <Field label={`APIv3 密钥${pay?.wechat.apiV3KeySet ? '（已设置，留空不改）' : ''}`}>
            <Input type="password" value={payForm.wechatApiV3Key ?? ''}
              onChange={(v) => setPayForm({ ...payForm, wechatApiV3Key: v })} placeholder="32 位" /></Field>
        </div>
        <Field label={`商户私钥 PEM${pay?.wechat.privateKeySet ? '（已设置，留空不改）' : ''}`}
          hint="apiclient_key.pem 的内容，包含 BEGIN/END 行">
          <textarea className="input" rows={3} value={payForm.wechatPrivateKey ?? ''}
            onChange={(e) => setPayForm({ ...payForm, wechatPrivateKey: e.target.value })}
            placeholder="-----BEGIN PRIVATE KEY-----" style={{ fontFamily: 'monospace', fontSize: 12 }} />
        </Field>

        <div className="h3 mt16" style={{ fontSize: 14 }}>支付宝（当面付）</div>
        <Field label="应用 AppID"><Input value={payForm.alipayAppId ?? pay?.alipay.appId ?? ''}
          onChange={(v) => setPayForm({ ...payForm, alipayAppId: v })} placeholder="2021000000000000" /></Field>
        <Field label={`应用私钥 PEM${pay?.alipay.privateKeySet ? '（已设置，留空不改）' : ''}`}>
          <textarea className="input" rows={3} value={payForm.alipayPrivateKey ?? ''}
            onChange={(e) => setPayForm({ ...payForm, alipayPrivateKey: e.target.value })}
            style={{ fontFamily: 'monospace', fontSize: 12 }} />
        </Field>
        <Field label={`支付宝公钥 PEM${pay?.alipay.publicKeySet ? '（已设置，留空不改）' : ''}`}>
          <textarea className="input" rows={3} value={payForm.alipayPublicKey ?? ''}
            onChange={(e) => setPayForm({ ...payForm, alipayPublicKey: e.target.value })}
            style={{ fontFamily: 'monospace', fontSize: 12 }} />
        </Field>

        <div className="row-between mt12" style={{ flexWrap: 'wrap', gap: 10 }}>
          <label className="row fs13" style={{ gap: 8, cursor: 'pointer' }}>
            <input type="checkbox" checked={!!pay?.mockEnabled} style={{ width: 18, height: 18, accentColor: 'var(--gold)' }}
              onChange={(e) => setPayForm({ ...payForm, mockEnabled: e.target.checked ? '1' : '0' })} />
            打开模拟支付（联调用，不产生真实扣款）
          </label>
          <Button size="sm" disabled={paySaving} onClick={async () => {
            setPaySaving(true)
            try {
              const r = await backendPay.saveConfig(payForm)
              toast.push(r.enabled
                ? `已保存 · 在线支付已开启（微信${r.wechatReady ? '就绪' : '未就绪'}）`
                : '已保存 · 在线支付仍关闭')
              setPayForm({ ...payForm, wechatApiV3Key: '', wechatPrivateKey: '', alipayPrivateKey: '', alipayPublicKey: '' })
              loadPay()
            } catch (e) { toast.push((e as Error).message, 'err') } finally { setPaySaving(false) }
          }}>{paySaving ? '保存中…' : '保存支付配置'}</Button>
        </div>

        <div className="note mt12">
          密钥只存在你自己的服务器数据库里，不会上传到任何第三方。
          微信商户号需要营业执照 + 域名 ICP 备案，开通步骤见 <code>docs/PAYMENT.md</code>。
          关闭状态下不影响现有下单流程，只是顾客端不会出现扫码支付。
        </div>

        {/* 对账 */}
        <div className="h3 mt16" style={{ fontSize: 14 }}>对账</div>
        <p className="sub mb12">
          拉取渠道官方账单，和本地记账逐笔比对。差一笔都可能意味着掉单或多记，必须查清楚。
        </p>
        <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
          <Button size="sm" variant="ghost" disabled={recBusy} onClick={async () => {
            setRecBusy(true)
            try {
              const r = await backendPay.reconcile({ channel: pay?.wechat.ready ? 'wechat' : (pay?.mockEnabled ? 'mock' : 'wechat') })
              setRec(r)
              toast.push(r.balanced ? '对账一致' : `有差异：${r.onlyLocal.length + r.onlyRemote.length + r.amountMismatch.length} 处`)
            } catch (e) { toast.push((e as Error).message, 'err') } finally { setRecBusy(false) }
          }}>{recBusy ? '对账中…' : '立即对账（今天）'}</Button>
          {rec && <Tag tone={rec.balanced ? 'ok' : 'danger'}>{rec.balanced ? '一致' : '有差异'}</Tag>}
        </div>

        {rec && (
          <div className="note mt12" style={{ borderColor: rec.balanced ? 'rgba(63,207,142,.4)' : 'rgba(255,107,91,.45)' }}>
            <div className="kv"><span className="k">对账日期</span><span className="v">{rec.date} · {rec.channel}</span></div>
            <div className="kv"><span className="k">笔数</span><span className="v">本地 {rec.localCount} / 渠道 {rec.remoteCount}</span></div>
            <div className="kv"><span className="k">金额</span><span className="v">本地 ¥{(rec.localTotalCents / 100).toFixed(2)} / 渠道 ¥{(rec.remoteTotalCents / 100).toFixed(2)}</span></div>
            <div className="kv"><span className="k">差额</span>
              <span className="v" style={{ color: rec.diffCents === 0 ? 'var(--ok)' : 'var(--coral)' }}>
                ¥{(rec.diffCents / 100).toFixed(2)}
              </span>
            </div>
            {rec.onlyLocal.length > 0 && (
              <div className="err-msg mt8">本地有、渠道没有（可能掉单或多记）：{rec.onlyLocal.join('、')}</div>
            )}
            {rec.onlyRemote.length > 0 && (
              <div className="err-msg mt8">渠道有、本地没有（可能回调丢失）：{rec.onlyRemote.join('、')}</div>
            )}
            {rec.amountMismatch.length > 0 && (
              <div className="err-msg mt8">
                金额不一致：{rec.amountMismatch.map((m) => `${m.outTradeNo}（本地 ¥${(m.local / 100).toFixed(2)} / 渠道 ¥${(m.remote / 100).toFixed(2)}）`).join('；')}
              </div>
            )}
            <div className="muted fs12 mt8">上次对账：{rec.checkedAt}</div>
          </div>
        )}
      </div>

      {/* ---------- 数据库备份 ---------- */}
      <div className="card card-pad">
        <div className="row-between mb12" style={{ flexWrap: 'wrap', gap: 10 }}>
          <div className="h3 row" style={{ gap: 8, margin: 0 }}>
            <DatabaseBackup size={16} /> 数据备份
          </div>
          <Button
            size="sm"
            disabled={bkBusy}
            onClick={async () => {
              setBkBusy(true)
              setBkResult(null)
              try {
                const r = await backendBackup.create()
                setBkResult(r)
                loadBackup()
                toast.push(r.validation.matchLive ? '备份完成，数据校验通过' : '备份完成，但行数有差异，请查看详情')
              } catch (e) {
                toast.push((e as Error).message, 'err')
              } finally {
                setBkBusy(false)
              }
            }}
          >
            {bkBusy ? '备份中…' : '立即备份'}
          </Button>
        </div>

        <div className="grid-4 mb12">
          {[
            { k: '上次备份', v: bk?.lastBackupAt ? bk.lastBackupAt.slice(5, 16) : '从未备份', c: bk?.lastBackupAt ? '#3FCF8E' : '#FF6B5B' },
            { k: '备份份数', v: `${bk?.count ?? 0} 份`, c: '#5B9BFF' },
            { k: '占用空间', v: `${(((bk?.totalBytes ?? 0)) / 1024).toFixed(0)} KB`, c: '#E0B060' },
            { k: '当前数据库', v: `${(((bk?.dbSizeBytes ?? 0)) / 1024).toFixed(0)} KB`, c: '#8B90A0' },
          ].map((x) => (
            <div className="stat" key={x.k}>
              <div className="k">{x.k}</div>
              <div className="v" style={{ color: x.c, fontSize: 18 }}>{x.v}</div>
            </div>
          ))}
        </div>

        {/* 上次校验结果 */}
        {bk?.lastCheck && bk.lastCheck.at && (
          <div className="note" style={{ borderColor: bk.lastCheck.integrityOk && bk.lastCheck.matchLive ? 'rgba(63,207,142,.4)' : 'rgba(255,107,91,.45)' }}>
            <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
              <b>{bk.lastCheck.file}</b>
              <span className="muted fs12">{bk.lastCheck.at}</span>
              <Tag>{bk.lastCheck.integrityOk ? '完整性 OK' : '完整性异常'}</Tag>
              <Tag>{bk.lastCheck.matchLive ? '行数一致' : '行数有差异'}</Tag>
              <span className="muted fs12">{bk.lastCheck.tables} 张表</span>
            </div>
          </div>
        )}

        {/* 刚做完的备份详情 */}
        {bkResult && (
          <div className="note mt12" style={{ borderColor: 'rgba(63,207,142,.45)' }}>
            <div className="h3 mb8" style={{ fontSize: 14 }}>备份完成 · {bkResult.validation.integrityOk ? '数据校验通过' : '校验异常'}</div>
            <div className="kv"><span className="k">文件</span><span className="v">{bkResult.file}</span></div>
            <div className="kv"><span className="k">大小</span><span className="v">{(bkResult.sizeBytes / 1024).toFixed(0)} KB（原库 {(bkResult.dbSizeBytes / 1024).toFixed(0)} KB）</span></div>
            <div className="kv"><span className="k">耗时</span><span className="v">{bkResult.durationMs} ms</span></div>
            <div className="kv"><span className="k">完整性检查</span><span className="v">{bkResult.validation.integrity}</span></div>
            <div className="kv"><span className="k">表数</span><span className="v">{bkResult.validation.tables}</span></div>
            <div className="kv">
              <span className="k">数据行数</span>
              <span className="v">
                {Object.entries(bkResult.validation.rows)
                  .filter(([, n]) => n > 0)
                  .map(([t, n]) => `${t} ${n}`)
                  .join(' · ') || '全部为空'}
              </span>
            </div>
            {!bkResult.validation.matchLive && (
              <div className="err-msg mt8">
                有表行数和线上不一致：{Object.entries(bkResult.validation.mismatch).map(([t, m]) => `${t}(线上${m.live}/备份${m.backup})`).join('，')}
              </div>
            )}
          </div>
        )}

        {/* 最近备份列表 */}
        {bk && bk.recent.length > 0 && (
          <div className="mt12">
            <div className="muted fs12 mb8">最近备份</div>
            {bk.recent.map((r) => (
              <div key={r.file} className="row-between fs13" style={{ padding: '6px 0', borderTop: '1px solid var(--line)' }}>
                <span>{r.file}</span>
                <span className="muted fs12">{(r.sizeBytes / 1024).toFixed(0)} KB · {r.at}</span>
              </div>
            ))}
          </div>
        )}

        <div className="muted fs12 mt12">
          备份存在服务器 <code>{bk?.dir ?? '/var/lib/studio/backups'}</code>（数据盘），只保留最近 30 份。
          每次备份都会做三件事：一致性快照、SQLite 完整性检查、和线上逐表比对行数。
          要下载到本地：<code>./deploy/pull-backup.sh root@服务器</code>
        </div>
      </div>

      {/* ---------- 收款码 ---------- */}
      <div className="card card-pad">
        <div className="h3 row" style={{ gap: 8 }}>
          <Wallet size={16} /> 收款码（真实收款）
        </div>
        <p className="sub mb16">
          顾客在充值页下单后，会看到这里的收款码。付款后你核对到账，在「会员管理 → 待确认充值」点确认，
          次数才会入账。
        </p>
        <div className="row" style={{ gap: 24, flexWrap: 'wrap' }}>
          {([['wechat', '微信收款码', qrWechat], ['alipay', '支付宝收款码', qrAlipay]] as const).map(
            ([which, label, url]) => (
              <div key={which} className="center">
                <div style={{
                  width: 150, height: 150, borderRadius: 12, overflow: 'hidden',
                  background: 'rgba(255,255,255,.05)', display: 'flex',
                  alignItems: 'center', justifyContent: 'center', marginBottom: 8,
                }}>
                  {url
                    ? <img src={url} alt={label} style={{ width: '100%', height: '100%', objectFit: 'contain' }} />
                    : <span className="muted fs12">未上传</span>}
                </div>
                <input
                  type="file"
                  accept="image/png,image/jpeg,image/webp"
                  disabled={uploadingQr === which}
                  onChange={(e) => {
                    const f = e.target.files?.[0]
                    e.target.value = ''
                    if (!f) return
                    if (f.size > 3 * 1024 * 1024) { toast.push('图片不能超过 3MB', 'err'); return }
                    const reader = new FileReader()
                    reader.onload = async () => {
                      setUploadingQr(which)
                      try {
                        const r = await backendUploads.qrcode(which, String(reader.result))
                        if (which === 'wechat') setQrWechat(r.url); else setQrAlipay(r.url)
                        toast.push(`${label}已上传`)
                      } catch (err) {
                        toast.push((err as Error).message, 'err')
                      } finally {
                        setUploadingQr('')
                      }
                    }
                    reader.readAsDataURL(f)
                  }}
                  style={{ fontSize: 12, maxWidth: 150 }}
                />
                <div className="muted fs12">{label}</div>
              </div>
            ),
          )}
        </div>
        <Field label="付款提示（选填）" hint="显示在收款码下方，如「付款后加微信 13800000000 告知」">
          <Input value={payNotice} onChange={setPayNotice} placeholder="如：付款后请截图发给客服" />
        </Field>
        <Button size="sm" onClick={async () => {
          try {
            await backendConfig.save({ payNotice })
            toast.push('已保存')
          } catch (e) {
            toast.push((e as Error).message, 'err')
          }
        }}>保存提示</Button>
      </div>

      <div className="card card-pad">
        <div className="h3 row" style={{ gap: 8, flexWrap: 'wrap' }}>
          <ShieldCheck size={16} /> 人机验证（Cloudflare Turnstile）
          <Tag tone={gateOn && secretSet ? 'ok' : 'default'}>
            {gateOn && secretSet ? '已开' : '已关'}
          </Tag>
        </div>
        <p className="sub mb16">
          开启后，顾客<b>第一次进首页</b>时验证一次，通过后 {gateHours} 小时内不再打扰。
          用来挡脚本刷单、占名额。密钥在 Cloudflare 控制台 → Turnstile 创建站点后获得，免费。
        </p>
        <div className="note mb16" style={{ borderColor: gateOn && secretSet ? 'rgba(63,207,142,.4)' : 'rgba(224,176,96,.45)' }}>
          <div className="row-between" style={{ flexWrap: 'wrap', gap: 10 }}>
            <div style={{ flex: 1, minWidth: 220 }}>
              <b>{gateOn && secretSet ? '当前：进首页要验证' : '当前：不验证，任何人直接进站'}</b>
              <div className="muted fs12 mt8">
                {gateOn && secretSet
                  ? '顾客打开首页先过一道验证，12 小时内只验一次。'
                  : '开关关着或密钥没填时不会弹验证——两样都齐了才会生效。'}
              </div>
            </div>
            <label className="row fs13" style={{ gap: 8, cursor: 'pointer', flex: 'none' }}>
              <input type="checkbox" checked={gateOn}
                style={{ width: 18, height: 18, accentColor: 'var(--gold)' }}
                onChange={(e) => setGateOn(e.target.checked)} />
              启用进站验证
            </label>
          </div>
        </div>
        <Field label="Site Key（公开，显示在前端）">
          <Input value={siteKey} onChange={setSiteKey} placeholder="0x4AAAAAAA..." />
        </Field>
        <Field label="验证通过后免验时长（小时）" hint="默认 12 小时，到期后下次进站再验一次">
          <Input value={gateHours} onChange={setGateHours} placeholder="12" />
        </Field>
        <Field
          label="Secret Key（私密，只存服务端）"
          hint={secretSet ? '已配置；留空表示不修改' : '未配置时不会开启验证'}
        >
          <Input value={secret} onChange={setSecret} placeholder="0x4AAAAAAA..." type="password" />
        </Field>
        <div className="row" style={{ gap: 10 }}>
          <Button size="sm" onClick={async () => {
            try {
              const r = await backendConfig.save({
                turnstileSiteKey: siteKey, turnstileSecret: secret,
                turnstileEnabled: gateOn ? '1' : '0',
                gatePassHours: gateHours,
              })
              setSecretSet(r.turnstileSecretSet)
              setGateOn(!!r.turnstileEnabled)
              setSecret('')
              toast.push(
                !r.turnstileSecretSet ? '已保存（还没填密钥，验证不会生效）'
                  : r.turnstileEnabled ? '已开启进站人机验证' : '已保存 · 验证仍关闭',
              )
            } catch (e) {
              toast.push((e as Error).message, 'err')
            }
          }}>保存</Button>
          {secretSet && (
            <Button size="sm" variant="danger" onClick={async () => {
              if (!confirm('关闭进站人机验证？关闭后任何人可以直接进站')) return
              try {
                await backendConfig.save({ disable: '1' })
                setSecretSet(false)
                setGateOn(false)
                toast.push('已关闭进站人机验证')
              } catch (e) {
                toast.push((e as Error).message, 'err')
              }
            }}>关闭验证</Button>
          )}
        </div>
        <div className="note mt12">
          开关和密钥两样都齐了才会真的弹验证。校验服务连不上时按「放行」处理，
          宁可少拦一次机器人，也不能让真实顾客进不来。
        </div>
      </div>

      <Modal
        open={!!staffEdit}
        title={staffEdit?.id ? '编辑后台账号' : '新增后台账号'}
        onClose={() => setStaffEdit(null)}
        footer={
          <>
            <Button variant="ghost" onClick={() => setStaffEdit(null)}>取消</Button>
            <Button onClick={async () => {
              if (!staffEdit) return
              if (!staffEdit.name.trim()) { toast.push('请填写名称', 'err'); return }
              if (!/^[A-Za-z0-9_.-]{3,24}$/.test(staffEdit.loginName.trim())) {
                toast.push('账号只能用字母/数字/下划线，3–24 位', 'err'); return
              }
              if (!staffEdit.id && staffEdit.password.length < 6) {
                toast.push('密码至少 6 位', 'err'); return
              }
              try {
                await backendStaff.save(staffEdit)
                toast.push('已保存')
                setStaffEdit(null)
                loadStaff()
              } catch (e) {
                toast.push((e as Error).message, 'err')
              }
            }}>保存</Button>
          </>
        }
      >
        {staffEdit && (
          <>
            <div className="form-2col" >
              <Field label="名称" required>
                <Input value={staffEdit.name} onChange={(v) => setStaffEdit({ ...staffEdit, name: v })} placeholder="如 小王" />
              </Field>
              <Field label="登录账号" required hint="字母/数字/下划线，3–24 位">
                <Input value={staffEdit.loginName} onChange={(v) => setStaffEdit({ ...staffEdit, loginName: v })} placeholder="如 wang" />
              </Field>
              <Field label="角色">
                <select className="input" value={staffEdit.role}
                  onChange={(e) => setStaffEdit({ ...staffEdit, role: e.target.value })}>
                  <option value="owner">老板（可管理账号）</option>
                  <option value="manager">店长</option>
                  <option value="clerk">店员</option>
                </select>
              </Field>
              <Field label={staffEdit.id ? '新密码' : '密码'} required={!staffEdit.id}
                hint={staffEdit.id ? '留空表示不修改' : '至少 6 位'}>
                <Input type="password" value={staffEdit.password}
                  onChange={(v) => setStaffEdit({ ...staffEdit, password: v })} />
              </Field>
            </div>
            <div className="note">
              只有「老板」角色能管理后台账号。改密码或停用会立即踢掉该账号已登录的会话。
            </div>
          </>
        )}
      </Modal>
    </div>
  )
}
