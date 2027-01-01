import { existsSync, readFileSync, statSync } from 'node:fs'
import { defineConfig, type Plugin } from 'vite'
import { blog, pages } from './blog/build.ts'

const near = (path: string) => new URL(path, import.meta.url)

let building = false
/** What the pages say about prices, version and size comes from the files that decide them, so it can’t go stale. */
function known() {
  const out: Record<string, string> = {},
    money = (n: number) => '$' + (n % 1 ? n.toFixed(2) : n)
  for (const block of readFileSync(near('../server/plans.toml'), 'utf8').split('[[plans]]').slice(1)) {
    const v = Object.fromEntries(
        [...block.matchAll(/^(\w+)\s*=\s*(?:"(.*)"|(\S+))\s*$/gm)].map((m) => [m[1], m[2] ?? m[3]]),
      ),
      mb = Number(v.storage_mb)
    const all = {
      ...v,
      month: money(Number(v.month)),
      year: money(Number(v.year)),
      monthly: money(Number(v.year) / 12),
      space: mb < 1000 ? `${mb} MB` : `${mb / 1000} GB`,
    }
    for (const [k, x] of Object.entries(all)) out[`${v.id}.${k}`] = String(x)
  }
  // Other sites only show the picture for a link if they get its whole address: SITE_URL=https://… npm run build
  out.url = (process.env.SITE_URL ?? '').replace(/\/$/, '')
  out.version = readFileSync(near('../scripts/Info.plist'), 'utf8').match(
    /CFBundleShortVersionString<\/key>\s*<string>([^<]+)/,
  )![1]
  out.download = download()
  const zip = near('./public/Suddenly.zip')
  if (existsSync(zip)) out.size = `${Math.round(statSync(zip).size / 1e6)} MB`
  else if (building && !process.env.WITHOUT_DOWNLOAD)
    throw new Error(
      'There is no app to download yet. Run scripts/download.sh first: it puts Suddenly.zip into site/public.',
    )
  else out.size = 'about 7 MB'
  out.fine = download()
    ? `Version ${out.version}, ${out.size}. Needs macOS 14 or later.`
    : 'The ready-made app is on its way. Until then, you can build it from the source. Needs macOS 14 or later.'
  return out
}
function facts(): Plugin {
  return {
    name: 'facts',
    config: (_, { command }) => {
      building = command === 'build'
    },
    transformIndexHtml: {
      order: 'pre',
      handler: (html) => {
        const f = known()
        return html.replace(/\{\{([\w.]+)\}\}/g, (_, k: string) => {
          if (!(k in f)) throw new Error(`Nobody knows ${k}.`)
          return f[k]
        })
      },
    },
    // While working on the page alone, the web app and people’s pages are on the real server.
    configureServer: (server) => {
      server.middlewares.use((q, r, next) => {
        if (/^\/(app|@(?!vite|id|fs|react)[\w-]+)([/?]|$)/.test(q.url ?? '')) {
          r.writeHead(302, { Location: `http://localhost:5400${q.url}` })
          r.end()
        } else next()
      })
    },
  }
}

/** Where the app is. Nowhere, when it's kept elsewhere and nobody said where: then the page says so and has no button for it. */
function download() {
  return (
    process.env.DOWNLOAD_URL ||
    (process.env.WITHOUT_DOWNLOAD && !existsSync(near('./public/Suddenly.zip')) ? '' : './Suddenly.zip')
  )
}

// Relative addresses, so the built page works from any folder.
export default defineConfig({
  base: './',
  define: { __DOWNLOAD__: JSON.stringify(download()) },
  // The blog comes first: what it puts around an article mentions facts too.
  plugins: [blog(known), facts()],
  build: {
    target: 'es2022',
    assetsInlineLimit: 2048,
    rolldownOptions: { input: ['index.html', 'terms.html', 'privacy.html', ...pages()] },
  },
  server: { port: 5391, strictPort: true },
  preview: { port: 5392 },
})
