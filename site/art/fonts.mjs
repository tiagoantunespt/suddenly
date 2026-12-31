// The app's own two typefaces for the page: WOFF2 files, and the outlines of the display letters for the noises and the title, which are bent into shape.
// Usage: node art/fonts.mjs
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import path from 'node:path'
import opentype from 'opentype.js'
import wawoff from 'wawoff2'

const site = path.resolve(import.meta.dirname, '..'),
  from = path.resolve(site, '../video/public/fonts')
mkdirSync(path.join(site, 'public/fonts'), { recursive: true })
for (const [file, name] of [
  ['SuddenlyBoom', 'boom'],
  ['SuddenlyLetters-Regular', 'letters'],
  ['SuddenlyLetters-Bold', 'letters-bold'],
  ['SuddenlyLetters-Italic', 'letters-italic'],
  ['SuddenlyLetters-BoldItalic', 'letters-bold-italic'],
]) {
  const packed = await wawoff.compress(readFileSync(path.join(from, `${file}.ttf`)))
  writeFileSync(path.join(site, `public/fonts/${name}.woff2`), packed)
  console.log(name, Math.round(packed.length / 1000), 'kB')
}

const font = opentype.parse(readFileSync(path.join(from, 'SuddenlyBoom.ttf')).buffer),
  n = (v) => Math.round((v * 1000) / font.unitsPerEm)
const characters = [
  ...'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!?.,-–&\'’"“”…*+%$€#@:;/()★♥♪ÁÀÂÃÄÅÇÉÈÊËÍÎÏÑÓÒÔÕÖØÚÙÛÜŒÆßáàâãäåçéèêëíîïñóòôõöøúùûüœæ ',
]
const glyphs = {}
for (const c of characters) {
  const g = font.charToGlyph(c)
  if (!g || (g.index === 0 && c !== ' ')) {
    console.log('no', c)
    continue
  }
  let d = ''
  for (const p of g.getPath(0, 0, font.unitsPerEm).commands)
    d +=
      p.type +
      [p.x1, p.y1, p.x2, p.y2, p.x, p.y]
        .filter((v) => v !== undefined)
        .map(n)
        .join(' ')
  glyphs[c] = [n(g.advanceWidth), d]
}
const pairs = {}
for (const a of characters)
  for (const b of characters) {
    const k = glyphs[a] && glyphs[b] ? n(font.getKerningValue(font.charToGlyph(a), font.charToGlyph(b))) : 0
    if (k) pairs[a + b] = k
  }
const cap = n(font.tables.os2.sCapHeight || font.charToGlyph('H').getMetrics().yMax)
mkdirSync(path.join(site, 'src/comic'), { recursive: true })
const pick = (s) => Object.fromEntries([...s].map((c) => [c, glyphs[c]]))
writeFileSync(
  path.join(site, 'src/comic/title.json'),
  JSON.stringify({
    cap,
    glyphs: pick('SsUuDdEeNnLlYy'),
    pairs: Object.fromEntries(Object.entries(pairs).filter(([k]) => /^[suddenly]{2}$/i.test(k))),
  }),
)
writeFileSync(path.join(site, 'src/comic/letters.json'), JSON.stringify({ cap, glyphs, pairs }))
console.log(Object.keys(glyphs).length, 'letters,', Object.keys(pairs).length, 'pairs, cap', cap)
