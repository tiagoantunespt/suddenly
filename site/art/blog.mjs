// Has the app make the blog's pictures, so the articles only show what it can do, and puts them into public/blog/pictures.
// Usage: node art/blog.mjs <folder with toys.sh's photos> <folder for the comics and their pictures> [cover-kdp comic-dad share-kdp…]
// BOOK=<folder> adds the pictures of a real book: windows/book.txt's screenshots, the sheet of its cover and its scenes (see README.md).
// Names at the end limit it to pictures that start with them.
// Needs the app (scripts/build-app.sh debug, or SUDDENLY_HELPER=…), the picture tool (swift build --product artwork) and a Chromium.
import { execFileSync } from 'node:child_process'
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import path from 'node:path'
import sharp from 'sharp'
import { articles } from '../blog/build.ts'
import { app, repo, together } from './blog/app.mjs'
import { comics } from './blog/comics.mjs'
import { H, scenes, W } from './blog/scenes.mjs'
import { share } from './blog/share.mjs'
import { put } from './put.mjs'

const [toys, out] = process.argv.slice(2, 4).map((d) => path.resolve(d)),
  only = process.argv.slice(4),
  wanted = (name) => !only.length || only.some((o) => name.startsWith(o)),
  pieces = path.join(out, 'pieces'),
  site = path.join(repo, 'site'),
  list = path.join(site, 'blog/pictures.json')
const { tool, make, save } = app(out)
for (const d of ['scenes', 'covers', 'pages']) mkdirSync(path.join(out, d), { recursive: true })
mkdirSync(path.join(site, 'public/blog/pictures'), { recursive: true })
if (!existsSync(path.join(pieces, 'girl-calm.png')))
  execFileSync(path.join(repo, '.build/debug/artwork'), ['pieces', pieces], { stdio: 'inherit' })

const sizes = new Map()
for (const f of ['man', 'woman', 'boy', 'girl', 'grandpa', 'grandma', 'baby', 'hero', 'dog', 'cat', 'robot'])
  for (const m of ['calm', 'happy', 'shouting', 'surprised', 'sad', 'thinking', 'sleepy']) {
    const { width, height } = await sharp(path.join(pieces, `${f}-${m}.png`)).metadata()
    sizes.set(`${f}-${m}`, width / height)
  }

/** The same picture twice, as it was and as the app inked it, with one slanted cut between them. */
const split = async (photo, name) => {
  const comic = await make({ title: `${name} ink`, script: 'PAGE 1\nPANEL 1: A beach.', look: 'ink' })
  await tool('change_pages', { comic, action: 'layout', page: 1, layout: 'Splash' })
  await tool('add_pictures', { comic, pictures: [{ file: photo, page: 1, panel: 1, look: 'ink' }] })
  await tool('change_panels', { comic, page: 1, panels: [1], bleed: true, border: 'none' })
  const inked = path.join(out, 'scenes', `${name}-ink.png`),
    plain = path.join(out, 'scenes', `${name}-plain.png`)
  await save(comic, 1, inked)
  await tool('change_panels', { comic, page: 1, panels: [1], look: 'original' })
  await save(comic, 1, plain)
  const { width: w, height: h } = await sharp(inked).metadata(),
    top = w * 0.66,
    foot = w * 0.3
  const mask = Buffer.from(
      `<svg width="${w}" height="${h}"><path d="M${top} 0H${w}V${h}H${foot}z" fill="#fff"/></svg>`,
    ),
    edge = Buffer.from(
      `<svg width="${w}" height="${h}"><path d="M${top} -9L${foot} ${h + 9}" stroke="#14121a" stroke-width="34"/><path d="M${top} -9L${foot} ${h + 9}" stroke="#fff" stroke-width="20"/></svg>`,
    )
  const half = await sharp(inked)
    .ensureAlpha()
    .composite([{ input: mask, blend: 'dest-in' }])
    .png()
    .toBuffer()
  return sharp(plain)
    .composite([{ input: half }, { input: edge }])
    .png()
    .toBuffer()
}

