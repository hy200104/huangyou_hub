import fs from 'node:fs'
import path from 'node:path'
import { JSDOM } from 'jsdom'

const dir = path.join(process.cwd(), 'dist')
const entry = fs.readFileSync(path.join(dir, 'index.html'), 'utf8').match(/src="\/(main\.[^"]+\.js)"/)[1]
const routes = ['/', '/studio', '/member', '/portrait', '/event', '/lookup', '/my-bookings', '/admin/login']

const dom = new JSDOM('<!doctype html><html><body><div id="root"></div></body></html>', {
  url: 'https://huangyou.win/', pretendToBeVisual: true,
})
const { window } = dom
for (const k of ['window', 'document', 'navigator', 'location', 'history', 'localStorage',
  'HTMLElement', 'HTMLInputElement', 'HTMLTextAreaElement', 'Element', 'Node', 'Event',
  'MouseEvent', 'CustomEvent', 'getComputedStyle', 'requestAnimationFrame', 'cancelAnimationFrame',
  'matchMedia', 'Blob', 'URL', 'FormData', 'FileReader']) {
  if (window[k] === undefined) continue
  try {
    Object.defineProperty(globalThis, k, { value: window[k], configurable: true, writable: true })
  } catch { /* 只读属性跳过 */ }
}
window.matchMedia = () => ({ matches: false, addListener() {}, removeListener() {} })
globalThis.IS_REACT_ACT_ENVIRONMENT = true

globalThis.fetch = async () => ({
  ok: true, status: 200,
  text: async () => JSON.stringify({ ok: true, data: [] }),
})

const errs = []
process.on('uncaughtException', (e) => errs.push(String(e).slice(0, 200)))

await import('file://' + path.join(dir, entry))

const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
await sleep(700)

const text = () => window.document.getElementById('root')?.textContent.replace(/\s+/g, ' ') ?? ''
console.log('初始渲染:', text().slice(0, 70) || '（空）')
console.log('错误:', errs.length ? errs.slice(0, 3) : '无')
console.log(`\n入口 ${entry} · ${(fs.statSync(path.join(dir, entry)).size / 1024).toFixed(0)}KB`)
const chunks = fs.readdirSync(dir).filter((f) => f.startsWith('chunk.'))
console.log(`分包 ${chunks.length} 个，最大 ${Math.max(...chunks.map((c) => fs.statSync(path.join(dir, c)).size)) / 1024 | 0}KB`)
