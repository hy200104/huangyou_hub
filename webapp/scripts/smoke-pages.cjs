const fs = require('fs'), path = require('path')
const { JSDOM } = require('jsdom')
const dir = path.join(__dirname, '..', 'dist')
const html = fs.readFileSync(path.join(dir, 'index.html'), 'utf8')
const entry = html.match(/src="\/(main\.[^"]+\.js)"/)[1]

const pages = ['/', '/studio', '/member', '/portrait', '/event', '/lookup', '/my-bookings', '/admin/login', '/admin/dayjoin']

async function render(url) {
  const dom = new JSDOM(html.replace(/<script[^>]*><\/script>/, '').replace(/<link[^>]*>/g, ''),
    { url, runScripts: 'outside-only', pretendToBeVisual: true })
  const w = dom.window
  w.matchMedia = () => ({ matches: false, addListener() {}, removeListener() {} })
  w.scrollTo = () => {}
  const errs = []
  w.addEventListener('error', (e) => errs.push(String(e.message)))
  w.console.error = (...a) => errs.push(a.join(' ').slice(0, 150))
  w.fetch = async () => ({ ok: true, status: 200, text: async () => JSON.stringify({ ok: true, data: [] }) })

  // 简易 ESM 加载：直接 eval 入口（chunk 是动态 import，jsdom 无法解析，故只验证入口）
  const js = fs.readFileSync(path.join(dir, entry), 'utf8')
  try { w.eval(js) } catch (e) { errs.push('eval: ' + String(e).slice(0, 160)) }
  return new Promise((r) => setTimeout(() => {
    const t = w.document.getElementById('root')?.textContent.replace(/\s+/g, ' ') ?? ''
    r({ url, ok: t.length > 0, text: t.slice(0, 60), errs: errs.slice(0, 2) })
  }, 500))
}

;(async () => {
  for (const p of pages) {
    const r = await render('https://huangyou.win' + p)
    console.log(`  ${r.ok ? '✅' : '❌'} ${p.padEnd(16)} ${r.errs.length ? r.errs[0] : ''}`)
  }
})()
