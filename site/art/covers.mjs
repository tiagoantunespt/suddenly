// Has the app make the covers in the Books part of the page, and cuts them where they are folded. The first of them is also printed, and photographed for the first panel.
// Usage: node art/covers.mjs <folder with toys.sh's photos> <folder for the comics> [night cat tom moon printed]
// BOOK=<folder> is where the sheet of Tom's cover is (see README.md). Without it, his stays as it is.
// Needs the app (scripts/build-app.sh debug, or SUDDENLY_HELPER=…), pdftoppm and Blender.
import { execFileSync } from 'node:child_process'
import { rmSync } from 'node:fs'
import path from 'node:path'
import sharp from 'sharp'
import { app, repo } from './blog/app.mjs'
import { comics } from './blog/comics.mjs'
import { put } from './put.mjs'

const [toys, out] = process.argv.slice(2, 4).map((d) => path.resolve(d)),
  only = process.argv.slice(4),
  wanted = (name) => !only.length || only.includes(name)
const { tool, make } = app(out)
/** Dots for an inch of it, and how much is cut off after printing. */
const DPI = 250,
  CUT = 0.125

/** The cover as one picture, back, spine and front, for a book of so many pages. */
const sheet = async (comic, name, pages, paper, dpi = DPI) => {
  const to = path.join(out, `${name}-${pages}`)
  // The app never writes over a file that is there.
  rmSync(`${to}.pdf`, { force: true })
  await tool('export_comic', { comic, format: 'cover', book_pages: pages, paper, to: `${to}.pdf` })
  execFileSync('pdftoppm', ['-r', dpi, '-png', '-singlefile', `${to}.pdf`, to])
  return `${to}.png`
}

/** Cuts a sheet where it is folded. The words on the spine become strips of their own, so the page can make them smaller on a thin book. */
const cut = async (file, name, w, h) => {
  const all = await sharp(file).metadata(),
    px = (inches) => Math.round(inches * DPI),
    spine = all.width / DPI - 2 * (w + CUT),
    middle = CUT + w + spine / 2
  const box = (left, top, width, height) => ({ left: px(left), top: px(top), width: px(width), height: px(height) })
  // Above the words there is nothing but its color.
  const color = await sharp(
    await sharp(file)
      .extract(box(middle - 0.05, CUT + h * 0.01, 0.1, h * 0.03))
      .toBuffer(),
  ).stats()
  const whole = { avif: 54, webp: 80 },
    words = { avif: 60, webp: 84 }
  await put(file, `books/${name}-back`, [560, 1120], {
    crop: { ...box(0, 0, CUT + w, 0), height: all.height },
    ...whole,
  })
  await put(file, `books/${name}-front`, [560, 1120], {
    crop: { left: all.width - px(CUT + w), top: 0, width: px(CUT + w), height: all.height },
    ...whole,
  })
  // As it is once it has been cut, for the plank. The first one is also on a card.
  const trimmed = { crop: box(CUT + w + spine, CUT, w, h), ...whole }
  await put(file, `books/${name}-240`, [240], trimmed)
  if (name === 'night') await put(file, `books/${name}`, [620, 1240], trimmed)
  // The app starts both six hundredths of the height from the ends.
  const strip = (top, high) => box(middle - h * 0.025, CUT + h * top, h * 0.05, h * high)
  await put(file, `books/${name}-title`, [strip(0, 1).width], { crop: strip(0.05, 0.6), ...words })
  await put(file, `books/${name}-name`, [strip(0, 1).width], { crop: strip(0.67, 0.28), ...words })
  const hex = color.channels
    .slice(0, 3)
    .map((c) => Math.round(c.mean).toString(16).padStart(2, '0'))
    .join('')
  console.log(`${name}: ${w} × ${h} inches, its spine is #${hex}`)
}

