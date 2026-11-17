import { useEffect, useRef, useState, type ReactNode } from 'react'
import { ShieldCheck } from 'lucide-react'
import { backendGate } from '../services/backend'

declare global {
  interface Window {
    turnstile?: {
      render: (el: HTMLElement, opts: Record<string, unknown>) => string
      remove: (id: string) => void
      reset: (id?: string) => void
    }
  }
}

let scriptLoading: Promise<void> | null = null

/** 只加载一次 Turnstile 脚本 */
function loadScript() {
  if (scriptLoading) return scriptLoading
  scriptLoading = new Promise<void>((resolve, reject) => {
    if (window.turnstile) return resolve()
    const s = document.createElement('script')
    s.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit'
    s.async = true
    s.defer = true
    s.onload = () => resolve()
    s.onerror = () => reject(new Error('人机验证脚本加载失败，请检查网络'))
    document.head.appendChild(s)
  })
  return scriptLoading
}

/**
 * 进站人机验证。
 *
 * 打开开关时，第一次进首页会弹一次 Turnstile；通过后发一张 12 小时的票据，
 * 期间再回来不会重复验证。关闭开关或没配密钥时不弹。
 */
export default function HumanGate({ children }: { children: ReactNode }) {
  const [state, setState] = useState<'checking' | 'pass' | 'need' | 'error'>('checking')
  const [siteKey, setSiteKey] = useState('')
  const [msg, setMsg] = useState('')
  const boxRef = useRef<HTMLDivElement | null>(null)
  const widgetId = useRef<string | null>(null)

  useEffect(() => {
    let alive = true
    backendGate.status()
      .then((s) => {
        if (!alive) return
        if (s.passed || !s.required) { setState('pass'); return }
        setSiteKey(s.siteKey)
        setState('need')
      })
      .catch(() => { if (alive) setState('pass') })  // 接口挂了不挡人
    return () => { alive = false }
  }, [])

  useEffect(() => {
    if (state !== 'need' || !siteKey || !boxRef.current) return
    let cancelled = false
    loadScript().then(() => {
      if (cancelled || !boxRef.current || !window.turnstile) return
      widgetId.current = window.turnstile.render(boxRef.current, {
        sitekey: siteKey,
        theme: 'dark',
        language: 'zh-cn',
        callback: async (token: string) => {
          try {
            await backendGate.verify(token)
            setState('pass')
          } catch (e) {
            setMsg((e as Error).message)
            if (window.turnstile && widgetId.current) window.turnstile.reset(widgetId.current)
          }
        },
        'error-callback': () => setMsg('验证组件出错，请刷新页面'),
        'expired-callback': () => setMsg('验证已过期，请重新勾选'),
      })
    }).catch((e) => { setMsg((e as Error).message); setState('error') })
    return () => {
      cancelled = true
      if (window.turnstile && widgetId.current) {
        try { window.turnstile.remove(widgetId.current) } catch { /* 已移除 */ }
        widgetId.current = null
      }
    }
  }, [state, siteKey])

  if (state === 'pass') return <>{children}</>

  if (state === 'checking') {
    return <div className="page" style={{ maxWidth: 520, paddingTop: 80 }}>
      <div className="sk" style={{ height: 180, borderRadius: 16 }} />
    </div>
  }

  return (
    <div className="page" style={{ maxWidth: 520, paddingTop: 72 }}>
      <div className="card card-pad center">
        <ShieldCheck size={30} color="#E0B060" />
        <h1 className="h2 mt12">先确认一下你是真人</h1>
        <p className="sub">防止脚本刷单占名额，验证一次即可，之后 {`12`} 小时内不用再验证。</p>
        <div ref={boxRef} style={{ display: 'flex', justifyContent: 'center', marginTop: 18 }} />
        {msg && <div className="note danger mt12">{msg}</div>}
        {state === 'error' && (
          <button className="btn btn-primary mt12" onClick={() => window.location.reload()}>
            刷新重试
          </button>
        )}
      </div>
    </div>
  )
}
