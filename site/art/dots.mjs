// The page's printed dots: narrow strips that repeat sideways, used as masks so any ink can go through them.
// Usage: node art/dots.mjs
import { writeFileSync } from 'node:fs'
import path from 'node:path'

const strip = (pitch, height, r) => {
  let d = ''
  for (let row = 0, y = 0; y <= height + pitch; row++, y += pitch * 0.866) {
    const q = Math.max(0, Math.min(1, r(y / height))) * pitch * 0.62
    if (q < pitch * 0.05) continue
    for (const x of row % 2 ? [pitch / 2] : [0, pitch])
      d += `M${+(x - q).toFixed(2)} ${+y.toFixed(1)}a${+q.toFixed(2)} ${+q.toFixed(2)} 0 1 0 ${+(q * 2).toFixed(2)} 0a${+q.toFixed(2)} ${+q.toFixed(2)} 0 1 0 ${+(-q * 2).toFixed(2)} 0`
  }
  return `url("data:image/svg+xml,${encodeURIComponent(`<svg xmlns='http://www.w3.org/2000/svg' width='${pitch}' height='${height}'><path d='${d}'/></svg>`).replace(/%20/g, ' ').replace(/%3D/g, '=').replace(/%3A/g, ':').replace(/%2F/g, '/').replace(/%2C/g, ',')}")`
}
const all = {
  'dots-down': strip(13, 760, (t) => 0.95 - t * 1.05),
  'dots-up': strip(13, 760, (t) => t * 1.05 - 0.1),
  'dots-foot': strip(18, 420, (t) => t * 1.1 - 0.12),
  'dots-head': strip(18, 420, (t) => 0.98 - t * 1.1),
  'dots-small': strip(8, 240, (t) => 0.9 - t * 1.0),
}
writeFileSync(
  path.resolve(import.meta.dirname, '../src/styles/dots.css'),
  `/* Made by art/dots.mjs. */\n:root {\n${Object.entries(all)
    .map(([k, v]) => `  --${k}: ${v};`)
    .join('\n')}\n}\n`,
)
