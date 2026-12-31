// Puts every picture the page shows into public/, in the sizes and formats browsers want.
// Usage: node art/images.mjs <folder with toys.sh's pictures> <folder with comics.sh's pages> <folder with windows.sh's screenshots> [art/things…]
// Names at the end limit it to pictures that start with them.
import { execFileSync } from 'node:child_process'
import { existsSync, mkdirSync, statSync } from 'node:fs'
import path from 'node:path'
import sharp from 'sharp'

const [toys, comics, windows] = process.argv.slice(2, 5).map((d) => path.resolve(d)),
  only = process.argv.slice(5)
const site = path.resolve(import.meta.dirname, '..'),
  film = path.resolve(site, '../video/public')
const ink = path.join(toys, 'ink')
if (!existsSync(path.join(ink, 'cat-lit.png')))
  execFileSync('node', [path.join(import.meta.dirname, 'layers.mjs'), toys, ink], { stdio: 'inherit' })

/** One picture as AVIF and WebP, `widths` pixels wide. */
async function put(from, to, widths, { avif = 52, webp = 80, crop, square } = {}) {
  for (const w of widths) {
    const file = path.join(site, 'public', widths.length > 1 ? `${to}-${w}` : to)
    mkdirSync(path.dirname(file), { recursive: true })
    let p = sharp(from)
    if (crop) p = p.extract(crop)
    p = p.resize({ width: w, height: square ? w : undefined, withoutEnlargement: true, kernel: 'lanczos3' })
    await Promise.all([
      p.clone().avif({ quality: avif, effort: 6, chromaSubsampling: '4:4:4' }).toFile(`${file}.avif`),
      p.clone().webp({ quality: webp, effort: 5, smartSubsample: true }).toFile(`${file}.webp`),
    ])
    console.log(
      path.relative(site, file),
      Math.round(statSync(`${file}.avif`).size / 1000),
      Math.round(statSync(`${file}.webp`).size / 1000),
      'kB',
    )
  }
}

const jobs = []
const add = (...a) => {
  if (!only.length || only.some((o) => a[1].startsWith(o))) jobs.push(() => put(...a))
}
// The first panel.
for (const [name, widths] of Object.entries({
  cat: [700, 1200],
  light: [600, 1100],
  far: [1200, 2400],
  near: [1200, 2400],
  things: [1000, 2000],
}))
  add(path.join(ink, `${name}-lit.png`), `art/${name}`, widths, { avif: 50, webp: 78 })
for (const [name, widths] of Object.entries({
  cat: [600, 1000],
  light: [500, 900],
  far: [1000, 1800],
  near: [1000, 1800],
  sky: [900, 1600],
}))
  add(path.join(toys, `${name}-dark.png`), `art/${name}-dark`, widths, { avif: 46, webp: 72 })
// One photo in five looks: all cut the same way, so they line up.
const face = { left: 296, top: 330, width: 2106, height: 1010 }
for (const look of ['ink', 'newsprint', 'pop', 'noir', 'manga'])
  add(path.join(film, `film/close-${look}.jpg`), `looks/${look}`, [1000, 2000], { avif: 44, webp: 68, crop: face })
add(path.join(film, 'photos/startled.jpg'), 'looks/photo', [640])
// What the page's own little app starts with.
for (const name of ['night', 'lamp', 'startled', 'door'])
  add(path.join(film, `photos/${name}.jpg`), `photos/${name}`, [1280], { avif: 60, webp: 84 })
// Pages made by the app.
for (const name of ['holiday', 'birthday', 'homework', 'space', 'strip', 'storyboard', 'keeper'])
  add(
    path.join(comics, `${name}.png`),
    `comics/${name}`,
    ['strip', 'storyboard', 'keeper'].includes(name) ? [900, 1800] : [620, 1240],
    { avif: 48, webp: 74 },
  )
// The app, whole and up close.
for (const name of [
  'keeper-looks',
  'keeper-script',
  'holiday-page',
  'holiday-balloon',
  'birthday-look',
  'birthday-noise',
  'space-dark',
])
  add(path.join(windows, `${name}.png`), `windows/${name}`, [1100, 2200], { avif: 56, webp: 80 })
for (const n of [1, 2, 3, 4])
  add(path.join(windows, `read-${n}.png`), `windows/read-${n}`, [1100, 2200], { avif: 48, webp: 72 })
add(path.join(windows, 'guide-cast.png'), 'windows/guide-cast', [1000, 2000], { avif: 56, webp: 80 })
add(path.join(windows, 'guide-story.png'), 'windows/close-guide', [1040], {
  avif: 60,
  webp: 84,
  crop: { left: 924, top: 264, width: 1052, height: 612 },
})
const closeups = {
  'holiday-page': [2040, 120, 504, 680],
  'keeper-script': [24, 300, 384, 712],
  'birthday-look': [2040, 408, 504, 436],
  'holiday-balloon': [2040, 118, 504, 380],
  'birthday-noise': [2040, 112, 504, 610],
  'space-dark': [2040, 408, 504, 436],
}
for (const [name, [left, top, width, height]] of Object.entries(closeups))
  add(path.join(windows, `${name}.png`), `windows/close-${name}`, [width], {
    avif: 62,
    webp: 86,
    crop: { left, top, width, height },
  })
// The film's poster. The cat looks up from the book, and blinks, when someone points at the button.
const cat = { left: 960, top: 250, width: 540, height: 780 }
add(path.join(film, 'closing/000.jpg'), 'film/poster', [960, 1920], { avif: 52, webp: 78 })
for (const [name, n] of [
  ['glance', '016'],
  ['blink', '032'],
])
  add(path.join(film, `closing/${n}.jpg`), `film/${name}`, [540], { avif: 52, webp: 78, crop: cat })
// The last panel: the same evening, inked by the app.
if (!existsSync(path.join(toys, 'reading-ink.png')))
  execFileSync(path.resolve(site, '../.build/debug/artwork'), [
    'film',
    'whole',
    path.join(film, 'closing/016.jpg'),
    'reading',
    toys,
    '560',
    '3.43',
    path.join(film, 'closing/016.jpg'),
    'ink',
  ])
add(path.join(toys, 'reading-ink.png'), 'comics/reading', [1000, 1920], { avif: 46, webp: 72 })
// Stickers and signs.
for (const name of ['cat', 'robot'])
  add(path.join(film, `film/${name}.png`), `art/${name}-sticker`, [360, 760], { avif: 55, webp: 80 })
await Promise.all(
  Array.from({ length: 5 }, async () => {
    for (let j; (j = jobs.shift()); ) await j()
  }),
)
for (const [w, name] of [
  [32, 'icon-32'],
  [180, 'icon-180'],
  [512, 'icon-512'],
])
  await sharp(path.join(film, 'film/icon.png'))
    .resize(w)
    .png({ compressionLevel: 9 })
    .toFile(path.join(site, 'public', `${name}.png`))