const all = scenes(pieces, toys, (n) => sizes.get(n))
const cover = async (slug) => {
  const s = all[slug],
    picture = path.join(out, 'scenes', `${slug}.png`)
  if (s.split) await sharp(await split(s.split, slug)).toFile(picture)
  else if (s.photo)
    await sharp(path.join(repo, 'video/public/photos', `${s.photo}.jpg`))
      .png()
      .toFile(picture)
  else
    await sharp(
      Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}">${s.svg.join('')}</svg>`),
      {
        unlimited: true,
      },
    )
      .png()
      .toFile(picture)
  const comic = await make({ title: s.title, script: 'PAGE 1\nPANEL 1: The cover.' })
  await tool('add_pictures', { comic, pictures: [{ file: picture, page: 1, panel: 1, look: s.look ?? 'original' }] })
  if (s.style) await tool('change_comic', { comic, title_style: s.style })
  await tool('change_pages', { comic, action: 'cover' })
  if (s.letters) {
    // The lines of the title, from top to bottom.
    const lines = [
        ...(await tool('read_comic', { comic })).split('Page 1')[0].matchAll(/\[(\w+)\] effect at ([\d.]+),([\d.]+)/g),
      ],
      { top, color, size } = s.letters,
      up = top ? Number(lines[0][3]) - top : 0
    await tool('letter', {
      comic,
      page: 0,
      change: lines.map(([, id, x, y]) => ({
        id,
        x: Number(x),
        y: Number(y) - up,
        ...(color && { color }),
        ...(size && { size }),
      })),
    })
  }
  if (s.say) await tool('letter', { comic, page: 0, add: s.say.map((e) => ({ panel: 1, ...e })) })
  await save(comic, 0, path.join(out, 'covers', `${slug}.png`))
  console.log(slug)
}

/** One of comics.mjs, laid out, cast and drawn. Saves every page of it, and returns how many there are. */
const comic = async (name) => {
  const { layout, lettering, cast = [], drawn = {}, moves = [], crop: _, ...c } = comics[name],
    at = await make(c),
    pages = (c.script.match(/^PAGE /gm) ?? ['']).length
  if (layout) await tool('change_pages', { comic: at, action: 'layout', page: 1, ...layout })
  if (lettering) await tool('change_comic', { comic: at, lettering_size: lettering })
  for (const s of cast) await tool('stage_cast', { comic: at, page: 1, ...s })
  if (Object.keys(drawn).length) {
    // Each drawing has to have the shape of its panel.
    const said = await tool('read_comic', { comic: at })
    const shape = (n) =>
      said
        .match(new RegExp(`Panel ${n}: (\\d+) × (\\d+) points`))
        .slice(1)
        .map(Number)
    await tool('add_pictures', {
      comic: at,
      pictures: Object.entries(drawn).map(([n, draw]) => ({ page: 1, panel: Number(n), svg: draw(...shape(n)) })),
    })
  }
  // Balloons somebody would drag to a better place, found by what they say.
  if (moves.length) {
    const said = (await tool('read_comic', { comic: at })).split(/^Page /m).slice(1)
    for (const { says, page: p = 1, ...change } of moves) {
      const line = said[p - 1].split('\n').find((l) => l.toLowerCase().includes(says.toLowerCase()) && l.includes('['))
      if (!line) throw new Error(`Nobody says “${says}” on page ${p} of ${name}.`)
      await tool('letter', { comic: at, page: p, change: [{ id: line.match(/\[(\w+)\]/)[1], ...change }] })
    }
  }
  for (let p = 1; p <= pages; p++)
    await save(at, p, path.join(out, 'pages', pages > 1 ? `${name}-${p}.png` : `${name}.png`))
  return pages
}

/** What the blog's pages need to know about each picture: how large it is, and in which widths. */
const known = existsSync(list) ? JSON.parse(readFileSync(list, 'utf8')) : {}
const publish = async (file, name, widths, more) => {
  let { width, height } = await sharp(file).metadata()
  if (more.edge) {
    // Without the margin of the page: what is left is one panel.
    const e = Math.round(width * more.edge)
    more = { ...more, crop: { left: e, top: e, width: (width -= 2 * e), height: (height -= 2 * e) } }
  }
  await put(file, `blog/pictures/${name}`, widths, { effort: 4, ...more })
  known[name] = [Math.max(...widths), Math.round((Math.max(...widths) * height) / width), widths]
}

