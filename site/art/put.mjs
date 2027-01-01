// Puts one picture where the site finds it, in the sizes and formats browsers want.
import { mkdirSync, statSync } from 'node:fs'
import path from 'node:path'
import sharp from 'sharp'

const site = path.resolve(import.meta.dirname, '..')

/** One picture as AVIF and WebP, `widths` pixels wide. */
export async function put(from, to, widths, { avif = 52, webp = 80, crop, square, effort = 6 } = {}) {
  for (const w of widths) {
    const file = path.join(site, 'public', widths.length > 1 ? `${to}-${w}` : to)
    mkdirSync(path.dirname(file), { recursive: true })
    let p = sharp(from)
    if (crop) p = p.extract(crop)
    p = p.resize({ width: w, height: square ? w : undefined, withoutEnlargement: true, kernel: 'lanczos3' })
    await Promise.all([
      p.clone().avif({ quality: avif, effort, chromaSubsampling: '4:4:4' }).toFile(`${file}.avif`),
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
