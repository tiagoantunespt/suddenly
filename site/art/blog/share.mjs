// The picture other sites show for a link to an article: its cover on its wall, and its title in the site's own letters.
import { execFile } from 'node:child_process'
import { mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { homedir, tmpdir } from 'node:os'
import path from 'node:path'
import { promisify } from 'node:util'
import sharp from 'sharp'

const site = path.resolve(import.meta.dirname, '../..')
const browser = () => {
  if (process.env.CHROME) return process.env.CHROME
  const cache = path.join(homedir(), 'Library/Caches/ms-playwright')
  try {
    const shell = readdirSync(cache)
      .filter((d) => d.startsWith('chromium_headless_shell'))
      .sort()
      .at(-1)
    const inside = path.join(cache, shell)
    return path.join(
      inside,
      readdirSync(inside).find((d) => d.startsWith('chrome')),
      'chrome-headless-shell',
    )
  } catch {
    return '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
  }
}
const data = (file, type) => `data:${type};base64,${readFileSync(file).toString('base64')}`
const dots = readFileSync(path.join(site, 'src/styles/dots.css'), 'utf8')
const boom = data(path.join(site, 'public/fonts/boom.woff2'), 'font/woff2')

/** `covers`: one for an article, several for the blog itself. */
export const share = async ({ title, covers, wall, tone, dark }, to) => {
  const folder = mkdtempSync(path.join(tmpdir(), 'share-')),
    page = path.join(folder, 'page.html'),
    shot = path.join(folder, 'page.png')
  const size = title.length > 52 ? 62 : title.length > 40 ? 70 : 80
  const sheets = await Promise.all(
    covers.map(async (c) => {
      const small = path.join(folder, path.basename(c))
      await sharp(c)
        .resize({ width: covers.length > 1 ? 520 : 720 })
        .png()
        .toFile(small)
      return small
    }),
  )
  writeFileSync(
    page,
    `<!doctype html><meta charset="utf-8"><style>${dots}
@font-face{font-family:Boom;src:url(${boom})}
*{box-sizing:border-box;margin:0}
body{width:1200px;height:630px;overflow:hidden;position:relative;background:${wall};font:400 ${size}px/.95 Boom;color:${dark ? '#fff' : '#14121a'}}
body::before{content:"";position:absolute;inset:0;background:${tone};-webkit-mask:var(--dots-foot) 0 100% repeat-x;mask:var(--dots-foot) 0 100% repeat-x}
img{display:block;border:6px solid #14121a;box-shadow:11px 11px 0 #14121a}
.one{position:absolute;right:74px;top:-34px;width:440px;transform:rotate(5deg)}
.many{position:absolute;left:0;right:0;bottom:-120px;display:flex;gap:26px;justify-content:center}
.many img{width:262px;flex:none}
h1{position:absolute;left:64px;top:60px;width:${covers.length > 1 ? 1070 : 560}px;font:inherit;text-wrap:balance}
p{position:absolute;left:64px;bottom:50px;display:flex;align-items:center;gap:16px;font-size:40px;background:#fff;color:#14121a;border:5px solid #14121a;padding:9px 20px 9px 11px}
p img{width:50px;border:0;box-shadow:none}
</style><h1>${title}</h1>${covers.length > 1 ? `<div class="many">${sheets.map((s) => `<img src="${path.basename(s)}">`).join('')}</div>` : `<img class="one" src="${path.basename(sheets[0])}"><p><img src="${data(path.join(site, 'public/icon-180.png'), 'image/png')}">Suddenly</p>`}`,
  )
  await promisify(execFile)(browser(), [
    '--headless',
    '--disable-gpu',
    '--hide-scrollbars',
    '--allow-file-access-from-files',
    '--force-device-scale-factor=1',
    '--window-size=1200,630',
    '--virtual-time-budget=3000',
    `--user-data-dir=${path.join(folder, 'browser')}`,
    `--screenshot=${shot}`,
    `file://${page}`,
  ])
  await sharp(shot).jpeg({ quality: 82, mozjpeg: true, chromaSubsampling: '4:4:4' }).toFile(to)
  rmSync(folder, { recursive: true, force: true })
}
