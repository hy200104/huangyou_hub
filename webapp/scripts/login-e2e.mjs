import fs from 'node:fs'
import path from 'node:path'
import { JSDOM } from 'jsdom'

const BASE = 'https://huangyou.win'
const dir = path.join(process.cwd(), 'dist')
const entry = fs.readFileSync(path.join(dir, 'index.html'), 'utf8').match(/src="\/(main\.[^"]+\.js)"/)[1]

const dom = new JSDOM('<!doctype html><html><body><div id="root"></div></body></html>', {
  url: BASE + '/admin/login', pretendToBeVisual: true,
})
const { window } = dom
for (const k of ['window','document','navigator','location','history','localStorage','sessionStorage',
  'HTMLElement','HTMLInputElement','HTMLTextAreaElement','Element','Node','Event','MouseEvent',
  'CustomEvent','getComputedStyle','requestAnimationFrame','cancelAnimationFrame','matchMedia',
  'Blob','URL','URLSearchParams','FormData','FileReader','Headers','Response','Request']) {
  if (window[k] === undefined) continue
  try { Object.defineProperty(globalThis, k, { value: window[k], configurable: true, writable: true }) } catch {}
}
window.matchMedia = () => ({ matches:false, addListener(){}, removeListener(){} })
globalThis.IS_REACT_ACT_ENVIRONMENT = true

// 真网络 + 简易 cookie jar（先存下原始 fetch，避免自递归）
const nodeFetch = globalThis.fetch
let cookie = ''
const log = []
globalThis.fetch = async (input, init = {}) => {
  const url = String(input).startsWith('http') ? String(input) : BASE + String(input)
  const headers = { ...(init.headers || {}) }
  if (cookie) headers['cookie'] = cookie
  const res = await nodeFetch(url, { ...init, headers, redirect: 'manual' })
  const sc = res.headers.getSetCookie ? res.headers.getSetCookie() : []
  const raw = res.headers.get('set-cookie')
  const list = sc.length ? sc : (raw ? [raw] : [])
  for (const c of list) { const kv = c.split(';')[0]; if (kv.includes('studio_sid')) cookie = kv }
  const text = await res.text()
  log.push(`${init.method || 'GET'} ${url.replace(BASE,'')} → ${res.status}${cookie ? ' [cookie]' : ''}`)
  return { ok: res.ok, status: res.status, text: async () => text, json: async () => JSON.parse(text), headers: res.headers }
}

const errs = []
process.on('uncaughtException', (e) => errs.push(String(e).slice(0, 200)))
await import('file://' + path.join(dir, entry))
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
await sleep(600)

const doc = window.document
function setNative(el, value) {
  const proto = el.tagName === 'TEXTAREA' ? window.HTMLTextAreaElement.prototype : window.HTMLInputElement.prototype
  Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, value)
  el.dispatchEvent(new window.Event('input', { bubbles: true }))
}

console.log('页面:', doc.getElementById('root').textContent.replace(/\s+/g,' ').slice(0, 90))
const inputs = [...doc.querySelectorAll('input')]
console.log('输入框数量:', inputs.length, '| 详情:', inputs.map(i => `${i.type||'text'}[name=${i.name||'-'}][ph=${i.placeholder||'-'}]`).join(' '))
if (inputs.length < 2) { console.log('❌ 没渲染出账号+密码两个框'); process.exit(1) }

setNative(inputs[0], '1262617579')
setNative(inputs[1], '12138')
await sleep(150)

const allBtns = [...doc.querySelectorAll('button')]
console.log('按钮列表:', allBtns.map((b, i) => `${i}:${b.textContent.trim().slice(0,8)}${b.disabled ? '(禁)' : ''}${b.type}`).join(' | '))
const btn = allBtns.find(b => b.textContent.trim() === '登录') ?? allBtns.find(b => /登录/.test(b.textContent))
console.log('按钮:', btn ? btn.textContent.trim() : '没找到')
btn.dispatchEvent(new window.MouseEvent('pointerdown', { bubbles: true }))
btn.dispatchEvent(new window.MouseEvent('mousedown', { bubbles: true }))
btn.dispatchEvent(new window.MouseEvent('mouseup', { bubbles: true }))
btn.dispatchEvent(new window.MouseEvent('click', { bubbles: true, cancelable: true }))
btn.click?.()
await sleep(1500)
const errBox = doc.querySelector('.note.danger')
console.log('页面错误提示:', errBox ? errBox.textContent.trim() : '(无)')
console.log('输入框当前值:', [...doc.querySelectorAll('input')].map(i => i.value).join(' | '))

console.log('\n请求日志:')
for (const l of log) console.log('  ' + l)
console.log('\n结果:')
console.log('  URL:', window.location.pathname)
console.log('  localStorage 标记:', window.localStorage.getItem('studio_backend_admin'))
console.log('  页面:', doc.getElementById('root').textContent.replace(/\s+/g,' ').slice(0, 80))
if (errs.length) console.log('  错误:', errs.slice(0, 3))
