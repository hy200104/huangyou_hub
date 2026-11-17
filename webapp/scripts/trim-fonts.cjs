/**
 * 按「页面真正用到的字符」裁剪字体 CSS：
 * 只保留 unicode-range 与实际字符有交集的 @font-face 分片声明，
 * 同时只把用到的 woff2 分片拷进 dist。新增文案会在下次构建自动纳入。
 */
const fs = require('fs')
const path = require('path')

const root = path.join(__dirname, '..')
const srcDir = path.join(root, 'src')
const serverLib = path.join(root, '..', 'packages', 'server', 'lib')
const fontDir = path.join(root, 'public', 'fonts')
const slicesDir = path.join(fontDir, 'harmonyos')

function walk(dir, out = []) {
  if (!fs.existsSync(dir)) return out
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name)
    if (e.isDirectory()) walk(p, out)
    else if (/\.(tsx?|jsx?|dart)$/.test(e.name)) out.push(p)
  }
  return out
}

/** 收集源码里出现的所有字符 */
function usedChars() {
  const set = new Set()
  for (const f of [...walk(srcDir), ...walk(serverLib)]) {
    const text = fs.readFileSync(f, 'utf8')
    for (const ch of text) {
      const cp = ch.codePointAt(0)
      if (cp > 0x2000) set.add(cp)          // 中文与全角标点
      else if (cp >= 0x20 && cp < 0x7f) set.add(cp)  // 基本 ASCII
    }
  }
  // 常用符号兜底，避免动态内容里的常见标点缺字
  for (const ch of '，。、；：？！“”‘’（）《》【】…—·～￥%+-*/=<>@#&_|\\[]{}"\'') set.add(ch.codePointAt(0))
  return set
}

/** 解析 unicode-range，例如 "U+4e00-9fff,U+ff01-ff03" */
function parseRange(str) {
  const out = []
  for (const part of str.split(',')) {
    const m = part.trim().match(/^u\+([0-9a-f?]+)(?:-([0-9a-f]+))?$/i)
    if (!m) continue
    const a = m[1].includes('?')
      ? parseInt(m[1].replace(/\?/g, '0'), 16)
      : parseInt(m[1], 16)
    const b = m[1].includes('?')
      ? parseInt(m[1].replace(/\?/g, 'f'), 16)
      : (m[2] ? parseInt(m[2], 16) : a)
    out.push([a, b])
  }
  return out
}

/** 生成裁剪后的字体 CSS，返回用到的分片文件名 */
function buildTrimmedCss(chars) {
  const cssFile = path.join(fontDir, 'harmonyos.css')
  const raw = fs.readFileSync(cssFile, 'utf8')
  const blocks = raw.match(/@font-face\s*\{[^}]*\}/g) || []
  const kept = []
  const needed = new Set()

  for (const b of blocks) {
    const ur = b.match(/unicode-range:([^;}]+)/)
    const file = (b.match(/harmonyos\/([A-Za-z0-9_]+\.woff2)/) || [])[1]
    if (!ur || !file) continue
    const ranges = parseRange(ur[1])
    let hit = false
    for (const cp of chars) {
      for (const [a, z] of ranges) {
        if (cp >= a && cp <= z) { hit = true; break }
      }
      if (hit) break
    }
    if (hit) {
      kept.push(b)
      needed.add(file)
    }
  }
  return {
    css: `/* 华为 HarmonyOS Sans SC：按实际用到的字符裁剪，${kept.length} 个分片 */\n` + kept.join('\n').replace(/\n\s*/g, ''),
    needed,
    total: blocks.length,
  }
}

module.exports = { usedChars, buildTrimmedCss, slicesDir }

if (require.main === module) {
  const chars = usedChars()
  const { css, needed, total } = buildTrimmedCss(chars)
  const before = fs.statSync(path.join(fontDir, 'harmonyos.css')).size
  console.log(`  用到 ${chars.size} 个字符`)
  console.log(`  @font-face: ${total} → ${needed.size}（分片 ${fs.readdirSync(slicesDir).length} 个，只部署用到的）`)
  console.log(`  CSS: ${(before / 1024).toFixed(0)}KB → ${(Buffer.byteLength(css) / 1024).toFixed(0)}KB`)
}
