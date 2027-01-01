// The four photos the page starts with, together with what the app found in them, and what we can tell about anyone else’s.
import type { Asset, Scene } from './page'
import scenes from './scenes.json'
import type { Box } from './shapes'

const levels = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_',
  GRID = 24
const box = (b: number[]): Box => ({ x: b[0], y: b[1], w: b[2], h: b[3] })
export type Sample = keyof typeof scenes
export const samples: Sample[] = ['night', 'lamp', 'startled', 'door']
const names: Record<Sample, string> = {
  night: 'A cat on a wall, looking at a lighthouse',
  lamp: 'The lamp of the lighthouse',
  startled: 'The cat, wide-eyed',
  door: 'A robot in a doorway, and the cat',
}

const loaded = new Map<string, Promise<Asset>>()
export const sample = (id: Sample) => {
  let p = loaded.get(id)
  if (!p)
    loaded.set(
      id,
      (p = (async () => {
        const image = new Image(),
          s = scenes[id]
        // From the top: an article of the blog uses them too, two folders down.
        image.src = `/photos/${id}.webp`
        await image.decode()
        const scene: Scene = {
          faces: s.faces.map((f) => ({ box: box(f.box), mouth: { x: f.mouth[0], y: f.mouth[1] } })),
          subject: s.subject ? box(s.subject) : null,
          attention: [...s.map].map((c) => levels.indexOf(c) / 63),
        }
        return { id, image, w: image.naturalWidth, h: image.naturalHeight, scene, name: names[id] }
      })()),
    )
  return p
}

/**
 * The app asks the Mac where faces and subjects are. A web page can’t, so this only guesses: what differs from the
 * picture’s edges and has detail in it is probably what the picture is about.
 */
const guess = (image: ImageBitmap): Scene => {
  const n = GRID * 4,
    c = document.createElement('canvas')
  c.width = c.height = n
  const x = c.getContext('2d', { willReadFrequently: true })!
  x.imageSmoothingQuality = 'high'
  x.drawImage(image, 0, 0, n, n)
  const d = x.getImageData(0, 0, n, n).data,
    at = (i: number, j: number) => {
      const k = (j * n + i) * 4
      return [d[k], d[k + 1], d[k + 2]]
    }
  const rim: number[][] = []
  for (let i = 0; i < n; i += 3) rim.push(at(i, 0), at(0, i), at(n - 1, i))
  const map = Array.from({ length: GRID * GRID }, (_, q) => {
    const gx = q % GRID,
      gy = Math.floor(q / GRID)
    let far = 0,
      rough = 0
    for (let j = 0; j < 4; j++)
      for (let i = 0; i < 4; i++) {
        const p = at(gx * 4 + i, gy * 4 + j),
          r = at(Math.min(n - 1, gx * 4 + i + 1), gy * 4 + j),
          u = at(gx * 4 + i, Math.min(n - 1, gy * 4 + j + 1)),
          gap = (a: number[], b: number[]) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2])
        far += rim.map((e) => gap(p, e)).sort((a, b) => a - b)[Math.floor(rim.length * 0.25)]
        rough += gap(p, r) + gap(p, u)
      }
    const cx = (gx + 0.5) / GRID - 0.5,
      cy = (gy + 0.5) / GRID - 0.52
    return (far * 0.6 + rough) * Math.exp(-(cx * cx + cy * cy) * 5)
  })
  const top = [...map].sort((a, b) => b - a)[Math.floor(map.length * 0.04)] || 1,
    attention = map.map((v) => Math.min(1, v / top))
  let x0 = GRID,
    y0 = GRID,
    x1 = 0,
    y1 = 0
  attention.forEach((v, q) => {
    if (v > 0.5) {
      const i = q % GRID,
        j = Math.floor(q / GRID)
      x0 = Math.min(x0, i)
      x1 = Math.max(x1, i + 1)
      y0 = Math.min(y0, j)
      y1 = Math.max(y1, j + 1)
    }
  })
  return {
    faces: [],
    subject: x1 > x0 ? { x: x0 / GRID, y: y0 / GRID, w: (x1 - x0) / GRID, h: (y1 - y0) / GRID } : null,
    attention,
  }
}

let own = 0
/** Somebody’s own picture. It never leaves the browser. */
export const personal = async (file: Blob): Promise<Asset> => {
  const whole = await createImageBitmap(file, { imageOrientation: 'from-image' }),
    k = Math.min(1, 1600 / Math.max(whole.width, whole.height))
  const image =
    k < 1
      ? await createImageBitmap(whole, {
          resizeWidth: Math.round(whole.width * k),
          resizeHeight: Math.round(whole.height * k),
          resizeQuality: 'high',
        })
      : whole
  return { id: `own${++own}`, image, w: image.width, h: image.height, scene: guess(image), name: 'Your picture' }
}
