import { cameFrom } from '../../../web/src/lib/pulse'

/** The app only runs on a Mac. An iPad says it is one, but a Mac has no touchscreen. */
const away =
  /Android|iPhone|iPad|iPod/i.test(navigator.userAgent) ||
  (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1)

/** The address for their Mac. It keeps the name of whoever sent them here, so a download there still counts for them. */
function address() {
  const from = cameFrom(),
    host = URL.canParse(from) ? new URL(from).hostname.replace(/^www\./, '') : from,
    name = /^[\w.-]+$/.test(host) && host !== location.hostname ? host : 'phone'
  return `${location.origin}/?utm_source=${name}`
}

/** On a phone, the download buttons send the address instead of a zip nobody can open there. Says whether it is one. */
export function phone(links: Iterable<HTMLAnchorElement>, notes: Iterable<HTMLElement>) {
  if (!away) return false
  const url = address()
  for (const a of links) {
    const words = a.querySelector('span:not(.away)') ?? a,
      say = (text: string) => {
        words.textContent = text
      }
    say('Send it to your Mac')
    a.href = url
    a.removeAttribute('download')
    a.addEventListener('click', async (e) => {
      e.preventDefault()
      if (navigator.share) {
        // Closing the list of apps again is an answer, too.
        const failed = await navigator.share({ title: 'Suddenly', url }).then(
          () => false,
          (x: Error) => x.name !== 'AbortError',
        )
        if (!failed) return
      }
      try {
        await navigator.clipboard.writeText(url)
        say('Link copied')
        setTimeout(() => say('Send it to your Mac'), 2500)
      } catch {
        say(`Open ${location.host} there`)
      }
    })
  }
  for (const p of notes) p.textContent = 'Suddenly runs on a Mac. Send yourself the link, and open it there.'
  return true
}
