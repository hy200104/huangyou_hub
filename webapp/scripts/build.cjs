/**
 * 生产构建：文件名带内容哈希 + 后台页面单独分包。
 * 服务器上行只有 ~0.5Mbps，首包越小越快。
 */
const esbuild = require('esbuild')
const fs = require('fs')
const path = require('path')

const out = path.join(__dirname, '..', 'dist')
const watching = process.argv.includes('--watch')
if (!watching) fs.rmSync(out, { recursive: true, force: true })

const config = {
  entryPoints: [path.join(__dirname, '..', 'src', 'main.tsx')],
  bundle: true,
  outdir: out,
  jsx: 'automatic',
  minify: true,
  charset: 'utf8',
  splitting: true,
  format: 'esm',
  loader: { '.css': 'css' },
  entryNames: '[name].[hash]',
  chunkNames: 'chunk.[hash]',
  assetNames: 'asset.[hash]',
  define: {
    'process.env.NODE_ENV': '"production"',
    'import.meta.env.VITE_BACKEND': '"1"',
    'import.meta.env.VITE_API_BASE': '""',
    'import.meta.env.VITE_BASE': '"/"',
    __BUILD_ID__: JSON.stringify(new Date().toISOString().slice(5, 16).replace('T', ' ')),
  },
  logLevel: 'warning',
}

// --watch：本地开发时改文件自动重建，产物不带哈希也够用
if (watching) {
  const ctx = esbuild.context({ ...config, entryNames: '[name]', chunkNames: 'chunk.[hash]' })
  ctx.then(async (c) => {
    await c.watch()
    console.log('监听中… 改文件会自动重建到 dist/（Ctrl+C 退出）')
  })
  return
}

esbuild.buildSync(config)

// 清掉任何 "* 2.js" 这类系统重名垃圾（历史上 scp/访达产生过）
for (const f of fs.readdirSync(out)) {
  if (/ \d+\.[a-z0-9]+$/i.test(f)) fs.rmSync(path.join(out, f), { force: true })
}

// 静态资源（字体等）原样拷到 dist 根
const publicDir = path.join(__dirname, '..', 'public')
if (fs.existsSync(publicDir)) {
  fs.cpSync(publicDir, out, { recursive: true })
}

// 按实际用到的字符裁剪字体 CSS，并只部署用到的分片
const { usedChars, buildTrimmedCss, slicesDir } = require('./trim-fonts.cjs')
const trimmed = buildTrimmedCss(usedChars())
const fontOutDir = path.join(out, 'fonts')
fs.mkdirSync(path.join(fontOutDir, 'harmonyos'), { recursive: true })
fs.writeFileSync(path.join(fontOutDir, 'harmonyos.css'), trimmed.css)
let keptSlices = 0
for (const f of fs.readdirSync(slicesDir)) {
  if (!trimmed.needed.has(f)) continue
  fs.copyFileSync(path.join(slicesDir, f), path.join(fontOutDir, 'harmonyos', f))
  keptSlices++
}
// cpSync 之前拷了全量分片，这里把用不到的删掉，部署体积也小
for (const f of fs.readdirSync(path.join(fontOutDir, 'harmonyos'))) {
  if (!trimmed.needed.has(f)) fs.rmSync(path.join(fontOutDir, 'harmonyos', f), { force: true })
}
console.log(`  字体裁剪：${trimmed.total} → ${trimmed.needed.size} 个分片（CSS ${(Buffer.byteLength(trimmed.css)/1024).toFixed(0)}KB）`)

// 字体入口 CSS 名字是固定的，用内容哈希做查询串，改字体后能立刻换掉边缘缓存
let fontCssVer = '1'
const fontCssPath = path.join(out, 'fonts', 'harmonyos.css')
if (fs.existsSync(fontCssPath)) {
  fontCssVer = require('crypto')
    .createHash('sha256')
    .update(fs.readFileSync(fontCssPath))
    .digest('hex')
    .slice(0, 8)
}

const files = fs.readdirSync(out).filter((f) => f.endsWith('.js') || f.endsWith('.css'))
const entry = files.find((f) => f.startsWith('main.') && f.endsWith('.js'))
const css = files.find((f) => f.endsWith('.css'))

fs.writeFileSync(path.join(out, 'index.html'), `<!doctype html>
<html lang="zh-CN">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>尘光映画 · 摄影预约平台</title>
    <link rel="icon" href="/favicon.ico" sizes="any" />
    <link rel="icon" href="/favicon-32.png" type="image/png" sizes="32x32" />
    <link rel="apple-touch-icon" href="/apple-touch-icon.png" />
    <meta name="theme-color" content="#EB8732" />
    <style>${(() => {
      try { return fs.readFileSync(path.join(out, css), 'utf8') } catch (e) { return '' }
    })()}</style>
    <!-- 字体 CSS 有 92KB：不阻塞首屏，先渲染系统字体，加载完再换成华为字体 -->
    <link rel="stylesheet" href="/fonts/harmonyos.css?v=${fontCssVer}"
          media="print" onload="this.media='all'" />
    <noscript><link rel="stylesheet" href="/fonts/harmonyos.css?v=${fontCssVer}" /></noscript>
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/${entry}"></script>
  </body>
</html>
`)

const total = files.reduce((a, f) => a + fs.statSync(path.join(out, f)).size, 0)
console.log(`  首包 ${entry}  ${(fs.statSync(path.join(out, entry)).size / 1024).toFixed(0)}KB`)
console.log(`  分块 ${files.length - 2} 个 · 总计 ${(total / 1024).toFixed(0)}KB`)
