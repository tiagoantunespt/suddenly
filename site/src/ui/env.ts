/** Whoever asks their Mac for less motion gets a page that stands still. */
export const quiet = matchMedia('(prefers-reduced-motion: reduce)')
/** A mouse or a trackpad, so there is something to point with. */
export const pointing = matchMedia('(hover: hover) and (pointer: fine)')

export const one = <T extends Element = HTMLElement>(s: string, root: ParentNode = document) =>
  root.querySelector<T>(s)!
export const all = <T extends Element = HTMLElement>(s: string, root: ParentNode = document) => [
  ...root.querySelectorAll<T>(s),
]

/** Fetches a picture now, even if it is still far away, and resolves when it can be shown. */
export const soon = (i: HTMLImageElement) => {
  i.loading = 'eager'
  return i.decode().catch(() => {})
}
/** Does that for all pictures inside, and resolves when they can be shown or after `limit` seconds, whichever comes first. */
export const pictures = (root: ParentNode, limit = 2.5) =>
  Promise.race([
    Promise.all(all<HTMLImageElement>('img', root).map(soon)),
    new Promise((go) => setTimeout(go, limit * 1000)),
  ])

/** Runs `go` whenever the size of `el` has changed, once per frame at most. */
export const sized = (el: Element, go: () => void) => {
  let w = 0
  new ResizeObserver(() => {
    cancelAnimationFrame(w)
    w = requestAnimationFrame(go)
  }).observe(el)
}

/** Runs `go` once, shortly before `el` comes into view. */
export const near = (el: Element, go: () => unknown, margin = 1400) => {
  const o = new IntersectionObserver(
    (e) => {
      if (e.some((x) => x.isIntersecting)) {
        o.disconnect()
        go()
      }
    },
    { rootMargin: `${margin}px 0px` },
  )
  o.observe(el)
}
