import { motion, useReducedMotion } from 'motion/react'
import { type KeyboardEvent, useState } from 'react'
import { useSpan } from './span'

/** Round numbers for the side of a chart, three or four of them. */
export function ticks(most: number, whole: boolean) {
  const rough = Math.max(most, whole ? 3 : 0.01) / 3.2,
    p = 10 ** Math.floor(Math.log10(rough)),
    step = Math.max(
      whole ? 1 : 0,
      [1, 2, 2.5, 5, 10].map((k) => k * p).find((s) => s >= rough && (!whole || Number.isInteger(s)))!,
    )
  return Array.from({ length: Math.ceil(most / step - 1e-9) + 1 }, (_, i) => +(i * step).toFixed(6)).concat(
    most ? [] : [step],
  )
}

/** How something went, with the time before it in gray. The last point is still being counted, so its line is dotted. */
export function Trend({
  each,
  was,
  start,
  step,
  name,
  say,
}: {
  each: number[]
  was: number[]
  start: string
  step: number
  name: string
  say: (n: number, short?: boolean) => string
}) {
  const [box, wide] = useSpan<HTMLDivElement>(),
    [at, point] = useState<number | null>(null),
    still = useReducedMotion()
  const n = each.length,
    hours = step < 86400,
    H = 250,
    L = 46,
    R = 10,
    T = 12,
    B = H - 28,
    W = Math.max(wide, 280)
  const lines = ticks(Math.max(...each, ...was), say(0.5) === say(0)),
    top = lines.at(-1)!
  const x = (i: number) => L + (i / (n - 1)) * (W - L - R),
    y = (v: number) => B - (v / top) * (B - T),
    path = (v: number[]) => v.map((k, i) => `${i ? 'L' : 'M'}${x(i).toFixed(1)} ${y(k).toFixed(1)}`).join('')
  const date = (i: number, back = 0) => new Date(+new Date(start) + (i - back * n) * step * 1000)
  const label = (i: number, back = 0, long = false) =>
    hours
      ? date(i, back).toLocaleString('en', {
          weekday: long ? 'short' : undefined,
          hour: '2-digit',
          minute: '2-digit',
          hourCycle: 'h23',
        })
      : date(i, back).toLocaleDateString('en', {
          weekday: long ? 'short' : undefined,
          day: 'numeric',
          month: 'short',
          timeZone: 'UTC',
        })
  const every = Math.ceil(n / Math.max(2, Math.min(8, Math.floor(W / 110)))),
    marks = Array.from({ length: n }, (_, i) => i).filter((i) => (n - 1 - i) % every === 0 && x(i) > L + 14)
  const keys = (e: KeyboardEvent) => {
    const d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0
    if (d) {
      e.preventDefault()
      point(Math.max(0, Math.min(n - 1, (at ?? n - 1 - d) + d)))
    }
    if (e.key === 'Escape') point(null)
  }
  const go = { duration: still ? 0 : 0.45, ease: [0.16, 1, 0.3, 1] as const }
  const sofar = each.slice(0, -1),
    tail = `M${x(n - 2).toFixed(1)} ${y(each[n - 2]).toFixed(1)}L${x(n - 1).toFixed(1)} ${y(each[n - 1]).toFixed(1)}`,
    area = `${path(sofar)}L${x(n - 2).toFixed(1)} ${B}L${x(0).toFixed(1)} ${B}Z`
  return (
    <figure className="trend">
      <div
        className="plot"
        ref={box}
        tabIndex={0}
        role="group"
        aria-label={`${name}, a chart. Left and right arrows go through it.`}
        onKeyDown={keys}
        onBlur={() => point(null)}
        onPointerLeave={() => point(null)}
        onPointerMove={(e) => {
          const r = e.currentTarget.getBoundingClientRect()
          point(Math.max(0, Math.min(n - 1, Math.round(((e.clientX - r.x - L) / (W - L - R)) * (n - 1)))))
        }}
      >
        {wide > 0 && (
          <svg width={W} height={H} key={`${n} ${W}`} aria-hidden="true">
            {lines.map((v) => (
              <g key={v}>
                <line x1={L} x2={W - R} y1={y(v)} y2={y(v)} className={v ? 'grid' : 'base'} />
                <text x={L - 10} y={y(v) + 4} textAnchor="end">
                  {say(v, true)}
                </text>
              </g>
            ))}
            {marks.map((i) => (
              <text key={i} x={x(i)} y={H - 6} textAnchor={i === n - 1 ? 'end' : 'middle'}>
                {i === n - 1 ? (hours ? 'Now' : 'Today') : label(i)}
              </text>
            ))}
            <motion.path className="was" initial={false} animate={{ d: path(was) }} transition={go} />
            <motion.path className="area" initial={false} animate={{ d: area }} transition={go} />
            <motion.path className="is" initial={false} animate={{ d: path(sofar) }} transition={go} />
            <motion.path className="is yet" initial={false} animate={{ d: tail }} transition={go} />
            {at !== null && (
              <g className="cross">
                <line x1={x(at)} x2={x(at)} y1={T - 6} y2={B} />
                <circle cx={x(at)} cy={y(was[at])} r="4" className="then" />
                <circle cx={x(at)} cy={y(each[at])} r="5" />
              </g>
            )}
          </svg>
        )}
        {at !== null && wide > 0 && (
          <div
            className="tip"
            role="status"
            style={{ left: x(at), translate: `${x(at) > W * 0.62 ? 'calc(-100% - 14px)' : '14px'} 0` }}
          >
            <p>
              <i />
              {label(at, 0, true)}
              <b>{say(each[at])}</b>
            </p>
            <p>
              <i className="then" />
              {label(at, 1, true)}
              <b>{say(was[at])}</b>
            </p>
          </div>
        )}
      </div>
      <figcaption>
        <span>
          <i />
          This time
        </span>
        <span>
          <i className="then" />
          {hours ? 'The day before' : `The ${n} days before`}
        </span>
        <details>
          <summary>See the numbers</summary>
          <div className="scroll">
            <table>
              <thead>
                <tr>
                  <th>{hours ? 'Hour' : 'Day'}</th>
                  <th>{name}</th>
                  <th>Before that</th>
                </tr>
              </thead>
              <tbody>
                {each
                  .map((v, i) => (
                    <tr key={i}>
                      <td>{label(i, 0, true)}</td>
                      <td>{say(v)}</td>
                      <td>{say(was[i])}</td>
                    </tr>
                  ))
                  .reverse()}
              </tbody>
            </table>
          </div>
        </details>
      </figcaption>
    </figure>
  )
}
