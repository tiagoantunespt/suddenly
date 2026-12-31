import { useEffect, useRef } from 'react'

/** Bored, until something happens. Then it watches it. */
export function Cat({
  awake,
  at,
  className = '',
}: {
  awake: boolean
  at?: { x: number; y: number }
  className?: string
}) {
  const el = useRef<HTMLDivElement>(null),
    look = (x: number, y: number) => {
      const b = el.current!.getBoundingClientRect(),
        k = b.width / 760
      el.current!.querySelectorAll<SVGGElement>('.pupil').forEach((g) => {
        const cx = b.x + +g.dataset.x! * k,
          cy = b.y + +g.dataset.y! * k,
          dx = x - cx,
          dy = y - cy,
          l = Math.hypot(dx, dy) || 1,
          r = Math.min(17, l / 6)
        g.style.transform = `translate(${(dx / l) * r}px, ${(dy / l) * r}px)`
      })
    }
  useEffect(() => {
    if (at) look(at.x, at.y)
  }, [at?.x, at?.y])
  useEffect(() => {
    if (!awake) return
    const f = (e: PointerEvent) => look(e.clientX, e.clientY)
    addEventListener('pointermove', f, { passive: true })
    return () => removeEventListener('pointermove', f)
  }, [awake])
  const eye = (x: number, y: number, r: number) => (
    <g className="eye" style={{ transformOrigin: `${x}px ${y}px` }}>
      <circle cx={x} cy={y} r={r} fill="#fff" stroke="#14121a" strokeWidth="6" />
      <g className="pupil" data-x={x} data-y={y}>
        <circle cx={x} cy={y} r={r * 0.42} fill="#14121a" />
        <circle cx={x - r * 0.13} cy={y - r * 0.15} r={r * 0.13} fill="#fff" />
      </g>
    </g>
  )
  return (
    <div ref={el} className={`cat ${awake ? 'awake' : ''} ${className}`} aria-hidden="true">
      <img src="/app/art/cat-sticker-760.webp" width="760" height="760" alt="" draggable={false} />
      <svg viewBox="0 0 760 760">
        {eye(265, 304, 45)}
        {eye(385, 308, 43)}
      </svg>
    </div>
  )
}
