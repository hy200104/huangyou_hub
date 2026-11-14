const fs = require('fs'), path = require('path')
const { JSDOM } = require('jsdom')
const dir = path.join(__dirname, '..', 'dist')
const html = fs.readFileSync(path.join(dir, 'index.html'), 'utf8').replace(/<script[^>]*><\/script>/, '').replace(/<link[^>]*>/g, '')
const js = fs.readFileSync(path.join(dir, fs.readdirSync(dir).find((f) => f.endsWith('.js'))), 'utf8')

const studio = {
  id: 'studio-a', name: 'A 棚', capacity: 4, status: 'active',
  styles: ['白棚'], areaSqm: 120, description: '', coverFrom: '#2A2F3A', coverTo: '#12151C',
  pricePerHourCents: 30000, imageUrl: null,
}

const dom = new JSDOM(html, { url: 'https://huangyou.win/studio/studio-a', runScripts: 'outside-only', pretendToBeVisual: true })
const w = dom.window
const errs = []
w.matchMedia = () => ({ matches: false, addListener() {}, removeListener() {} })
w.scrollTo = () => {}
w.fetch = async (u, init) => {
  const url = String(u)
  const body = init && init.body ? String(init.body) : ''
  let data = { ok: true, data: [] }
  if (url.includes('/api/v1/studios')) data = { ok: true, data: [studio] }
  if (url.includes('/api/v1/services')) data = { ok: true, data: [
    { id: 'sv-rent-a', name: 'A 棚场地租赁', category: '场地', pricingMode: 'per_hour', unitPriceCents: 30000, timesCost: 1, durationMin: 60 },
  ] }
  if (url.includes('/api/v1/bookings/busy')) data = { ok: true, data: [] }
  if (url.includes('member-by-phone')) data = { ok: true, data: { isMember: false, timesBalance: 0 } }
  if (url.includes('/api/v1/bookings') && init && init.method === 'POST') {
    data = { ok: true, data: { id: 'b1', orderNo: 'B20250101-0001', amountCents: 30000, depositRequiredCents: 0, refundDeadline: null, memberId: null } }
  }
  return { ok: true, status: 200, text: async () => JSON.stringify(data) }
}
w.addEventListener('error', (e) => errs.push(String(e.message)))
w.console.error = (...a) => errs.push(a.join(' ').slice(0, 200))
try { w.eval(js) } catch (e) { errs.push('eval: ' + String(e).slice(0, 200)) }

function setNativeValue(el, value) {
  const proto = el.tagName === 'TEXTAREA' ? w.HTMLTextAreaElement.prototype : w.HTMLInputElement.prototype
  const setter = Object.getOwnPropertyDescriptor(proto, 'value').set
  setter.call(el, value)
  el.dispatchEvent(new w.Event('input', { bubbles: true }))
}

setTimeout(() => {
  const doc = w.document
  const txt = () => doc.getElementById('root').textContent.replace(/\s+/g, ' ')
  console.log('页面加载:', txt().slice(0, 80))

  // 选一个时段
  const slot = [...doc.querySelectorAll('.slot')].find((s) => !s.className.includes('taken'))
  console.log('找到可用时段:', !!slot)
  slot && slot.dispatchEvent(new w.MouseEvent('click', { bubbles: true }))

  setTimeout(() => {
    // 填表
    const inputs = [...doc.querySelectorAll('input')]
    const nameI = inputs.find((i) => i.placeholder && i.placeholder.includes('称呼'))
    const phoneI = inputs.find((i) => i.placeholder && i.placeholder.includes('手机号'))
    const purposeI = inputs.find((i) => i.placeholder && i.placeholder.includes('个人写真'))
    nameI && setNativeValue(nameI, '测试用户')
    phoneI && setNativeValue(phoneI, '13800001234')
    purposeI && setNativeValue(purposeI, '测试')
    console.log('表单已填')

    setTimeout(() => {
      const submit = [...doc.querySelectorAll('button')].find((b) => /提交预约|确认预约/.test(b.textContent))
      console.log('提交按钮:', submit ? submit.textContent.trim() : '没找到')
      submit && submit.dispatchEvent(new w.MouseEvent('click', { bubbles: true }))

      setTimeout(() => {
        const t = txt()
        console.log('\n提交后页面:', t.slice(0, 120))
        const all = [...doc.querySelectorAll('button, a')]
        const view = all.find((b) => b.textContent.includes('查看我的预约'))
        const again = all.find((b) => b.textContent.includes('继续预约'))
        console.log('查看按钮标签:', view ? view.tagName : '-', '| href:', view ? view.getAttribute('href') : '-')
        console.log('继续按钮标签:', again ? again.tagName : '-', '| href:', again ? again.getAttribute('href') : '-')
        console.log('「查看我的预约」存在:', !!view, '| disabled:', view ? view.disabled : '-')
        console.log('「继续预约」存在:', !!again, '| disabled:', again ? again.disabled : '-')

        if (again) {
          again.dispatchEvent(new w.MouseEvent('click', { bubbles: true }))
          setTimeout(() => {
            console.log('\n点「继续预约」后 URL:', w.location.pathname)
            console.log('页面:', txt().slice(0, 80))
            if (errs.length) console.log('\n错误:', errs.slice(0, 3))
          }, 300)
        }
      }, 600)
    }, 300)
  }, 300)
}, 700)
