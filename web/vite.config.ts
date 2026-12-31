import react from '@vitejs/plugin-react'
import { defineConfig, type Plugin } from 'vite'

const server = process.env.SERVER ?? 'http://127.0.0.1:5400'

/** While working on it, pages have the addresses they have when the Rust server hands them out. */
const addresses: Plugin = {
  name: 'addresses',
  configureServer(s) {
    s.middlewares.use((q, a, next) => {
      const path = (q.url ?? '/').split('?')[0]
      if (path === '/') {
        a.writeHead(302, { Location: '/app' })
        a.end()
        return
      }
      if (/^\/@[a-z0-9-]+(\/[a-z0-9-]+)?(\/embed)?$/.test(path)) q.url = '/app/page.html'
      else if (
        /^\/(signin|connect|app|admin(\/[a-z0-9-]+)?)$/.test(path) ||
        /^\/app\/[a-z]+(\/[a-z0-9-]+)?$/.test(path)
      )
        q.url = '/app/index.html'
      next()
    })
  },
}

export default defineConfig({
  base: '/app/',
  plugins: [react(), addresses],
  server: { proxy: { '^/(api|rest|files|ai)/': server, '^/@[a-z0-9-]+/(.*/)?(card\\.png|feed\\.xml)': server } },
  build: { target: 'es2022', assetsInlineLimit: 0, rolldownOptions: { input: ['index.html', 'page.html'] } },
})
