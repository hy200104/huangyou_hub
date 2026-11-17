/**
 * 移动端静态检查：验证 CSS 里该有的响应式规则都在，
 * 并扫描代码里可能导致横向溢出的写法。
 */
const fs = require('fs')
const path = require('path')

const css = fs.readFileSync(path.join(__dirname, '..', 'src', 'styles.css'), 'utf8')
const checks = [
  ['顶部导航横向滚动', /\.topnav\{[\s\S]{0,200}overflow-x:auto/],
  ['表单两列在手机折一列', /\.form-2col\{grid-template-columns:minmax\(0,1fr\)\}/],
  ['表格转卡片', /\.tbl thead\{display:none\}/],
  ['弹窗贴底全宽', /\.modal\{max-width:none/],
  ['输入框 16px 防 iOS 放大', /font-size:16px/],
  ['按钮最小点击高度', /\.btn\{min-height:44px\}/],
  ['时段横向滑动', /\.slots\{[\s\S]{0,400}?overflow-x:auto/],
  ['时段不折行（flex）', /\.slots\{[\s\S]{0,400}?display:flex/],
  ['筛选栏竖排', /\.filters\{flex-direction:column/],
  ['后台侧栏抽屉', /\.sidebar\.open\{transform:none\}/],
  ['收款码自适应', /\.qr-img\{width:min\(200px,58vw\)/],
  ['三栏布局折单列', /\.layout-row-3\{grid-template-columns:minmax\(0,1fr\)\}/],
  ['单列网格用 minmax 防溢出', /minmax\(0,1fr\)/],
  ['没有裸 1fr 单列网格', /grid-template-columns:1fr[;,}]/, true],
  ['日期条可横向滚动', /\.days\{[\s\S]{0,200}?overflow-x:auto/],
  ['日期条不撑破容器', /\.days\{[\s\S]{0,240}?max-width:100%/],
]
let bad = 0
for (const [name, re, invert] of checks) {
  const ok = invert ? !re.test(css) : re.test(css)
  if (!ok) bad++
  console.log(`  ${ok ? '✅' : '❌'} ${name}`)
}

console.log('\n=== 扫描可能溢出的固定宽度 ===')
const files = []
;(function walk(d) {
  for (const f of fs.readdirSync(d)) {
    const p = path.join(d, f)
    const st = fs.statSync(p)
    if (st.isDirectory()) walk(p)
    else if (/\.(tsx|ts)$/.test(f)) files.push(p)
  }
})(path.join(__dirname, '..', 'src'))

const risky = []
for (const f of files) {
  const src = fs.readFileSync(f, 'utf8')
  const re = /(?:^|[\s{,])(?:minWidth|width)\s*:\s*(\d{3,})/g
  let m
  while ((m = re.exec(src))) {
    if (Number(m[1]) >= 320) risky.push(`${path.relative(process.cwd(), f)}: ${m[0].trim()}`)
  }
}
console.log(risky.length ? risky.map((r) => '  ⚠️ ' + r).join('\n') : '  ✅ 没有 >=320px 的固定宽度')
process.exit(bad ? 1 : 0)
