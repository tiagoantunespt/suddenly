/** Tells the server that somebody is looking, so whoever runs it can see how many are. Nothing is kept in the browser. */
const EVERY = 20_000
let path = '',
  timer = 0,
  ready = false

const tell = (did: 'open' | 'still' | 'left' | 'download', at: string, from = '') => {
  let zone = ''
  try {
    zone = Intl.DateTimeFormat().resolvedOptions().timeZone ?? ''
  } catch {
    /* Some browsers won’t say. */
  }
  fetch('/api/public/pulse', {
    method: 'POST',
    keepalive: true,
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ did, path: at, from, zone }),
  }).catch(() => {})
}

/** The site they came from, never the page there. A name in the address (?utm_source=…) says more than that. */
export function cameFrom() {
  const named = new URLSearchParams(location.search).get('utm_source')
  if (named) return named.slice(0, 80)
  try {
    return new URL(document.referrer).origin
  } catch {
    return ''
  }
}

const wait = () => {
  clearInterval(timer)
  timer = path && !document.hidden ? window.setInterval(() => tell('still', path), EVERY) : 0
}

/** Somebody opened this. Without a path, they went somewhere that isn’t counted. */
export function look(to: string) {
  if (to === path) return
  const first = !ready
  if (!to && path) tell('left', path)
  path = to
  if (!ready) {
    ready = true
    // Another tab in front, a closed laptop: not here any more. Coming back isn’t a new visit.
    document.addEventListener('visibilitychange', () => {
      if (path) tell(document.hidden ? 'left' : 'still', path)
      wait()
    })
  }
  // Inside Suddenly the last page isn’t where they came from.
  if (path) tell('open', path, first ? cameFrom() : location.origin)
  wait()
}
export const downloaded = () => {
  if (path) tell('download', path)
}
