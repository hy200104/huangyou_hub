const fs = require('fs'), path = require('path')
const { JSDOM } = require('jsdom')
const dir = '/Users/lvyanlin/Documents/deepseek-harness/default-workspace/studio-app/webapp/dist'
const html = fs.readFileSync(path.join(dir, 'index.html'), 'utf8').replace(/<script[^>]*><\/script>/, '').replace(/<link[^>]*>/g, '')
const js = fs.readFileSync(path.join(dir, fs.readdirSync(dir).find((f) => f.endsWith('.js'))), 'utf8')

const ev = { id: 'ev1', name: '江城次元祭', date: '2026-04-18', venue: 'B2 馆', city: '武汉', open: true, pricePerShotCents: 25900, slots: [{ id: 's1', time: '9:30', total: 1, left: 1 }] }

const dom = new JSDOM(html, { url: 'https://huangyou.win/admin/photo-event', runScripts: 'outside-only', pretendToBeVisual: true })
const w = dom.window
w.matchMedia = () => ({ matches: false, addListener() {}, removeListener() {} })
w.localStorage.setItem('studio_backend_admin', '1')
w.fetch = async (u) => {
  const url = String(u)
  let data = { ok: true, data: [] }
  if (url.includes('events/all')) data = { ok: true, data: [ev] }
  if (url.includes('photo-orders') || url.includes('event-orders')) data = { ok: true, data: { total: 0, items: [], page: 1, pageSize: 8 } }
  return { ok: true, status: 200, text: async () => JSON.stringify(data) }
}
const errs = []
w.addEventListener('error', (e) => errs.push(String(e.message)))
w.console.error = (...a) => errs.push(a.join(' ').slice(0, 300))
try { w.eval(js) } catch (e) { errs.push('eval: ' + String(e).slice(0, 300)) }

setTimeout(() => {
  const doc = w.document
  const tab = [...doc.querySelectorAll('.tabs button')].find((b) => b.textContent.includes('展会'))
  tab && tab.dispatchEvent(new w.MouseEvent('click', { bubbles: true }))

  setTimeout(() => {
    const btn = [...doc.querySelectorAll('button')].find((b) => b.textContent.includes('新增展会'))
    console.log('找到新增按钮:', !!btn)
    btn && btn.dispatchEvent(new w.MouseEvent('click', { bubbles: true }))

    setTimeout(() => {
      const modal = doc.querySelector('.modal')
      console.log('\n弹窗内容:')
      console.log('  ' + (modal ? modal.textContent.replace(/\s+/g, ' ').slice(0, 400) : '（没有弹窗）'))
      const inputs = modal ? [...modal.querySelectorAll('input')] : []
      console.log('\n输入框数量:', inputs.length)
      inputs.forEach((i, n) => console.log(`  ${n + 1}. type=${i.type} value=${i.value}`))
      if (errs.length) console.log('\n错误:', errs.slice(0, 3))
    }, 300)
  }, 300)
}, 700)