const slugs = Object.keys(all)
// A few at a time: each starts the app's helper anew.
await together(
  4,
  slugs.filter((s) => wanted(`cover-${s}`)).map((s) => () => cover(s)),
)
await together(
  4,
  slugs
    .filter((s) => wanted(`cover-${s}`))
    .map(
      (s) => () => publish(path.join(out, 'covers', `${s}.png`), `cover-${s}`, [320, 640, 960], { avif: 50, webp: 78 }),
    ),
)
const names = Object.keys(comics).filter((n) => wanted(`comic-${n}`))
await together(
  4,
  names.map((n) => () => comic(n)),
)
await together(
  4,
  readdirSync(path.join(out, 'pages'))
    .filter((f) => names.includes(f.replace(/(-\d)?\.png$/, '')))
    .map((f) => () => {
      const edge = comics[f.replace(/(-\d)?\.png$/, '')].crop
      return publish(path.join(out, 'pages', f), `comic-${f.slice(0, -4)}`, edge ? [320, 640] : [480, 800, 1400], {
        avif: 50,
        webp: 78,
        edge,
      })
    }),
)
// The first page of the moon story, told both ways: Page > Tell It Like a Storybook, and back. For the first page of the site.
if (wanted('home-moon')) {
  const { cast, ...moon } = comics.moon,
    at = await make({ ...moon, title: `${moon.title} Twice` })
  for (const s of cast) await tool('stage_cast', { comic: at, page: 1, ...s })
  await save(at, 1, path.join(out, 'home', 'moon-story.png'))
  await tool('change_comic', { comic: at, storybook: false })
  const caption = (await tool('read_comic', { comic: at })).match(/\[(\w+)\] caption/)[1]
  await tool('letter', { comic: at, page: 1, change: [{ id: caption, x: 0.72, y: 0.095 }] })
  await save(at, 1, path.join(out, 'home', 'moon-comic.png'))
  for (const n of ['moon-story', 'moon-comic'])
    await put(path.join(out, 'home', `${n}.png`), `books/${n}`, [560, 1120], { avif: 54, webp: 80 })
}
// Three photos, as they come out of a camera.
await together(
  3,
  ['beach', 'beach-robot', 'beach-cat']
    .filter((n) => wanted(`photo-${n}`))
    .map((n) => () => publish(path.join(toys, `${n}.jpg`), `photo-${n}`, [480, 960, 1500], { avif: 54, webp: 80 })),
)
// A real book. Claude drew its cover and its scenes, so they can't be made again, only published again.
if (process.env.BOOK)
  await together(
    4,
    Object.entries({
      'book-scenes': [1000, 2000],
      'book-letters': [1000, 2000],
      'book-open': [1100, 2200],
      'book-sheet': [800, 1600, 2400],
      'tom-fence': [360, 720],
      'tom-graveyard': [360, 720],
      'tom-raft': [360, 720],
      'tom-bats': [360, 720],
      'tom-actors-1': [360, 720],
      'tom-actors-2': [360, 720],
    })
      .filter(([name]) => wanted(name))
      .map(
        ([name, widths]) =>
          () =>
            publish(path.join(process.env.BOOK, `${name}.png`), name, widths, { avif: 54, webp: 80 }),
      ),
  )
// The same cover, cut where it is folded, for the book on the first page of the site. 250 dots are an inch of it.
if (process.env.BOOK && wanted('home-cover')) {
  const sheet = path.join(process.env.BOOK, 'book-sheet.png')
  for (const [name, widths, left, top, width, height] of [
    ['back', [560, 1120], 0, 0, 1151, 1743],
    ['front', [560, 1120], 1333, 0, 1151, 1743],
    // The words on the spine get smaller on a thin book, each from its own end.
    ['title', [48], 1218, 124, 48, 988],
    ['name', [48], 1218, 1322, 48, 294],
  ])
    await put(sheet, `books/cover-${name}`, widths, { crop: { left, top, width, height }, avif: 56, webp: 82 })
}
// The window for books again, among the other windows of the app, with its letters up close.
if (process.env.BOOK && wanted('home-window'))
  await put(path.join(process.env.BOOK, 'book-letters.png'), 'windows/close-book', [1040], {
    crop: { left: 912, top: 796, width: 1060, height: 374 },
    avif: 60,
    webp: 84,
  })
// What the first page of the site shows as well.
for (const [name, widths] of Object.entries({
  'comics/holiday': [620, 1240],
  'windows/guide-cast': [1000, 2000],
  'windows/holiday-page': [1100, 2200],
  'windows/holiday-balloon': [1100, 2200],
  'windows/keeper-script': [1100, 2200],
  'windows/birthday-look': [1100, 2200],
})) {
  const { width, height } = await sharp(path.join(site, 'public', `${name}-${Math.max(...widths)}.webp`)).metadata()
  known[name] = [width, height, widths]
}
const sorted = Object.fromEntries(Object.entries(known).sort(([a], [b]) => a.localeCompare(b)))
writeFileSync(
  list,
  `{\n${Object.entries(sorted)
    .map(([k, v]) => `  ${JSON.stringify(k)}: ${JSON.stringify(v).replaceAll(',', ', ')}`)
    .join(',\n')}\n}\n`,
)

// What other sites show for a link.
const links = [...articles(true).values()]
  .filter((a) => wanted(`share-${a.slug}`))
  .map((a) => () => {
    const [wall, tone] = a.wall.split(' ')
    return share(
      { title: a.title, covers: [path.join(out, 'covers', `${a.slug}.png`)], wall, tone, dark: a.dark },
      path.join(site, 'public/blog/pictures', `share-${a.slug}.jpg`),
    )
  })
if (wanted('share-blog'))
  links.push(() =>
    share(
      {
        title: 'How to make comics, picture books and covers',
        covers: [
          'make-a-picture-book',
          'kdp-cover-size',
          'personalized-comic-book-gift',
          'speech-bubble-placement',
        ].map((s) => path.join(out, 'covers', `${s}.png`)),
        wall: '#ffd62e',
        tone: '#f99b2c',
      },
      path.join(site, 'public/blog/pictures/share-blog.jpg'),
    ),
  )
await together(3, links)
