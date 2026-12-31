import { useCallback, useState } from 'react'

/** How wide something turned out to be, also when it appears later than the rest of the screen. */
export function useSpan<T extends HTMLElement>() {
  const [w, set] = useState(0)
  const el = useCallback((e: T | null) => {
    if (!e) return
    const o = new ResizeObserver(() => set(e.clientWidth))
    o.observe(e)
    set(e.clientWidth)
    return () => o.disconnect()
  }, [])
  return [el, w] as const
}
