const fs = require('fs'), path = require('path')
const { JSDOM } = require('jsdom')
const dir = path.join(__dirname, '..', 'dist')
const html = fs.readFileSync(path.join(dir, 'index.html'), 'utf8').replace(/<script[^>]*><\/script>/, '').replace(/<link[^>]*>/g, '')
const js = fs.readFileSync(path.join(dir, fs.readdirSync(dir).find((f) => f.endsWith('.js'))), 'utf8')

const calls = []
const dom = new JSDOM(html, { url: 'https://huangyou.win/admin/photo-event', runScripts: 'outside-only', pretendToBeVisual: true })
const w = dom.window
w.matchMedia = () => ({ matches: false, addListener() {}, removeListener() {} })
w.localStorage.setItem('studio_backend_admin', '1')
w.fetch = async (url, init) => {
  calls.push({ url: String(url), body: init && init.body ? String(init.body) : null })
  const u = String(url)
  let data = { ok: true, data: [] }
  if (u.includes('events/all')) data = { ok: true, data: [] }
  if (u.includes('photo-orders') || u.includes('event-orders')) data = { ok: true, data: { total: 0, items: [], page: 1, pageSize: 8 } }
  return { ok: true, status: 200, text: async () => JSON.stringify(data) }
}
try { w.eval(js) } catch (e) { console.log('异常', String(e).slice(0, 200)) }

setTimeout(() => {
  const doc = w.document
  const tabs = [...doc.querySelectorAll('.tabs button')]
  const showTab = tabs.find((b) => b.textContent.includes('展会'))
  if (showTab) showTab.dispatchEvent(new w.MouseEvent('click', { bubbles: true }))
  setTimeout(() => {
    const btn = [...doc.querySelectorAll('button')].find((b) => b.textContent.includes('新增展会'))
    if (!btn) { console.log('没找到新增按钮'); process.exit(1) }
    btn.dispatchEvent(new w.MouseEvent('click', { bubbles: true }))
    setTimeout(() => {
      // 填表单
      const inputs = [...doc.querySelectorAll('.modal input, input.input')]
      const nameInput = inputs.find((i) => i.placeholder && i.placeholder.includes('江城'))
      const nameInput2 = inputs.find((i) => i.type !== 'date' && i.type !== 'number')
      if (nameInput || nameInput2) {
        const inp = nameInput || nameInput2
        inp.value = '测试展会'
        inp.dispatchEvent(new w.Event('input', { bubbles: true }))
        inp.dispatchEvent(new w.Event('change', { bubbles: true }))
      }
      const dateInput = inputs.find((i) => i.type === 'date')
      if (dateInput) {
        dateInput.value = '2026-09-20'
        dateInput.dispatchEvent(new w.Event('input', { bubbles: true }))
        dateInput.dispatchEvent(new w.Event('change', { bubbles: true }))
      }
      const saveBtn = [...doc.querySelectorAll('button')].find((b) => b.textContent.trim() === '保存')
      if (saveBtn) saveBtn.dispatchEvent(new w.MouseEvent('click', { bubbles: true }))
      setTimeout(() => {
        const create = calls.find((c) => c.url.includes('/api/v1/admin/events') && c.body)
        console.log('\n发出去的请求体:')
        console.log('  ' + (create ? create.body : '（没有发出创建请求）'))
        if (create) {
          console.log('\n检查:')
          console.log(`  ${create.body.includes('id=undefined') ? '❌' : '✅'} 不含 id=undefined`)
          console.log(`  ${create.body.includes('name=') ? '✅' : '❌'} 带展会名称`)
          console.log(`  ${create.body.includes('date=') ? '✅' : '❌'} 带日期`)
        }
      }, 400)
    }, 200)
  }, 200)
}, 500)