// MARK: Two novels that don't exist, each with one picture
const novels = {
  night: {
    title: 'An Ordinary Night',
    photo: 'novel.jpg',
    style: 'classic',
    look: 'original',
    page: [5.5, 8.5],
    back: 'Nothing ever happens at the lighthouse, and that is how the cat likes it. Then, one Tuesday in October, somebody turns on the light. Nobody has lived up there for eleven years. Somebody has to go and look, and the dog next door says he is busy.',
  },
  cat: {
    title: 'Nobody Fed the Cat',
    photo: 'hungry.jpg',
    style: 'bold',
    look: 'noir',
    page: [5, 8],
    back: 'On Tuesday, the bowl was full. On Wednesday it is empty, and nobody in the house knows anything about it. Everybody has an alibi. The cat has a list, a very long memory, and all night.',
  },
}
const written = {}
for (const [name, n] of Object.entries(novels).filter(
  ([name]) => wanted(name) || (name === 'night' && wanted('printed')),
)) {
  const [w, h] = n.page,
    comic = await make({
      title: n.title,
      author: 'Your Name',
      script: 'PAGE 1\nPANEL 1: The cover.',
      size: `Book ${w} × ${h} in`,
    })
  await tool('add_pictures', {
    comic,
    pictures: [{ file: path.join(toys, n.photo), page: 1, panel: 1, look: n.look }],
  })
  await tool('change_comic', { comic, title_style: n.style })
  await tool('change_pages', { comic, action: 'cover' })
  await tool('change_pages', { comic, action: 'back_cover', words: n.back })
  written[name] = comic
  // A thick one, so the words on its spine are as large as they get.
  if (wanted(name)) await cut(await sheet(comic, name, 500, 'cream'), name, w, h)
}

// MARK: A picture book, played by the actors that come with the app
if (wanted('moon')) {
  const { cast, ...moon } = comics.moon,
    comic = await make({ ...moon, author: 'Your Name' })
  await tool('change_comic', { comic, title_style: 'friendly' })
  for (const s of cast) await tool('stage_cast', { comic, page: 1, ...s })
  await tool('change_pages', { comic, action: 'cover' })
  await tool('stage_cast', {
    comic,
    page: 0,
    panels: [1],
    who: ['NINA', 'CAT'],
    place: 'rooftops',
    night: true,
    shot: 'full',
  })
  // A little smaller, so her hair stays out of the title.
  const nina = (await tool('read_comic', { comic })).match(/\[(\w+)\] NINA standing at ([\d.]+),([\d.]+)/)
  await tool('letter', {
    comic,
    page: 0,
    change: [{ id: nina[1], size: 0.9, x: Number(nina[2]), y: Number(nina[3]) + 0.025 }],
  })
  await tool('change_pages', {
    comic,
    action: 'back_cover',
    words:
      'Nina walks slowly. Nina walks fast. The moon comes too. A bedtime story for anyone who has ever looked out of a car window.',
  })
  await cut(await sheet(comic, 'moon', 500, 'premium'), 'moon', 8.5, 8.5)
}

// MARK: A real novel, whose cover Claude drew
if (process.env.BOOK && wanted('tom')) await cut(path.join(process.env.BOOK, 'book-sheet.png'), 'tom', 4.48, 6.719)

// MARK: The first one, printed
if (wanted('printed')) {
  const [w, h] = novels.night.page,
    dpi = 300,
    file = await sheet(written.night, 'night', 354, 'cream', dpi),
    { width } = await sharp(file).metadata(),
    spine = width - Math.round(2 * (w + CUT) * dpi)
  const piece = async (name, left, wide) => {
    const to = path.join(out, `${name}.png`)
    await sharp(file)
      .extract({ left: Math.round(left * dpi), top: Math.ceil(CUT * dpi), width: wide, height: Math.round(h * dpi) })
      .toFile(to)
    return to
  }
  const front = await piece('front', CUT + w + spine / dpi, Math.round(w * dpi)),
    side = await piece('spine', CUT + w, spine),
    photo = path.join(out, 'printed.png')
  execFileSync('/Applications/Blender.app/Contents/MacOS/Blender', [
    ...['-b', '--factory-startup', '--python', path.join(repo, 'video/photos/shoot.py'), '--', 'shelf', photo],
    ...['1300', '112', 'at=-4.55,-2.2,2.55', 'lens=88', 'ratio=1', 'exposure=0.25', 'clear=1'],
    ...[`front=${front}`, `spine=${side}`],
  ])
  await put(photo, 'art/book', [700, 1200], { avif: 50, webp: 78 })
}
