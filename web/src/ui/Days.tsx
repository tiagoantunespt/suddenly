import { useMemo, useState } from 'react'
import type { Numbers } from '../app/store'

const DAY = 864e5
const say = (d: string) =>
  new Date(`${d}T12:00:00Z`).toLocaleDateString('en', {
    weekday: 'short',
    day: 'numeric',
    month: 'short',
    timeZone: 'UTC',
  })

/** Readers day by day for a month: one bar a day, and the numbers themselves in a table for whoever prefers that. */
export function Days({ rows, what = 'readers' }: { rows: Numbers; what?: string }) {
  const days = useMemo(() => {
    const by = new Map<string, { readers: number; finished: number }>()
    for (const r of rows) {
      const d = by.get(r.day) ?? { readers: 0, finished: 0 }
      d.readers += r.readers
      d.finished += r.finished
      by.set(r.day, d)
    }
    return Array.from({ length: 30 }, (_, i) => {
      const day = new Date(Date.now() - (29 - i) * DAY).toISOString().slice(0, 10)
      return { day, ...(by.get(day) ?? { readers: 0, finished: 0 }) }
    })
  }, [rows])
  const [at, point] = useState<number | null>(null),
    most = Math.max(...days.map((d) => d.readers)),
    top =
      most <= 5
        ? 5
        : most <= 10
          ? 10
          : (() => {
              const p = 10 ** Math.floor(Math.log10(most))
              return [1, 2, 2.5, 5, 10].map((k) => k * p).find((v) => v >= most)!
            })()
  const W = 600,
    H = 170,
    base = H - 22,
    step = (W - 34) / 30,
    tall = (v: number) => (v / top) * (base - 12),
    d = at === null ? null : days[at]
  return (
    <figure className="days">
      <div className="plot" onPointerLeave={() => point(null)}>
        <svg viewBox={`0 0 ${W} ${H}`} role="img" aria-label={`${what} for each of the last 30 days`}>
          {[0, 0.5, 1].map((k) => (
            <g key={k}>
              <line
                x1="34"
                x2={W}
                y1={base - tall(top * k)}
                y2={base - tall(top * k)}
                stroke="#14121a"
                strokeOpacity={k ? 0.08 : 0.3}
                strokeWidth="1"
              />
              {(k !== 0.5 || top % 2 === 0) && (
                <text x="26" y={base - tall(top * k) + 4} textAnchor="end">
                  {top * k}
                </text>
              )}
            </g>
          ))}
          {days.map((d, i) => {
            const h = tall(d.readers),
              x = 34 + i * step + 2.5,
              w = step - 5
            return (
              h > 0 && (
                <path
                  key={d.day}
                  className={i === at ? 'at' : ''}
                  d={`M${x} ${base}V${base - h + Math.min(3, h)}q0 ${-Math.min(3, h)} 3 ${-Math.min(3, h)}h${w - 6}q3 0 3 ${Math.min(3, h)}V${base}z`}
                />
              )
            )
          })}
          {[0, 10, 20, 29].map((i) => (
            <text
              key={i}
              x={34 + (i + 0.5) * step}
              y={H - 4}
              textAnchor={i === 29 ? 'end' : 'middle'}
              dx={i === 29 ? step / 2 : 0}
            >
              {i === 29
                ? 'Today'
                : new Date(`${days[i].day}T12:00:00Z`).toLocaleDateString('en', {
                    day: 'numeric',
                    month: 'short',
                    timeZone: 'UTC',
                  })}
            </text>
          ))}
          {days.map((_, i) => (
            <rect
              key={i}
              x={34 + i * step}
              y="0"
              width={step}
              height={base}
              fill="transparent"
              onPointerEnter={() => point(i)}
              onPointerDown={() => point(i)}
            />
          ))}
        </svg>
        {d && (
          <div
            className="tip"
            style={{
              left: `${((34 + (at! + 0.5) * step) / W) * 100}%`,
              transform: `translateX(${at! < 5 ? -12 : at! > 24 ? -88 : -50}%)`,
            }}
          >
            <b>{say(d.day)}</b>
            <span>
              {d.readers} {d.readers === 1 ? what.replace(/s$/, '') : what}
            </span>
            {d.finished > 0 && <span>{d.finished} read to the end</span>}
          </div>
        )}
        {!most && <p className="quiet">Nobody has been here in the last 30 days. Send somebody the link.</p>}
      </div>
      {most > 0 && (
        <details>
          <summary>See the numbers</summary>
          <table>
            <thead>
              <tr>
                <th>Day</th>
                <th>{what[0].toUpperCase() + what.slice(1)}</th>
                <th>To the end</th>
              </tr>
            </thead>
            <tbody>
              {days
                .filter((d) => d.readers)
                .reverse()
                .map((d) => (
                  <tr key={d.day}>
                    <td>{say(d.day)}</td>
                    <td>{d.readers}</td>
                    <td>{d.finished}</td>
                  </tr>
                ))}
            </tbody>
          </table>
        </details>
      )}
    </figure>
  )
}
