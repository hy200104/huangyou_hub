/**
 * 下载并生成华为 HarmonyOS Sans SC 网页字体（Regular / Medium / Bold）。
 * 字体文件 15MB，不进 git；换机器或重装后跑一次这个脚本即可：
 *   node scripts/fetch-fonts.cjs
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

if (fs.existsSync(path.join(out, 'harmonyos.css'))) {
  console.log('字体已存在，跳过。删掉 webapp/public/fonts 可重新下载。')
  process.exit(0)
}

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'font-'))
console.log('下载字体包（约 33MB）…')
execSync(`curl -sL -o "${path.join(tmp, 'f.tgz')}" "${PKG}"`, { stdio: 'inherit' })
execSync(`tar -xzf "${path.join(tmp, 'f.tgz')}" -C "${tmp}"`, { stdio: 'inherit' })

fs.mkdirSync(slices, { recursive: true })
const weights = [
  ['Regular', 400],
  ['Medium', 500],
  ['Bold', 700],
]
const css = ['/* 华为 HarmonyOS Sans SC —— Regular/Medium/Bold，按 unicode-range 分片 */']

for (const [name, w] of weights) {
  const src = fs.readFileSync(path.join(tmp, 'package', 'dist', `${name}.css`), 'utf8')
  const blocks = src.match(/@font-face\s*\{[^}]*\}/g) || []
  for (const b of blocks) {
    const m = b.match(/url\(['"]?([^'")]+\.woff2)/)
    if (!m) continue
    const file = path.basename(m[1])
    const from = path.join(tmp, 'package', 'dist', file)
    if (fs.existsSync(from)) fs.copyFileSync(from, path.join(slices, file))
    const esc = m[1].replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
    let nb = b
      .replace(/font-family:[^;]+;/, "font-family:'HarmonyOS Sans SC';")
      .replace(/font-weight:[^;]+;/, `font-weight:${w};`)
      .replace(new RegExp(esc, 'g'), `/fonts/harmonyos/${file}`)
    if (!nb.includes('font-display')) nb = nb.replace('@font-face {', '@font-face {font-display:swap;')
    css.push(nb)
  }
}

fs.writeFileSync(path.join(out, 'harmonyos.css'), css.join('\n').replace(/\n\s*/g, ''))
fs.rmSync(tmp, { recursive: true, force: true })
console.log(`完成：${fs.readdirSync(slices).length} 个分片 + harmonyos.css`)
