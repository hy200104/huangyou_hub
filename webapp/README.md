# 尘光映画 · 摄影预约平台

React 18 + TypeScript + Vite 的预约类 SaaS（用户端 + 管理后台），数据层为 mock + localStorage。

## 运行

```bash
pnpm install
pnpm dev          # http://localhost:5173
pnpm build        # 产物在 dist/
pnpm typecheck    # tsc --noEmit
```

管理员登录：`/admin/login` → **admin / admin888**

## 目录

```
src/
├── main.tsx              入口（Router + ToastProvider）
├── App.tsx               路由表
├── styles.css            设计系统（深色 + 金色 #E0B060）
├── types.ts              全部领域类型
├── data/seed.ts          mock 种子数据
├── services/
│   ├── storage.ts        localStorage 封装 / CSV 导出 / 延迟工具
│   └── api.ts            所有数据操作，返回 Promise（替换后端的唯一入口）
├── components/
│   ├── ui.tsx            Button / Input / Select / Textarea / Tag / Card /
│   │                     Skeleton / Empty / Pagination / StatusTag
│   ├── Modal.tsx Toast.tsx Table.tsx Chart.tsx
│   ├── UserLayout.tsx AdminLayout.tsx
├── pages/
│   ├── Home.tsx StudioList.tsx StudioBooking.tsx
│   ├── Member.tsx Portrait.tsx Event.tsx MyBookings.tsx
│   └── admin/
│       Login.tsx Dashboard.tsx StudioAdmin.tsx PhotoEventAdmin.tsx
│       MemberAdmin.tsx PhotographerAdmin.tsx UserAdmin.tsx Settings.tsx
└── scripts/              Node 冒烟测试（不需要浏览器）
```

## 五个主模块

| # | 模块 | 路由 |
|---|---|---|
| 1 | 摄影棚预约 | `/studio`、`/studio/:id` |
| 2 | 影棚会员充值 | `/member` + 后台 `/admin/member` |
| 3 | 正片预约 | `/portrait` |
| 4 | 场照预约 | `/event` |
| 5 | 后台管理 | `/admin`（含影棚 / 正片场照 / 会员充值三个子管理） |

## Node 冒烟测试

不需要浏览器即可验证后端逻辑（等级升级、充值到账、时段冲突、余额扣减、名额递减）：

```bash
node node_modules/esbuild/bin/esbuild scripts/smoke.ts \
  --bundle --platform=node --format=cjs --outfile=scripts/smoke.cjs
node scripts/smoke.cjs
```

## 如何替换为真实后端

只有 `src/services/api.ts` 需要改，页面组件一行不用动。

1. 保持函数签名不变，把函数体换成 `fetch`：

```ts
export const studioApi = {
  async list(filters) {
    const qs = new URLSearchParams(filters as any).toString()
    const res = await fetch(`/api/studios?${qs}`)
    if (!res.ok) throw new Error((await res.json()).message)
    return res.json()
  },
}
```

2. 把 `storage.ts` 的 `delay()` 换掉（真实网络已经是异步的）。
3. 删掉 `data/seed.ts`，改由后端提供初始数据。
4. 后台鉴权：`auth.adminLogin` 换成真实登录接口，把 token 放 httpOnly cookie，
   `auth.isAdmin()` 改为读接口返回的会话状态；路由守卫已在 `AdminLayout` 里。
5. 余额、充值、预约冲突这些**必须在服务端再校验一次**——
   前端校验只负责体验，不能作为唯一防线（`api.ts` 里已经做了二次校验，可作为参考）。

## 已知限制

- 支付是 mock，不产生真实扣款。
- 图片使用 CSS 渐变占位，没有引入图片资源。
- 后台没有真正的会话持久化（刷新页面后靠 localStorage 里的 adminSession 判断）。
