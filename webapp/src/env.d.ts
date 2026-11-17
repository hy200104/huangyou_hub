// 构建期注入的全局变量与 import.meta.env 的类型声明。
// 走的是自建 esbuild 构建（scripts/build.cjs），不依赖 Vite。
declare const __BUILD_ID__: string

interface ImportMetaEnv {
  readonly VITE_API_BASE?: string
  readonly VITE_BACKEND?: string
  readonly VITE_BASE?: string
}
interface ImportMeta {
  readonly env: ImportMetaEnv
}
