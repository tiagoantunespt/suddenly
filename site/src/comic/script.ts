// A comic script as plain text, the way comics writers type them: ported from the app’s Script/Script.swift.
import type { Kind } from './shapes'

export type Line = { kind: Kind | 'sfx'; speaker: string; text: string }
/** What each row of the script is, so it can be colored while someone types. */
export type Mark = 'head' | 'caption' | 'sfx' | 'speaker' | 'plain'

const heading = (word: string, line: string) => {
  const m = line.match(
    new RegExp(`^${word}(?![\\p{L}])[ #.:\\-–—]*(\\d+|one|two|three|four|five|six|seven|eight|nine|ten)?`, 'iu'),
  )
  return m && m[1]
    ? line.slice(m[0].length).replace(/^[ .:\-–—)]+/, '')
    : m && !line.slice(word.length).trim()
      ? ''
      : null
}
const notSpeakers = new Set([
  'wide shot',
  'wide',
  'medium shot',
  'long shot',
  'close-up',
  'close up',
  'closeup',
  'close',
  'extreme close-up',
  'note',
  'notes',
  'inset',
  'background',
  'foreground',
  'int',
  'ext',
  'angle',
  'view',
  'setting',
  'scene',
  'time',
  'action',
  'description',
  'splash',
  'later',
  'art',
])

const cue = (line: string) => {
  const at = line.indexOf(':')
  if (at < 0) return null
  let name = line.slice(0, at).trim(),
    mode = ''
  const text = line
      .slice(at + 1)
      .trim()
      .replace(/^["“](.*)["”]$/, '$1'),
    open = name.indexOf('(')
  if (open >= 0 && name.endsWith(')')) {
    mode = name.slice(open + 1, -1).toLowerCase()
    name = name.slice(0, open).trim()
  }
  if (
    !name ||
    name.length > 32 ||
    !text ||
    !/\p{L}/u.test(name) ||
    /[.!?"“,;]/.test(name) ||
    notSpeakers.has(name.toLowerCase())
  )
    return null
  const words = name.split(/\s+/),
    shouted = name === name.toUpperCase()
  return (shouted && words.length <= 5) || (words.length === 1 && name[0] !== name[0].toLowerCase())
    ? { name, mode, text }
    : null
}

/** Guesses how a line is said from the way it is written. */
const guess = (t: string): Kind => {
  const letters = t.replace(/\P{L}/gu, '')
  if (t.startsWith('(') && t.endsWith(')')) return 'whisper'
  return t.endsWith('!!') ||
    (letters.length > 3 && letters === letters.toUpperCase() && letters !== letters.toLowerCase() && t.includes('!'))
    ? 'shout'
    : 'speech'
}

const said = (name: string, mode: string, text: string): Line => {
  const low = name.toLowerCase()
  if (['caption', 'cap', 'captions', 'narration', 'narrator', 'box'].includes(low))
    return { kind: 'caption', speaker: '', text }
  if (['sfx', 'fx', 'sound', 'sound effect', 'sound fx'].includes(low)) return { kind: 'sfx', speaker: '', text }
  const says = (...w: string[]) => w.some((x) => mode.includes(x))
  const kind = says('think', 'thought', 'to self', 'himself', 'herself')
    ? 'thought'
    : says('whisper', 'quiet', 'soft', 'sotto', 'breath', 'mutter')
      ? 'whisper'
      : says('shout', 'yell', 'scream', 'loud', 'holler')
        ? 'shout'
        : says('radio', 'phone', 'tv', 'robot', 'electr', 'computer', 'speaker', 'intercom', 'screen')
          ? 'radio'
          : guess(text)
  return { kind, speaker: name.toUpperCase(), text }
}

/** Reads one page: the lines of every panel, and what each row of the text is. */
export const read = (text: string): { panels: Line[][]; marks: { mark: Mark; colon: number }[] } => {
  const panels: Line[][] = [],
    marks: { mark: Mark; colon: number }[] = []
  for (const raw of text.split('\n')) {
    const line = raw.trim(),
      colon = raw.indexOf(':') + 1
    if (!line) {
      marks.push({ mark: 'plain', colon: 0 })
      continue
    }
    if (heading('page', line) !== null) {
      marks.push({ mark: 'head', colon: 0 })
      continue
    }
    if (heading('panel', line) !== null) {
      panels.push([])
      marks.push({ mark: 'head', colon })
      continue
    }
    const c = cue(line)
    if (!c) {
      marks.push({ mark: 'plain', colon: 0 })
      continue
    }
    if (!panels.length) panels.push([])
    const l = said(c.name, c.mode, c.text)
    panels[panels.length - 1].push(l)
    marks.push({ mark: l.kind === 'sfx' ? 'sfx' : l.kind === 'caption' ? 'caption' : 'speaker', colon })
  }
  return { panels, marks }
}
