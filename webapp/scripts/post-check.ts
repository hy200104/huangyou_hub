/** 验证 post() 不会把 undefined 变成字面量 "undefined" */
const captured: { url: string; body: string }[] = []
;(globalThis as any).fetch = async (url: string, init?: any) => {
  captured.push({ url: String(url), body: init?.body ? String(init.body) : '' })
  return { ok: true, status: 200, text: async () => JSON.stringify({ ok: true, data: { id: 'x' } }) }
}

import { backendEvents, backendMembers, backendPhotographers } from '../src/services/backend'

async function main() {
  // 新增展会：id 是 undefined
  await backendEvents.save({ name: '测试展会', date: '2026-09-20', city: '武汉' })
  // 新增会员：note / pin 可能 undefined
  await backendMembers.create({ name: '张三', phone: '13800001234' })
  // 新增摄影师：id undefined
  await backendPhotographers.save({ name: '李四', styles: '人像' })

  let bad = 0
  captured.forEach((c) => {
    const hasUndef = c.body.includes('undefined') || c.body.includes('null')
    if (hasUndef) bad++
    console.log(`  ${hasUndef ? '❌' : '✅'} ${c.url.replace('https://x', '')}`)
    console.log(`     ${c.body}`)
  })
  console.log(bad === 0 ? '\n全部干净：没有 undefined / null 泄漏' : `\n发现 ${bad} 个问题`)
  if (bad > 0) process.exit(1)
}
main()
