// A page for so many panels, in rows of one to three, the way the app lays out a script nobody has laid out yet.
import { blank, layout, type Placed, type Tree } from '../comic/page'
import type { Box } from '../comic/shapes'

const rows: Record<number, number[]> = {
  1: [1],
  2: [1, 1],
  3: [1, 2],
  4: [1, 2, 1],
  5: [2, 1, 2],
  6: [2, 2, 2],
  7: [2, 3, 2],
  8: [2, 3, 3],
  9: [3, 3, 3],
}
/** `n` equal parts, one cut at a time. */
const parts = (across: boolean, each: (() => Tree)[]): Tree =>
  each.length === 1
    ? each[0]()
    : {
        cut: { across, start: 1 / each.length, end: 1 / each.length },
        a: each[0](),
        b: parts(across, each.slice(1)),
        open: 1,
      }

export const page = (panels: number, frame: Box, gutter: number): Placed[] => {
  const n = Math.min(9, Math.max(1, panels))
  return layout(
    parts(
      true,
      rows[n].map(
        (r) => () =>
          parts(
            false,
            Array.from({ length: r }, () => () => ({ panel: blank() })),
          ),
      ),
    ),
    frame,
    gutter,
  )
}
