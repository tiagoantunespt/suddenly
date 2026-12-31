import { file } from '../lib/api'
import { font } from '../lib/fonts'
import { type Dressed, dice, over, seed } from './look'

/** The back of a book: what it is about, who made it, and a barcode that rings up nothing. */
export function Back({
  look,
  tagline,
  blurb,
  credits,
  id,
  picture,
}: {
  look: Dressed
  tagline: string
  blurb: string
  credits: string
  id: string
  picture?: string
}) {
  const roll = dice(seed(id)),
    bars = Array.from({ length: 46 }, () => 1 + Math.floor(roll() * 3)),
    color = over(look.spine)
  return (
    <div
      className="blurb"
      style={{ background: look.spine, color, '--box': look.accent, '--on': over(look.accent) } as object}
    >
      {picture && <i style={{ backgroundImage: `url(${file(picture, 's')})` }} />}
      <strong
        style={{
          fontFamily: font(look.font).css,
          fontWeight: font(look.font).weight,
          textTransform: font(look.font).caps ? 'uppercase' : undefined,
        }}
      >
        {tagline || look.title}
      </strong>
      {blurb && <p>{blurb}</p>}
      <footer>
        <small>{credits || look.author}</small>
        <svg viewBox="0 0 100 44">
          <rect width="100" height="44" fill="#fff" />
          {(() => {
            let x = 6
            return bars.map((w, i) => {
              const r = i % 2 ? null : <rect key={i} x={x} y="5" width={w * 0.92} height="27" fill="#14121a" />
              x += w * 0.92
              return r
            })
          })()}
          <text x="50" y="40" textAnchor="middle" fontSize="7" fontFamily="'Schibsted Grotesk Variable'" fill="#14121a">
            {String(seed(id)).padStart(10, '0')}
          </text>
        </svg>
      </footer>
    </div>
  )
}
