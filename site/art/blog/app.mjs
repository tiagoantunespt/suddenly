// The app, asked to do things the way agents ask it. It has a home of its own here: nobody's comics are touched, and nothing opens.
import { execFile } from 'node:child_process'
import { mkdirSync, rmSync } from 'node:fs'
import path from 'node:path'
import { promisify } from 'node:util'

export const repo = path.resolve(import.meta.dirname, '../../..')
const helper = process.env.SUDDENLY_HELPER ?? path.join(repo, 'build/debug/Suddenly.app/Contents/Helpers/suddenly')

/** `out` is where its comics and their pictures go. */
export const app = (out) => {
  const env = { ...process.env, SUDDENLY_HOME: path.join(out, 'home'), SUDDENLY_COMICS: path.join(out, 'comics') }
  for (const d of ['home', 'comics']) mkdirSync(path.join(out, d), { recursive: true })
  const tool = async (name, args) => {
    const run = promisify(execFile)(helper, ['agent', name, '-'], { env, maxBuffer: 1 << 26 })
    run.child.stdin.end(JSON.stringify(args))
    return (await run).stdout
  }
  return {
    tool,
    /** A new comic in place of the one with the same name. Returns where it is. */
    make: async (args) => {
      const comic = path.join(out, 'comics', `${args.title.replaceAll(/[:/]/g, '-')}.suddenly`)
      rmSync(comic, { recursive: true, force: true })
      const said = await tool('make_comic', { folder: path.join(out, 'comics'), open: false, ...args })
      return said.match(/^(\/.*\.suddenly)$/m)?.[1] ?? comic
    },
    save: async (comic, page, to, more = {}) => {
      mkdirSync(path.dirname(to), { recursive: true })
      rmSync(to, { force: true })
      await tool('export_comic', { comic, format: 'png', page, to, ...more })
    },
  }
}

/** Does all the jobs, `n` at a time. */
export const together = (n, jobs) =>
  Promise.all(
    Array.from({ length: n }, async () => {
      for (let j; (j = jobs.shift()); ) await j()
    }),
  )
