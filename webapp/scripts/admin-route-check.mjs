import fs from 'node:fs'
import path from 'node:path'
import { JSDOM } from 'jsdom'

const BASE = 'https://huangyou.win'
const dir = path.join(process.cwd(), 'dist')
const entry = fs.readFileSync(path.join(dir, 'index.html'), 'utf8').match(/src="\/(main\.[^"]+\.js)"/)[1]

async function visit(route, { loggedIn = false } = {}) {
  const dom = new JSDOM('<!doctype html><html><body><div id="root"></div></body></html>', {
    url: BASE + route, pretendToBeVisual: true,
  })
  const { window } = dom
  for (const k of ['window','document','navigator','location','history','localStorage','sessionStorage',
    'HTMLElement','HTMLInputElement','HTMLTextAreaElement','Element','Node','Event','MouseEvent',
    'CustomEvent','getComputedStyle','requestAnimationFrame','cancelAnimationFrame','matchMedia',
    'Blob','URL','URLSearchParams','FormData','FileReader','Headers','Response','Request']) {
    if (window[k] === undefined) continue
    try { Object.defineProperty(globalThis, k, { value: window[k], configurable: true, writable: true }) } catch {}
  }
  window.matchMedia = () => ({ matches: false, addListener(){}, removeListener(){} })
  globalThis.IS_REACT_ACT_ENVIRONMENT = true
  if (loggedIn) window.localStorage.setItem('studio_backend_admin', '1')

  const calls = []
  globalThis.fetch = async (input) => {
    const url = String(input)
    calls.push(url.replace(BASE, ''))
    return { ok: true, status: 200, headers: new Map(), text: async () => JSON.stringify({ ok: true, data: [] }) }
  }

  // 每次重新 import 需要清缓存，这里用 query 区分
  await import('file://' + path.join(dir, entry) + '?r=' + Math.random())
  await new Promise((r) => setTimeout(r, 600))
  const txt = window.document.getElementById('root')?.textContent.replace(/\s+/g, ' ').trim() ?? ''
  return { route, url: window.location.pathname + window.location.search, text: txt.slice(0, 70), calls }
}

for (const [r, opt] of [[process.argv[2] || '/admin', { loggedIn: process.argv[3] === 'in' }]]) {
  const res = await visit(r, opt)
  const blank = res.text.length === 0
  console.log(`${blank ? '❌ 空白' : '✅ 有内容'} 访问 ${r}${opt.loggedIn ? '（已登录）' : '（未登录）'}`)
  console.log(`     最终 URL: ${res.url}`)
  console.log(`     内容: ${res.text || '(空)'}`)
}
