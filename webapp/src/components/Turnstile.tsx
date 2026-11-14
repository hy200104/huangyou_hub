import { useEffect, useRef } from 'react'

declare global {
  interface Window {
    turnstile?: {
      render: (el: HTMLElement, opts: Record<string, unknown>) => string
      remove: (id: string) => void
      reset: (id?: string) => void
    }
  }
}

const SCRIPT_SRC = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit'

function loadScript(): Promise<void> {
  if (window.turnstile) return Promise.resolve()
  const existing = document.querySelector<HTMLScriptElement>(`script[src="${SCRIPT_SRC}"]`)
  if (existing) {
    return new Promise((resolve) => {
      if (window.turnstile) return resolve()
      existing.addEventListener('load', () => resolve())
    })
  }
  return new Promise((resolve, reject) => {
    const s = document.createElement('script')
    s.src = SCRIPT_SRC
    s.async = true
    s.defer = true
    s.onload = () => resolve()
    s.onerror = () => reject(new Error('验证码组件加载失败，请检查网络'))
    document.head.appendChild(s)
  })
}

/** Cloudflare Turnstile 人机校验；siteKey 为空时不渲染任何东西 */
export function Turnstile({
  siteKey, onToken, onError,
}: { siteKey: string; onToken: (t: string) => void; onError?: (m: string) => void }) {
  const ref = useRef<HTMLDivElement>(null)
  const widgetId = useRef<string | null>(null)
  // 回调放进 ref：父组件每次渲染都会传新函数，若放进依赖会导致组件反复重建、token 丢失
  const cb = useRef({ onToken, onError })
  cb.current = { onToken, onError }

  useEffect(() => {
    if (!siteKey || !ref.current) return
    let cancelled = false

    loadScript()
      .then(() => {
        if (cancelled || !ref.current || !window.turnstile) return
        widgetId.current = window.turnstile.render(ref.current, {
          sitekey: siteKey,
          theme: 'dark',
          callback: (token: string) => cb.current.onToken(token),
          'expired-callback': () => cb.current.onToken(''),
          'error-callback': () => {
            cb.current.onToken('')
            cb.current.onError?.('人机验证加载失败')
          },
        })
      })
      .catch((e: Error) => cb.current.onError?.(e.message))

    return () => {
      cancelled = true
      if (widgetId.current && window.turnstile) {
        try { window.turnstile.remove(widgetId.current) } catch { /* ignore */ }
        widgetId.current = null
      }
    }
  }, [siteKey])

  if (!siteKey) return null
  return <div ref={ref} style={{ marginTop: 14, minHeight: 65 }} />
}
