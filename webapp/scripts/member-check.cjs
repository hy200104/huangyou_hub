const fs = require('fs'), path = require('path')
const { JSDOM } = require('jsdom')
const dir = path.join(__dirname, '..', 'dist')
const html = fs.readFileSync(path.join(dir, 'index.html'), 'utf8').replace(/<script[^>]*><\/script>/, '').replace(/<link[^>]*>/g, '')
const js = fs.readFileSync(path.join(dir, fs.readdirSync(dir).find((f) => f.endsWith('.js'))), 'utf8')

function render(url, fixture) {
  return new Promise((resolve) => {
    const dom = new JSDOM(html, { url, runScripts: 'outside-only', pretendToBeVisual: true })
    const w = dom.window
    w.matchMedia = () => ({ matches: false, addListener() {}, removeListener() {} })
    w.fetch = async (u) => ({
      ok: true, status: 200,
      text: async () => JSON.stringify(typeof fixture === 'function' ? fixture(String(u)) : fixture),
    })
    try { w.eval(js) } catch (e) { console.log('异常', String(e).slice(0, 300)) }
    setTimeout(() => resolve(w.document.getElementById('root')?.textContent ?? ''), 600)
  })
}

const plans = { ok: true, data: [
  { id: 'plan-trial', name: '体验卡 600元/3次', payCents: 60000, totalTimes: 3, expiryMonths: 12 },
  { id: 'plan-normal', name: '标准卡 2000元/10次', payCents: 200000, totalTimes: 10, expiryMonths: 12 },
]}

;(async () => {
  const t = await render('https://huangyou.win/member', (u) =>
    u.includes('recharge-plans') ? plans : { ok: false, error: { message: '未登录' } })
  console.log('\n【/member 未登录】')
  console.log('  ' + t.replace(/\s+/g, ' ').slice(0, 300))
  const checks = {
    '显示套餐（3次/10次）': t.includes('3次') && t.includes('10次'),
    '显示价格 ¥600 / ¥2000': t.includes('¥600') && t.includes('¥2000'),
    '有「查询我的卡」入口': t.includes('查询我的卡'),
    '没有直接弹登录表单': !t.includes('输入办卡时登记的手机号和'),
  }
  for (const [k, v] of Object.entries(checks)) console.log(`  ${v ? '✅' : '❌'} ${k}`)
})()
