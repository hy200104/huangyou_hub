import './domShim'   // 必须放第一个：ESM 按顺序执行模块体
import {
  auth, eventApi, memberApi, resetAllData, studioApi, studioBookingApi,
} from '../src/services/api'
import { addDays, ymd } from '../src/data/seed'

let pass = 0
let fail = 0
const ok = (name: string, cond: boolean, extra?: unknown) => {
  if (cond) { pass++; console.log(`  ✅ ${name}`) }
  else { fail++; console.log(`  ❌ ${name}`, extra ?? '') }
}

async function main() {
  resetAllData()

  console.log('\n【2】充值流程')
  const before = await auth.currentUser()
  const rec = await memberApi.recharge({ amount: 2000, bonus: 300, channel: 'wechat' })
  const after = await auth.currentUser()
  ok('记录状态 → 已支付', rec.status === 'paid')
  ok('到账 = 2000 + 300', rec.credited === 2300)
  ok('余额 +2300', after.balance === before.balance + 2300, `${before.balance}→${after.balance}`)
  ok('累计充值 +2000', after.totalRecharge === before.totalRecharge + 2000, `${before.totalRecharge}→${after.totalRecharge}`)

  console.log('\n【2】摄影棚预约')
  const st = (await studioApi.list())[0]
  const date = ymd(addDays(3))
  const b1 = await studioBookingApi.create({
    studioId: st.id, date, slots: ['10:00', '11:00'], people: 2, purpose: '测试',
    remark: '', contactName: '测试用户', phone: '13800009999',
    payMethod: 'balance', balanceUsed: 0,
  })
  ok('订单号生成', /^ST\d{8}\d{3}$/.test(b1.orderNo), b1.orderNo)
  ok('金额 = 单价 × 2 小时', b1.amount === st.pricePerHour * 2, `${b1.amount}`)
  ok('余额支付：全额抵扣、现金 0', b1.balanceUsed === b1.amount && b1.cashPaid === 0)

  const taken = await studioBookingApi.takenSlots(st.id, date)
  ok('已占用时段可查', taken.includes('10:00') && taken.includes('11:00'), taken)

  let conflictCaught = false
  try {
    await studioBookingApi.create({
      studioId: st.id, date, slots: ['11:00'], people: 1, purpose: '冲突',
      remark: '', contactName: 'x', phone: '13800009999', payMethod: 'online', balanceUsed: 0,
    })
  } catch (e) { conflictCaught = (e as Error).message.includes('已被占用') }
  ok('重复时段被拒绝（服务端二次校验）', conflictCaught)

  const balBefore = (await auth.currentUser()).balance
  const partial = await studioBookingApi.create({
    studioId: st.id, date, slots: ['14:00'], people: 1, purpose: '部分抵扣',
    remark: '', contactName: '测试用户', phone: '13800009999',
    payMethod: 'balance_partial', balanceUsed: 100,
  })
  ok('部分抵扣：余额 100', partial.balanceUsed === 100)
  ok('部分抵扣：现金 = 总额 - 100', partial.cashPaid === partial.amount - 100)
  const balAfter = (await auth.currentUser()).balance
  ok('账户余额同步扣减 100', balAfter === balBefore - 100, `${balBefore}→${balAfter}`)

  console.log('\n【3】场照名额')
  const ev1 = (await eventApi.list())[0]
  const slot = ev1.slots.find((s) => s.left > 0)!
  const leftBefore = slot.left
  const bk = await eventApi.createBooking({
    eventId: ev1.id, slotId: slot.id, cosName: '测试CN', series: '测试作品',
    contactName: '测试用户', phone: '13800009999', expectedShots: 20, remark: '',
  })
  ok('凭证码格式', /^EV[A-Z0-9]{5}$/.test(bk.voucherCode), bk.voucherCode)
  const slot2 = (await eventApi.list())[0].slots.find((s) => s.id === slot.id)!
  ok('名额 -1', slot2.left === leftBefore - 1, `${leftBefore}→${slot2.left}`)

  console.log('\n【4】统计')
  const stats = await memberApi.adminStats()
  ok('累计充值统计 > 0', stats.totalAmount > 0, stats.totalAmount)
  ok('付费会员数 > 0', stats.paidMembers > 0, stats.paidMembers)

  console.log(`\n结果：${pass} 通过 / ${fail} 失败`)
  if (fail > 0) process.exit(1)
}

main().catch((e) => { console.error(e); process.exit(1) })
