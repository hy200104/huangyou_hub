const fs = require('fs'), path = require('path')
const { JSDOM } = require('jsdom')
const dir = '/Users/lvyanlin/Documents/deepseek-harness/default-workspace/studio-app/webapp/dist'
const html = fs.readFileSync(path.join(dir, 'index.html'), 'utf8').replace(/<script[^>]*><\/script>/, '').replace(/<link[^>]*>/g, '')
const jsFile = fs.readdirSync(dir).find((f) => f.endsWith('.js'))
const js = fs.readFileSync(path.join(dir, jsFile), 'utf8')

function render(url) {
  return new Promise((resolve) => {
    const dom = new JSDOM(html, { url, runScripts: 'outside-only', pretendToBeVisual: true })
    const w = dom.window
    w.fetch = async () => ({ ok: false, status: 401, text: async () => JSON.stringify({ ok: false, error: { code: 'unauthorized', message: '未登录' } }) })
    w.matchMedia = () => ({ matches: false, addListener() {}, removeListener() {} })
    try { w.eval(js) } catch (e) { console.log('  执行异常:', String(e).slice(0, 200)) }
    setTimeout(() => {
      const root = w.document.getElementById('root')
      resolve(root ? root.textContent : '')
    }, 500)
  })
}

;(async () => {
  const home = await render('https://huangyou.win/')
  console.log('\n【首页文本】')
  console.log('  ' + home.replace(/\s+/g, ' ').slice(0, 260))
  const leaks = ['林小满', '13800001234', '1360', '余额 ¥']
  console.log('\n【泄露检查】')
  for (const l of leaks) console.log(`  ${home.includes(l) ? '❌' : '✅'} 不含「${l}」`)

  const member = await render('https://huangyou.win/member')
  console.log('\n【会员卡页文本】')
  console.log('  ' + member.replace(/\s+/g, ' ').slice(0, 200))
})()
