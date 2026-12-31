/** Looks through the finished film for broken frames. On a very busy Mac, Chrome now and then hands over an empty picture, too short to notice while watching. Usage: node check.ts <film.mp4> */
import { spawnSync } from 'node:child_process'

const W = 96,
  H = 54,
  SIZE = W * H * 3,
  film = process.argv[2] ?? 'out/suddenly.mp4'
const { stdout: px, status } = spawnSync(
  'npx',
  [
    'remotion',
    'ffmpeg',
    '-v',
    'error',
    '-i',
    film,
    '-vf',
    `scale=${W}:${H}`,
    '-pix_fmt',
    'rgb24',
    '-c:v',
    'rawvideo',
    '-f',
    'image2pipe',
    '-',
  ],
  { maxBuffer: 1 << 28, stdio: ['ignore', 'pipe', 'inherit'] },
)
if (status !== 0) throw new Error(`Can't read ${film}`)

const count = px.length / SIZE
/** How far two frames are apart, from 0 to 255. */
const apart = (a: number, b: number) => {
  let s = 0
  for (let i = 0; i < SIZE; i++) s += Math.abs(px[a * SIZE + i] - px[b * SIZE + i])
  return s / SIZE
}
const broken: number[] = []
// A broken frame is unlike both of its neighbours, while those two are alike.
for (let f = 1; f < count - 1; f++) {
  const jump = Math.min(apart(f, f - 1), apart(f, f + 1))
  if (jump > 2.5 && apart(f - 1, f + 1) < 0.45 * jump) broken.push(f)
}

console.log(
  broken.length
    ? `${count} frames, broken: ${broken.join(', ')}. Render the film again, with less going on at the same time.`
    : `${count} frames, none of them broken.`,
)
process.exit(broken.length ? 1 : 0)
