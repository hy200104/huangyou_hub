// 用 jsdom 真实执行 bundle，抓运行时异常
const fs = require('fs')
const path = require('path')
const { JSDOM } = require('jsdom')

const html = fs.readFileSync(path.join(__dirname, '..', 'dist', 'index.html'), 'utf8')
const js = fs.readFileSync(path.join(__dirname, '..', 'dist', 'main.js'), 'utf8')

const dom = new JSDOM(html.replace(/<script[^>]*><\/script>/, ''), {
  url: 'https://huangyou.win/admin/login',
  runScripts: 'outside-only',
  pretendToBeVisual: true,
})
const { window } = dom
const errors = []
window.addEventListener('error', (e) => errors.push('window.error: ' + (e.message || e.error)))
window.console.error = (...a) => errors.push('console.error: ' + a.join(' ').slice(0, 600))

// jsdom 没有 fetch，桩一个
window.fetch = async (url) => ({
  ok: false, status: 401,
  text: async () => JSON.stringify({ ok: false, error: { code: 'unauthorized', message: '未登录' } }),
})

try {
  window.eval(js)
} catch (e) {
  errors.push('eval threw: ' + (e && e.stack ? e.stack.split('\n').slice(0, 4).join('\n') : e))
}

setTimeout(() => {
  const root = window.document.getElementById('root')
  console.log('root 子节点数:', root ? root.children.length : 'no root')
  console.log('页面文本:', JSON.stringify((root ? root.textContent : '').slice(0, 120)))
  if (errors.length) {
    console.log('\n捕获到错误:')
    errors.slice(0, 6).forEach((e) => console.log('  ✗', e))
  } else {
    console.log('\n无运行时错误')
  }
  process.exit(errors.length ? 1 : 0)
}, 600)
