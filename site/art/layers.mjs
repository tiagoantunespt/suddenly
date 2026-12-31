// Cuts the hero's layers out: each toy goes through the app's Ink look by itself and gets a holding line, as a drawn figure has.
// Usage: node art/layers.mjs <folder with Blender's layers> <folder for the results>
import { execFileSync } from 'node:child_process'
import { mkdirSync } from 'node:fs'
import path from 'node:path'
import sharp from 'sharp'

const [from, to] = process.argv.slice(2)
const tool = path.resolve(import.meta.dirname, '../../.build/debug/artwork'),
  work = path.join(from, 'work')
mkdirSync(work, { recursive: true })
mkdirSync(to, { recursive: true })
// Every layer goes by the lights and darks of the whole scene, so they still belong together.
const night = path.resolve(import.meta.dirname, '../../video/public/photos/lit.jpg')
const INK = { r: 20, g: 18, b: 26 }

/** A toy on a plain ground, inked by the app, then cut out again along its own edge. `dot` is how many pixels lie between two dots. */
async function inked(name, { ground, dot, line, like = night }) {
  const file = path.join(from, `${name}.png`),
    { width, height } = await sharp(file).metadata()
  const flat = path.join(work, `${name}.png`),
    scale = dot / 3.1
  await sharp(file).flatten({ background: ground }).png().toFile(flat)
  execFileSync(tool, ['film', 'whole', flat, name, work, String(width / scale), String(scale), like, 'ink'])
  const art = await sharp(path.join(work, `${name}-ink.png`))
    .resize(width, height, { fit: 'fill' })
    .removeAlpha()
    .raw()
    .toBuffer()
  const alpha = await sharp(file).extractChannel('alpha').raw().toBuffer()
  const s = line / 1.28
  const reach = await sharp(alpha, { raw: { width, height, channels: 1 } })
    .blur(s)
    .linear(9, -9 * 20)
    .toColourspace('b-w')
    .raw()
    .toBuffer()
  const out = Buffer.alloc(width * height * 4)
  for (let i = 0; i < width * height; i++) {
    const a = alpha[i] / 255,
      l = Math.max(a, reach[i] / 255)
    out[i * 4] = art[i * 3] * a + INK.r * (1 - a)
    out[i * 4 + 1] = art[i * 3 + 1] * a + INK.g * (1 - a)
    out[i * 4 + 2] = art[i * 3 + 2] * a + INK.b * (1 - a)
    out[i * 4 + 3] = Math.round(l * 255)
  }
  return sharp(out, { raw: { width, height, channels: 4 } })
}

const jobs = {
  'cat-lit': { ground: '#14121a', dot: 13, line: 5 },
  'light-lit': { ground: '#14121a', dot: 12, line: 5 },
  'things-lit': { ground: '#1f6fc4', dot: 12, line: 4 },
  'far-lit': { ground: '#2f8fe0', dot: 12, line: 3 },
  'near-lit': { ground: '#1c4f9c', dot: 12, line: 3 },
}
for (const [name, how] of Object.entries(jobs)) {
  const picture = await inked(name, how)
  await picture.png().toFile(path.join(to, `${name}.png`))
  console.log(name)
}
