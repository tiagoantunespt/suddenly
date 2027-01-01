// What is on the covers of the blog's articles: the app's own actors and places, put together with a few shapes around them.
// Everything is drawn on a page of 477 × 738 points, twice as large. The top third stays calm, since the app puts the title there.
import { readFileSync } from 'node:fs'
import path from 'node:path'

export const W = 954,
  H = 1476
const INK = '#14121a'

/** `pieces` is where `artwork pieces` left the actors and the places, `toys` where toys.sh left its photos. */
export const scenes = (pieces, toys, ratio) => {
  const file = (folder, name) =>
    `data:image/${name.endsWith('.jpg') ? 'jpeg' : 'png'};base64,${readFileSync(path.join(folder, name)).toString('base64')}`
  const place = (name, more = '') =>
    `<image href="${file(pieces, `${name}.png`)}" width="${W}" height="${H}" preserveAspectRatio="xMidYMid slice" ${more}/>`
  /** Somebody, with their feet (or the edge that cuts them off) at y. */
  const actor = (name, x, y, h, { flip = false, turn = 0, shadow = true } = {}) => {
    const w = h * ratio(name)
    return `${shadow ? `<ellipse cx="${x}" cy="${y - h * 0.008}" rx="${w * 0.42}" ry="${h * 0.02}" fill="${INK}" opacity=".22"/>` : ''}<g transform="translate(${x} ${y}) rotate(${turn}) scale(${flip ? -1 : 1} 1)"><image href="${file(pieces, `${name}.png`)}" x="${-w / 2}" y="${-h}" width="${w}" height="${h}"/></g>`
  }
  const shape = (d, fill, more = '') =>
    `<path d="${d}" fill="${fill}" stroke="${INK}" stroke-width="8" stroke-linejoin="round" stroke-linecap="round" ${more}/>`
  const box = (x, y, w, h, fill, more = '') => shape(`M${x} ${y}h${w}v${h}h${-w}z`, fill, more)
  const flat = (fill) => `<rect width="${W}" height="${H}" fill="${fill}"/>`
  const rays = (x, y, n, fill, from = 0) => {
    let d = ''
    for (let i = 0; i < n; i++) {
      const a = ((i + from) / n) * Math.PI * 2,
        b = a + Math.PI / n
      d += `M${x} ${y}L${x + Math.cos(a) * 2400} ${y + Math.sin(a) * 2400}L${x + Math.cos(b) * 2400} ${y + Math.sin(b) * 2400}z`
    }
    return `<path d="${d}" fill="${fill}"/>`
  }
  /** Printed dots that grow towards y = to. */
  const dots = (fill, from, to, { most = 11, pitch = 26, x0 = 0, x1 = W } = {}) => {
    let d = ''
    const rows = Math.abs(to - from) / (pitch / 2)
    for (let j = 0; j <= rows; j++) {
      const y = from + Math.sign(to - from) * j * (pitch / 2),
        r = most * (j / rows)
      if (r < 1) continue
      for (let x = x0 + (j % 2 ? pitch / 2 : 0); x <= x1 + pitch; x += pitch)
        d += `M${(x - r).toFixed(1)} ${y.toFixed(1)}a${r.toFixed(1)} ${r.toFixed(1)} 0 1 0 ${(r * 2).toFixed(1)} 0a${r.toFixed(1)} ${r.toFixed(1)} 0 1 0 ${(-r * 2).toFixed(1)} 0z`
    }
    return `<path d="${d}" fill="${fill}"/>`
  }
  const rows = (x, y, w, n, gap, color, wide = 9) =>
    Array.from(
      { length: n },
      (_, i) =>
        `<path d="M${x} ${y + i * gap}h${w * [1, 0.94, 0.98, 0.9, 1, 0.62][i % 6]}" stroke="${color}" stroke-width="${wide}" stroke-linecap="round"/>`,
    ).join('')
  /** A sheet of paper with a page of something on it, blown about. */
  const sheet = (x, y, w, turn, inside = '') =>
    `<g transform="translate(${x} ${y}) rotate(${turn})">${box(-w / 2, -w * 0.7, w, w * 1.4, '#fff')}${inside || rows(-w * 0.34, -w * 0.46, w * 0.68, 8, w * 0.13, '#a9b0c9', w * 0.035)}</g>`

  return {
    // A reader, and the page where a picture should have been. The dashes are the blue pencil that never prints.
    'illustrate-a-book-without-drawing': {
      title: 'The Book With No Pictures',
      letters: { color: '#ee3524' },
      svg: [
        flat('#f6c445'),
        dots('#f09a2c', 300, H, { most: 15, pitch: 34 }),
        actor('girl-surprised', 477, 1330, 860, { shadow: false }),
        // The book stands in front of her, open towards us.
        shape('M62 1052Q270 972 477 1052Q684 972 892 1052V1452Q684 1378 477 1452Q270 1378 62 1452z', '#c8402f'),
        shape('M92 1030Q280 952 477 1032V1418Q280 1342 92 1416z', '#fffdf4'),
        shape('M862 1030Q674 952 477 1032V1418Q674 1342 862 1416z', '#fffdf4'),
        `<g transform="rotate(-2 280 1180)">${rows(150, 1068, 262, 9, 34, '#9a9488', 10)}</g>`,
        `<path d="M548 1056Q680 1010 796 1052V1318Q680 1276 548 1322z" fill="#e7f5fb" stroke="#4aa8dd" stroke-width="7" stroke-dasharray="22 16" stroke-linejoin="round"/>`,
        `<path d="M548 1056L796 1318M796 1052L548 1322" stroke="#4aa8dd" stroke-width="5" stroke-dasharray="14 14" opacity=".65"/>`,
      ],
    },
    // Books by how thick they are, and a ruler to prove it.
    'kdp-cover-size': {
      title: 'Mind the Spine',
      letters: { top: 0.1, size: 0.92 },
      svg: [
        flat('#1f2f66'),
        dots('#16224d', H, 380, { most: 14, pitch: 34 }),
        actor('cat-thinking', 640, 792, 410),
        (() => {
          const books = [
            [64, 420, '#ee5a3c'],
            [40, 470, '#ffd62e'],
            [96, 440, '#2fb5a8'],
            [54, 500, '#f7f2e4'],
            [212, 540, '#e5247f'],
            [78, 540, '#ffd62e'],
            [46, 430, '#7a5bd0'],
            [120, 470, '#f7892b'],
            [60, 410, '#7fd0ef'],
            [70, 450, '#3daf4a'],
          ]
          let x = 36,
            out = ''
          for (const [w, h, c] of books) {
            out += box(x, 1330 - h, w, h, c)
            out += `<path d="M${x + 8} ${1330 - h + 54}h${w - 16}M${x + 8} ${1330 - h + 74}h${w - 16}M${x + 8} 1268h${w - 16}" stroke="${INK}" stroke-width="5" opacity=".55"/>`
            if (w > 90)
              out += `<rect x="${x + w / 2 - w * 0.17}" y="${1330 - h + 120}" width="${w * 0.34}" height="${h - 250}" fill="#fff" opacity=".85"/>`
            x += w + 5
          }
          return out
        })(),
        box(-20, 1330, W + 40, 44, '#c98a4b'),
        (() => {
          let out = box(-20, 1386, W + 40, 110, '#fff3c4')
          for (let i = 0; i < 60; i++)
            out += `<path d="M${10 + i * 16.4} 1390v${i % 8 === 0 ? 62 : i % 4 === 0 ? 42 : 24}" stroke="${INK}" stroke-width="${i % 8 === 0 ? 7 : 4}"/>`
          return out
        })(),
      ],
    },
    // A book that opens into somewhere else.
    'make-a-picture-book': {
      title: 'Once Upon a Page',
      style: 'friendly',
      svg: [
        `<defs><linearGradient id="dusk" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1d1f63"/><stop offset=".62" stop-color="#5a46b8"/><stop offset="1" stop-color="#e07fb4"/></linearGradient></defs><rect width="${W}" height="${H}" fill="url(#dusk)"/>`,
        ...[
          [96, 420, 9],
          [236, 520, 6],
          [180, 90, 6],
          [420, 70, 5],
          [640, 110, 8],
          [872, 60, 6],
          [90, 690, 6],
          [540, 440, 6],
          [300, 430, 7],
          [900, 420, 7],
          [70, 250, 5],
          [905, 690, 8],
          [690, 430, 5],
        ].map(
          ([x, y, r]) =>
            `<path d="M${x} ${y - r * 2}Q${x + r * 0.3} ${y - r * 0.3} ${x + r * 2} ${y}Q${x + r * 0.3} ${y + r * 0.3} ${x} ${y + r * 2}Q${x - r * 0.3} ${y + r * 0.3} ${x - r * 2} ${y}Q${x - r * 0.3} ${y - r * 0.3} ${x} ${y - r * 2}z" fill="#fff6cf"/>`,
        ),
        shape('M792 486A104 104 0 1 0 850 664A84 84 0 1 1 792 486z', '#ffe27a'),
        // The castle and the trees stand up out of the page.
        shape('M300 1180V800H640V1180z', '#f4a7c0'),
        shape('M262 1180V700H372V1180zM568 1180V700H678V1180z', '#f9c6d5'),
        shape('M236 706L317 540L398 706zM542 706L623 540L704 706z', '#ee3524'),
        shape('M408 1180V640H532V1180z', '#fbdbe5'),
        shape('M376 648L470 452L564 648z', '#7a5bd0'),
        shape('M470 452V392L540 414L470 436', '#ffd62e'),
        shape('M418 1180V1010Q418 950 470 950Q522 950 522 1010V1180z', '#5b3478'),
        shape(
          'M442 760Q442 724 470 724Q498 724 498 760V800H442zM300 800Q300 772 317 772Q334 772 334 800V836H300zM606 800Q606 772 623 772Q640 772 640 800V836H606z',
          '#ffd62e',
        ),
        shape('M214 1180V1090h22v90z', '#9a6237'),
        shape('M225 900Q292 968 284 1046Q276 1110 225 1110Q174 1110 166 1046Q158 968 225 900z', '#3daf4a'),
        shape('M716 1180V1100h22v80z', '#9a6237'),
        shape('M727 930Q786 990 780 1060Q772 1118 727 1118Q682 1118 674 1060Q668 990 727 930z', '#2f9a4c'),
        // The book itself, lying open.
        shape('M34 1242Q258 1120 477 1196Q696 1120 920 1242V1300Q696 1186 477 1262Q258 1186 34 1300z', '#c8402f'),
        shape('M54 1220Q268 1104 477 1182Q686 1104 900 1220V1268Q686 1156 477 1232Q268 1156 54 1268z', '#fffdf4'),
        `<path d="M477 1184V1230" stroke="${INK}" stroke-width="6"/>`,
        actor('girl-happy', 196, 1236, 400),
        actor('cat-happy', 800, 1242, 268),
        dots('#c65a98', H, 1330, { most: 9, pitch: 28 }),
      ],
    },
    // One photo, and what the app made of it: the cut runs across the middle.
    'photos-into-a-comic-book': { title: 'Wish You Were Inked', split: path.join(toys, 'beach.jpg') },
    'personalized-comic-book-gift': {
      title: 'Dad: Origin Story',
      svg: [
        flat('#3b2a86'),
        rays(477, 900, 22, '#4d39a8'),
        dots('#2a1c66', H, 700, { most: 15, pitch: 34 }),
        `<circle cx="477" cy="860" r="330" fill="#ffd62e" stroke="${INK}" stroke-width="8"/>`,
        dots('#f9a825', 1180, 640, { most: 9, pitch: 24, x0: 210, x1: 720 }).replace(
          '<path',
          '<path clip-path="url(#sun)"',
        ),
        '<defs><clipPath id="sun"><circle cx="477" cy="860" r="325"/></clipPath></defs>',
        actor('hero-happy', 477, 1376, 900),
        actor('boy-happy', 176, 1426, 500),
        actor('dog-happy', 790, 1430, 370, { flip: true }),
      ],
    },
    'print-a-comic-at-home': {
      title: 'Fold Here',
      letters: { color: '#ffffff' },
      svg: [
        flat('#f7892b'),
        dots('#e0641c', H, 420, { most: 16, pitch: 36 }),
        actor('grandpa-happy', 268, 1330, 820),
        // A sheet half folded into a little book, with the line to fold it on.
        shape('M420 1010L690 900L922 1016L922 1400L690 1300L420 1400z', '#fff'),
        shape('M690 900L922 1016V1400L690 1300z', '#e9edf7'),
        `<path d="M690 912V1296" stroke="#ee3524" stroke-width="9" stroke-dasharray="26 18"/>`,
        `<g transform="matrix(1 -.407 0 1 448 1036)">${box(0, 0, 104, 130, '#8fdcf7')}${box(118, 0, 100, 130, '#ffd62e')}${box(0, 146, 218, 130, '#f7a8c4')}</g>`,
        `<g transform="matrix(1 .5 0 1 714 956)">${box(0, 0, 182, 130, '#bfe8a8')}${box(0, 146, 84, 130, '#ffd62e')}${box(98, 146, 84, 130, '#8fdcf7')}</g>`,
      ],
    },
    'comic-strip-school-project': {
      title: 'Due Tomorrow',
      svg: [
        place('bedroom-tall-night'),
        `<rect width="${W}" height="${H}" fill="#2a1c66" opacity=".22"/>`,
        actor('boy-surprised', 500, 1500, 1020, { shadow: false }),
        // What there is of it so far.
        `<g transform="translate(190 1262) rotate(-8)">${box(-176, -150, 352, 300, '#fff')}<circle cx="-90" cy="-72" r="34" fill="#ffd62e" stroke="${INK}" stroke-width="7"/><path d="M-90 -128v-10M-90 -16v10M-146 -72h-10M-34 -72h10M-130 -112l-8 -8M-50 -32l8 8M-130 -32l-8 8M-50 -112l8 -8" stroke="${INK}" stroke-width="7" stroke-linecap="round"/><path d="M60 110Q62 30 64 -20" fill="none" stroke="#2c8c3a" stroke-width="11" stroke-linecap="round"/><path d="M62 40Q120 30 132 -26Q72 -22 62 40zM64 6Q16 -6 6 -56Q58 -50 64 6z" fill="#3daf4a" stroke="${INK}" stroke-width="7" stroke-linejoin="round"/><path d="M-140 60H-20M-140 96H-50" stroke="#a9b0c9" stroke-width="10" stroke-linecap="round"/></g>`,
        `<g transform="translate(806 1336) rotate(9)">${box(-120, -92, 240, 184, '#ffd62e')}<path d="M-26 -30Q-26 -62 4 -62Q36 -62 36 -32Q36 -8 6 2V20" fill="none" stroke="${INK}" stroke-width="17" stroke-linecap="round"/><circle cx="6" cy="54" r="12" fill="${INK}"/></g>`,
      ],
    },
    'social-story-with-photos': {
      title: 'The First Day',
      style: 'friendly',
      svg: [place('classroom-tall'), actor('girl-calm', 290, 1370, 620), actor('woman-happy', 650, 1380, 860)],
    },
    'comic-script-format': { title: 'Page One, Panel One', style: 'typed', photo: 'night', look: 'noir' },
    'speech-bubble-placement': {
      title: 'Who Said That?',
      svg: [
        place('street-tall'),
        actor('cat-surprised', 210, 1390, 440),
        actor('robot-surprised', 690, 1400, 720),
        actor('dog-thinking', 440, 1420, 330),
      ],
      say: [
        { kind: 'speech', text: 'Not me.', x: 0.17, y: 0.57, size: 2.1, tail: { x: 0.19, y: 0.715 } },
        { kind: 'radio', text: 'Nor me.', x: 0.43, y: 0.435, size: 2.1, tail: { x: 0.585, y: 0.63 } },
        { kind: 'thought', text: 'Me.', x: 0.48, y: 0.655, size: 1.9, tail: { x: 0.45, y: 0.765 } },
      ],
    },
    // Pages inside pages, turning as they get smaller.
    'comic-book-page-size': {
      title: 'The Incredible Shrinking Page',
      svg: [
        flat('#e5247f'),
        rays(477, 940, 26, '#c4155f'),
        ...Array.from({ length: 11 }, (_, i) => {
          const k = 0.8 ** i,
            w = 1240 * k,
            h = 1500 * k
          return `<g transform="translate(477 940) rotate(${-24 + i * 11})">${box(-w / 2, -h / 2, w, h, ['#fff', '#ffd62e', '#fff', '#7fd0ef'][i % 4], `style="stroke-width:${Math.max(3, 8 * k ** 0.5)}"`)}</g>`
        }),
        actor('man-surprised', 477, 1330, 620, { turn: -7, shadow: false }),
      ],
    },
    'make-a-comic-with-claude-or-chatgpt': {
      title: 'The Robot’s First Draft',
      svg: [
        place('home-tall-night'),
        ...[
          [150, 620, 130, -20],
          [330, 520, 100, 14],
          [820, 560, 120, 22],
          [690, 470, 84, -12],
        ].map(([x, y, w, t]) => sheet(x, y, w, t)),
        actor('robot-thinking', 520, 1400, 880),
        ...[
          [150, 1290, 170, 12],
          [860, 1330, 170, -16],
          [300, 1400, 150, -8],
        ].map(([x, y, w, t]) => sheet(x, y, w, t)),
      ],
    },
    'comic-life-alternative': {
      title: 'A Fair Fight',
      svg: [
        flat('#17a9e1'),
        `<path d="M0 0H640L314 ${H}H0z" fill="#ee3524"/>`,
        rays(477, 900, 24, '#0006').replace('<path', '<path opacity=".28"'),
        `<path d="M640 -10L314 ${H + 10}" stroke="#fff" stroke-width="26"/><path d="M653 -10L327 ${H + 10}M627 -10L301 ${H + 10}" stroke="${INK}" stroke-width="7"/>`,
        actor('cat-shouting', 224, 1330, 560),
        actor('robot-shouting', 712, 1336, 760, { flip: true }),
        // The ropes of a ring.
        ...[1180, 1262, 1344].map(
          (y) =>
            `<path d="M-20 ${y}Q477 ${y + 40} 974 ${y}" fill="none" stroke="${INK}" stroke-width="30"/><path d="M-20 ${y}Q477 ${y + 40} 974 ${y}" fill="none" stroke="#fff" stroke-width="15"/>`,
        ),
      ],
      say: [{ kind: 'effect', text: 'VS', x: 0.45, y: 0.47, size: 0.85 }],
    },
  }
}
