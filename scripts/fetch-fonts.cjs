/**
 * 下载并生成华为 HarmonyOS Sans SC 网页字体。
 *
 *   node scripts/fetch-fonts.cjs
 *
 * 只保留两个字重，用 CSS 字重区间覆盖其余：
 *   Regular 400–500（正文）
 *   Bold    600–900（标题）
 *
 * 这样 @font-face 声明从 246 条降到 164 条，字体 CSS 从 138KB(gzip) 降到 ~90KB。
 * 字体文件不进 git（webapp/public/fonts 已在 .gitignore）。
 */
const { execSync } = require('child_process')
const fs = require('fs')
const path = require('path')
const os = require('os')

const root = path.join(__dirname, '..')
const out = path.join(root, 'webapp', 'public', 'fonts')
const slices = path.join(out, 'harmonyos')
const PKG =
  'https://registry.npmjs.org/harmonyos-sans-sc-webfont-splitted/-/harmonyos-sans-sc-webfont-splitted-1.1.0.tgz'

// [源文件前缀, 目标字重区间]
const WEIGHTS = [
  ['Regular', '400 500'],
  ['Bold', '600 900'],
]

if (fs.existsSync(path.join(out, 'harmonyos.css'))) {
  console.log('字体已存在，跳过。要重新生成请先删除 webapp/public/fonts')
  process.exit(0)
}

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'font-'))
console.log('下载字体包（约 33MB）…')
execSync(`curl -sL -o "${path.join(tmp, 'f.tgz')}" "${PKG}"`, { stdio: 'inherit' })
execSync(`tar -xzf "${path.join(tmp, 'f.tgz')}" -C "${tmp}"`, { stdio: 'inherit' })

fs.mkdirSync(slices, { recursive: true })
const css = ['/* 华为 HarmonyOS Sans SC：Regular(400-500) + Bold(600-900)，按 unicode-range 分片 */']
let blocks = 0

for (const [prefix, weight] of WEIGHTS) {
  const src = fs.readFileSync(path.join(tmp, 'package', 'dist', `${prefix}.css`), 'utf8')
  // 压缩过的 CSS 里是 "@font-face {"，未压缩是 "@font-face{"，两种都要匹配
  const found = src.match(/@font-face\s*\{[^}]*\}/g) || []
  for (const b of found) {
    const m = b.match(/url\(['"]?([^'")]+\.woff2)/)
    if (!m) continue
    const file = path.basename(m[1])
    const from = path.join(tmp, 'package', 'dist', file)
    if (!fs.existsSync(from)) continue
    fs.copyFileSync(from, path.join(slices, file))

    const esc = m[1].replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
    let nb = b
      .replace(/font-family:[^;]+;/, "font-family:'HarmonyOS Sans SC';")
      .replace(/font-weight:[^;]+;/, `font-weight:${weight};`)
      .replace(new RegExp(esc, 'g'), `/fonts/harmonyos/${file}`)
    if (!nb.includes('font-display')) nb = nb.replace('@font-face', '@font-face{font-display:swap;')
    css.push(nb)
    blocks++
  }
}

if (blocks === 0) {
  console.error('没有解析到任何 @font-face，检查字体包结构是否变化')
  process.exit(1)
}

fs.writeFileSync(path.join(out, 'harmonyos.css'), css.join('\n').replace(/\n\s*/g, ''))
fs.rmSync(tmp, { recursive: true, force: true })
console.log(`完成：${blocks} 条声明 · ${fs.readdirSync(slices).length} 个分片`)
