/**
 * 生产构建：文件名带内容哈希 + 后台页面单独分包。
 * 服务器上行只有 ~0.5Mbps，首包越小越快。
 */
const esbuild = require('esbuild')
const fs = require('fs')
const path = require('path')

const out = path.join(__dirname, '..', 'dist')
fs.rmSync(out, { recursive: true, force: true })

esbuild.buildSync({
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
})

const files = fs.readdirSync(out).filter((f) => f.endsWith('.js') || f.endsWith('.css'))
const entry = files.find((f) => f.startsWith('main.') && f.endsWith('.js'))
const css = files.find((f) => f.endsWith('.css'))

fs.writeFileSync(path.join(out, 'index.html'), `<!doctype html>
<html lang="zh-CN">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>尘光映画 · 摄影预约平台</title>
    <link rel="stylesheet" href="/${css}" />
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
