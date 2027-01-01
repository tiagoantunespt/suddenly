// The comics inside the blog's articles: scripts for the app to lay out, letter and cast, and a few drawings it has no actors for.
const INK = '#14121a'
const svg = (w, h, inside) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}">${inside}</svg>`
const line = (d, fill = 'none', width = 5) =>
  `<path d="${d}" fill="${fill}" stroke="${INK}" stroke-width="${width}" stroke-linejoin="round" stroke-linecap="round"/>`

/** A leaf with its stalk at the lower left and its tip at the upper right, `s` times as large as usual. */
const leaf = (x, y, s, turn = 0) =>
  `<g transform="translate(${x} ${y}) rotate(${turn}) scale(${s})">${line('M-92 66C-96 -6 -40 -78 96 -84C98 24 34 92 -48 78C-64 76 -80 72 -92 66z', '#3fb24c', 5 / s)}${line('M-128 104C-84 58 -20 2 70 -62M-64 50C-70 26 -68 6 -60 -14M-64 50C-40 62 -10 62 18 54M-22 14C-24 -14 -18 -34 -6 -50M-22 14C2 24 30 20 52 8', 'none', 4.5 / s)}</g>`
const sun = (x, y, r) => {
  let rays = ''
  for (let i = 0; i < 12; i++) {
    const a = (i / 12) * Math.PI * 2
    rays += `M${x + Math.cos(a) * r * 1.3} ${y + Math.sin(a) * r * 1.3}L${x + Math.cos(a) * r * 1.72} ${y + Math.sin(a) * r * 1.72}`
  }
  return `${line(rays, 'none', 7)}<circle cx="${x}" cy="${y}" r="${r}" fill="#ffd62e" stroke="${INK}" stroke-width="5"/>`
}
/** A bubble of gas with its name on it, or a drop of water. */
const gas = (x, y, r, name, fill) =>
  `<circle cx="${x}" cy="${y}" r="${r}" fill="${fill}" stroke="${INK}" stroke-width="4"/><text x="${x}" y="${y + r * 0.3}" font-family="Arial Rounded MT Bold, Arial" font-weight="700" font-size="${r * 0.82}" text-anchor="middle" fill="${INK}">${name}</text>`
const drop = (x, y, s) =>
  line(
    `M${x} ${y - 18 * s}C${x + 4 * s} ${y - 8 * s} ${x + 13 * s} ${y} ${x + 13 * s} ${y + 8 * s}A${13 * s} ${13 * s} 0 0 1 ${x - 13 * s} ${y + 8 * s}C${x - 13 * s} ${y} ${x - 4 * s} ${y - 8 * s} ${x} ${y - 18 * s}z`,
    '#58bdf0',
    4,
  )
const arrow = (x1, y1, x2, y2, color, k = 1) => {
  const a = Math.atan2(y2 - y1, x2 - x1),
    [c, s] = [Math.cos(a), Math.sin(a)],
    p = (u, v) => `${(x2 + (u * c - v * s) * k).toFixed(1)} ${(y2 + (u * s + v * c) * k).toFixed(1)}`
  return `<path d="M${x1} ${y1}L${p(-16, 0)}" stroke="${INK}" stroke-width="${17 * k}" stroke-linecap="round"/><path d="M${p(0, 0)}L${p(-26, 18)}L${p(-26, -18)}z" fill="${color}" stroke="${INK}" stroke-width="${5 * k}" stroke-linejoin="round"/><path d="M${x1} ${y1}L${p(-20, 0)}" stroke="${color}" stroke-width="${9 * k}" stroke-linecap="round"/>`
}

export const comics = {
  dad: {
    title: 'Dad: Origin Story',
    look: 'original',
    characters: [
      { name: 'DAD', role: 'a superhero' },
      { name: 'LEO', role: 'a boy' },
      { name: 'BISCUIT', role: 'a dog' },
    ],
    script: `PAGE 1
PANEL 1: Night on the rooftops. Dad looks out over the city in his cape.
CAPTION: They say he once carried all the shopping in one trip.
PANEL 2: The kitchen. Dad has just opened a jar.
DAD: Stand back.
SFX: POP!
PANEL 3: The living room. Leo is playing. Dad's voice comes from far away.
DAD (off-panel, shouting): Who left the hall light on?
LEO: How does he *know?*
PANEL 4: The park. Leo and Biscuit look up at Dad.
LEO: Dad, where do your powers come from?
DAD: Coffee.
PANEL 5: The living room at night. Leo and Dad.
LEO: Happy birthday, Dad.
DAD: Who told you my secret?`,
    layout: { rows: [[1], [1, 1], [1, 1]], heights: [1.15, 1, 1] },
    cast: [
      { panels: [1], who: ['DAD'], place: 'rooftops', shot: 'medium', night: true },
      { panels: [2], who: ['DAD'], place: 'kitchen', shot: 'medium' },
      { panels: [3], who: ['LEO'], place: 'home', shot: 'medium' },
      { panels: [4], who: ['LEO', 'BISCUIT', 'DAD'], place: 'park', shot: 'full' },
      { panels: [5], who: ['LEO', 'DAD'], place: 'home', shot: 'medium', night: true },
    ],
    moves: [
      { says: 'Who left', x: 0.665, y: 0.437, size: 0.94 },
      { says: 'How does', x: 0.885, y: 0.5 },
      { says: 'Who told', x: 0.87, y: 0.935 },
    ],
  },

  tree: {
    title: 'What Does a Tree Eat?',
    look: 'original',
    characters: [
      { name: 'MIA', role: 'a girl' },
      { name: 'BOLT', role: 'a robot' },
    ],
    script: `PAGE 1
PANEL 1: The park. Mia and Bolt under a tree.
MIA: I’m hungry. What does a tree eat?
BOLT: Light.
PANEL 2: Close on Mia.
MIA: It has no mouth!
PANEL 3: A leaf in the sun. Light and carbon dioxide go in.
CAPTION: Its leaves catch sunlight, and carbon dioxide from the air.
PANEL 4: The roots in the soil drink water.
CAPTION: Its roots bring up water.
PANEL 5: Inside the leaf. Sugar comes out on one side, oxygen on the other.
CAPTION: With the energy of the light, the leaf turns them into sugar. That is its food.
PANEL 6: Mia and Bolt again.
MIA: And the oxygen?
BOLT: Left over. You’re breathing it.
MIA (shouting): I’m breathing *leftovers?*`,
    layout: {
      rows: [
        [3, 2],
        [1, 1],
        [1, 1],
      ],
    },
    cast: [
      { panels: [1], who: ['MIA', 'BOLT'], place: 'park', shot: 'medium' },
      { panels: [2], who: ['MIA'], shot: 'close', tone: 'Funny' },
      { panels: [6], who: ['MIA', 'BOLT'], place: 'park', shot: 'medium' },
    ],
    drawn: {
      3: (w, h) =>
        svg(
          w,
          h,
          `<rect width="${w}" height="${h}" fill="#bfe9fb"/>${sun(w * 0.15, h * 0.47, 25)}${leaf(w * 0.52, h * 0.71, 0.6)}${arrow(w * 0.27, h * 0.55, w * 0.41, h * 0.64, '#ffd62e', 0.72)}${gas(w * 0.86, h * 0.64, 23, 'CO₂', '#fff')}${arrow(w * 0.75, h * 0.67, w * 0.64, h * 0.7, '#fff', 0.72)}`,
        ),
      4: (w, h) =>
        svg(
          w,
          h,
          `<rect width="${w}" height="${h}" fill="#8a5a3a"/><rect width="${w}" height="${h * 0.34}" fill="#bfe9fb"/><path d="M0 ${h * 0.34}h${w}v${h * 0.07}q${-w * 0.25} ${h * 0.05} ${-w * 0.5} 0t${-w * 0.5} 0z" fill="#57b947" stroke="${INK}" stroke-width="5"/>${line(`M${w * 0.44} 0V${h * 0.4}C${w * 0.42} ${h * 0.52} ${w * 0.26} ${h * 0.52} ${w * 0.16} ${h * 0.68}C${w * 0.28} ${h * 0.6} ${w * 0.4} ${h * 0.58} ${w * 0.44} ${h * 0.62}C${w * 0.44} ${h * 0.72} ${w * 0.4} ${h * 0.82} ${w * 0.36} ${h * 0.94}C${w * 0.46} ${h * 0.86} ${w * 0.5} ${h * 0.76} ${w * 0.52} ${h * 0.64}C${w * 0.56} ${h * 0.72} ${w * 0.66} ${h * 0.78} ${w * 0.78} ${h * 0.82}C${w * 0.7} ${h * 0.7} ${w * 0.6} ${h * 0.58} ${w * 0.58} ${h * 0.4}V0z`, '#b07a4a', 5)}${[
            [0.1, 0.56],
            [0.2, 0.86],
            [0.58, 0.92],
            [0.86, 0.64],
            [0.9, 0.9],
            [0.72, 0.58],
          ]
            .map(([x, y]) => drop(w * x, h * y, 0.8))
            .join('')}`,
        ),
      5: (w, h) => {
        const y = (t) => h * (0.42 + t * 0.58)
        return svg(
          w,
          h,
          `<rect width="${w}" height="${h}" fill="#2f8f3c"/><circle cx="${w / 2}" cy="${y(0.48)}" r="${h * 0.19}" fill="#a8e063" stroke="${INK}" stroke-width="6"/>${sun(w / 2, y(0.48), h * 0.075)}${drop(w * 0.12, y(0.2), 1.05)}${gas(w * 0.12, y(0.74), 21, 'CO₂', '#fff')}${arrow(w * 0.2, y(0.26), w * 0.31, y(0.38), '#fff', 0.62)}${arrow(w * 0.22, y(0.68), w * 0.31, y(0.6), '#fff', 0.62)}${arrow(w * 0.69, y(0.38), w * 0.8, y(0.26), '#ffd62e', 0.62)}${arrow(w * 0.69, y(0.6), w * 0.78, y(0.68), '#ffd62e', 0.62)}${line(`M${w * 0.9 - 19} ${y(0.2) - 9}l19 -9l19 9v20l-19 9l-19 -9zM${w * 0.9 - 19} ${y(0.2) - 9}l19 9l19 -9M${w * 0.9} ${y(0.2)}v20`, '#fff', 4)}${gas(w * 0.88, y(0.74), 21, 'O₂', '#bfe9fb')}`,
        )
      },
    },
    moves: [{ says: 'I’m breathing', x: 0.66, y: 0.925 }],
  },

  // The same words as in the editor that the article about scripts has.
  biscuit: {
    title: 'The Last Biscuit',
    look: 'original',
    characters: [
      { name: 'CAT', role: 'a cat' },
      { name: 'ROBOT', role: 'a robot' },
    ],
    script: `PAGE 1
PANEL 1: The kitchen. An empty plate. The cat sits next to it.
CAPTION: Tuesday. Somebody took the last biscuit.
ROBOT: Was it you?
PANEL 2: Close on the cat.
CAT: I am a cat. I don’t eat biscuits.
PANEL 3: Close on the robot. It thinks.
ROBOT (thinking): That is *true.*
PANEL 4: The cat leaves. There is a crunch.
SFX: CRUNCH
CAT (whispering): I hide them.`,
    layout: { rows: [[1], [1, 1], [1]] },
    cast: [
      { panels: [1], who: ['CAT', 'ROBOT'], place: 'kitchen', shot: 'medium' },
      { panels: [2], who: ['CAT'], shot: 'close', tone: 'Mysterious' },
      { panels: [3], who: ['ROBOT'], shot: 'close', tone: 'Mysterious' },
      { panels: [4], who: ['CAT'], place: 'home', shot: 'full', night: true },
    ],
  },

  boss: {
    title: 'The New Employee',
    look: 'original',
    characters: [
      { name: 'CAT', role: 'a cat' },
      { name: 'ROBOT', role: 'a robot' },
    ],
    script: `PAGE 1
PANEL 1: The living room. The cat sits in the middle. The robot comes in.
CAPTION: Monday, nine o’clock.
CAT: You’re late.
ROBOT: I *live* here.
PANEL 2: The cat, close.
CAT: There is hair on the sofa.
PANEL 3: The robot, close.
ROBOT: It’s your hair.
PANEL 4: The cat thinks about that.
CAT: Then there will always be work for you.
PANEL 5: Night. The cat and the robot in the living room.
CAPTION: The yearly review.
CAT: You’re warm. You can stay.`,
    layout: { rows: [[1], [1, 1, 1], [1]], heights: [1.1, 0.8, 1.1] },
    cast: [
      { panels: [1], who: ['CAT', 'ROBOT'], place: 'home', shot: 'full' },
      { panels: [2], who: ['CAT'], shot: 'close', tone: 'Dramatic' },
      { panels: [3], who: ['ROBOT'], shot: 'close', tone: 'Funny' },
      { panels: [4], who: ['CAT'], shot: 'close', tone: 'Mysterious' },
      { panels: [5], who: ['CAT', 'ROBOT'], place: 'home', shot: 'medium', night: true },
    ],
  },

  school: {
    title: 'My First Day at School',
    look: 'original',
    storybook: true,
    size: 'Square post',
    characters: [
      { name: 'NINA', role: 'a girl' },
      { name: 'MS. ROSA', role: 'the teacher, a woman' },
      { name: 'DAD', role: 'the dad' },
      { name: 'SAM', role: 'a boy' },
    ],
    script: `PAGE 1
PANEL 1: The street in the morning. Nina and Dad walk to school.
CAPTION: On Monday I start at my new school. Dad walks there with me.
PAGE 2
PANEL 1: The classroom. Ms. Rosa waves.
CAPTION: My teacher is Ms. Rosa. She says hello at the door. I can wave, or say hello too.
PAGE 3
PANEL 1: The classroom with Nina and Sam.
CAPTION: Sometimes the class is loud. If it is too loud for me, I can show Ms. Rosa my blue card.
PAGE 4
PANEL 1: The street. Dad waits for Nina.
CAPTION: After lunch Dad comes back. We walk home, and I can tell him about my day, or not.`,
    cast: [
      { page: 1, panels: [1], who: ['NINA', 'DAD'], place: 'street', shot: 'full' },
      { page: 2, panels: [1], who: ['NINA', 'MS. ROSA'], place: 'classroom', shot: 'medium' },
      { page: 3, panels: [1], who: ['SAM', 'NINA'], place: 'classroom', shot: 'full' },
      { page: 4, panels: [1], who: ['DAD', 'NINA'], place: 'park', shot: 'full' },
    ],
  },

  moon: {
    title: 'The Moon Comes Too',
    look: 'original',
    storybook: true,
    size: '8.5 × 8.5 in',
    characters: [
      { name: 'NINA', role: 'a girl' },
      { name: 'CAT', role: 'a cat' },
      { name: 'GRANDPA', role: 'the grandpa' },
    ],
    script: `PAGE 1
PANEL 1: Nina and the cat on the roof at night.
CAPTION: Every night, Nina and the cat go up to the roof to say hello to the moon.
PAGE 2
PANEL 1: The street at night. They walk.
CAPTION: Then they go for a walk. Nina walks slowly. Nina walks fast. The moon comes too.
PAGE 3
PANEL 1: Grandpa and Nina in the living room.
CAPTION: “Why does it follow me?” asks Nina. “It follows anyone who looks up,” says Grandpa.
PAGE 4
PANEL 1: Nina's bedroom. The moon is at the window.
CAPTION: So Nina looks up one more time.
NINA (quietly): Good night, moon.`,
    cast: [
      { page: 1, panels: [1], who: ['NINA', 'CAT'], place: 'rooftops', shot: 'full', night: true },
      { page: 2, panels: [1], who: ['CAT', 'NINA'], place: 'street', shot: 'full', night: true },
      { page: 3, panels: [1], who: ['GRANDPA', 'NINA'], place: 'home', shot: 'medium', night: true },
      { page: 4, panels: [1], who: ['NINA'], place: 'bedroom', shot: 'medium', night: true },
    ],
  },

  // Every kind of balloon, each on a square of its own.
  kind: {
    title: 'Every Kind of Balloon',
    look: 'original',
    size: 'Square post',
    lettering: 38,
    characters: [
      { name: 'NINA', role: 'a girl' },
      { name: 'CAT', role: 'a cat' },
      { name: 'TOM', role: 'a boy' },
      { name: 'GRAN', role: 'the grandma' },
      { name: 'ROBOT', role: 'a robot' },
    ],
    script: `PAGE 1
PANEL 1: Nina waves.
NINA: Good morning!
PAGE 2
PANEL 1: The cat thinks.
CAT (thinking): He forgot my breakfast.
PAGE 3
PANEL 1: Tom shouts.
TOM (shouting): Goal!
PAGE 4
PANEL 1: Gran speaks softly.
GRAN (whispering): The baby is asleep.
PAGE 5
PANEL 1: The robot talks through its speaker.
ROBOT (radio): Doors are closing.
PAGE 6
PANEL 1: Tom hears somebody in another room.
DAD (off-panel): Bath time!
PAGE 7
PANEL 1: Rooftops at night.
CAPTION: Meanwhile, across town.
PAGE 8
PANEL 1: The cat looks away.
SFX: CRASH!`,
    cast: [
      { page: 1, panels: [1], who: ['NINA'], place: 'street', shot: 'medium' },
      { page: 2, panels: [1], who: ['CAT'], place: 'kitchen', shot: 'medium' },
      { page: 3, panels: [1], who: ['TOM'], place: 'park', shot: 'medium' },
      { page: 4, panels: [1], who: ['GRAN'], place: 'bedroom', shot: 'medium', night: true },
      { page: 5, panels: [1], who: ['ROBOT'], place: 'space', shot: 'medium' },
      { page: 6, panels: [1], who: ['TOM'], place: 'home', shot: 'medium' },
      { page: 7, panels: [1], who: [], place: 'rooftops', shot: 'wide', night: true },
      { page: 8, panels: [1], who: ['CAT'], place: 'home', shot: 'medium' },
    ],
    moves: [
      { page: 1, says: 'Good morning', x: 0.73, y: 0.17, size: 1.75 },
      { page: 2, says: 'He forgot', x: 0.5, y: 0.25, size: 1.25 },
      { page: 3, says: 'Goal', x: 0.5, y: 0.8, size: 1.35 },
      { page: 4, says: 'The baby', x: 0.74, y: 0.17, size: 1.75 },
      { page: 5, says: 'Doors', x: 0.33, y: 0.19, size: 1.4 },
      { page: 6, says: 'Bath', x: 0.27, y: 0.2, size: 1.9 },
      { page: 7, says: 'Meanwhile', x: 0.42, y: 0.13, size: 1.45 },
      { page: 8, says: 'Crash', x: 0.6, y: 0.27, size: 1.15 },
    ],
    crop: 24 / 540,
  },

  // The same panel twice: first with a mistake, then without.
  place: {
    title: 'Where Balloons Go',
    look: 'original',
    size: 'Square post',
    lettering: 32,
    characters: [
      { name: 'NINA', role: 'a girl' },
      { name: 'ROBOT', role: 'a robot' },
      { name: 'CAT', role: 'a cat' },
    ],
    script: `PAGE 1
PANEL 1: Nina asks the robot.
NINA: What time is it?
ROBOT: Time for tea.
PAGE 2
PANEL 1: Nina asks the robot.
NINA: What time is it?
ROBOT: Time for tea.
PAGE 3
PANEL 1: Nina and the cat.
NINA: Who ate the fish?
PAGE 4
PANEL 1: Nina and the cat.
NINA: Who ate the fish?
PAGE 5
PANEL 1: The cat.
CAT: Nobody saw me do it.
PAGE 6
PANEL 1: The cat.
CAT: Nobody saw me do it.`,
    cast: [1, 2, 3, 4, 5, 6].map((page) =>
      page < 3
        ? { page, panels: [1], who: ['NINA', 'ROBOT'], place: 'kitchen', shot: 'full' }
        : page < 5
          ? { page, panels: [1], who: ['NINA', 'CAT'], place: 'home', shot: 'full' }
          : { page, panels: [1], who: ['CAT'], place: 'street', shot: 'medium' },
    ),
    moves: [
      // The answer comes first, and the tails cross.
      { page: 1, says: 'Time for tea', x: 0.27, y: 0.19, size: 1.35, tail: { x: 0.64, y: 0.47 } },
      { page: 1, says: 'What time', x: 0.68, y: 0.28, size: 1.35, tail: { x: 0.27, y: 0.52 } },
      { page: 2, says: 'What time', x: 0.28, y: 0.19, size: 1.35 },
      { page: 2, says: 'Time for tea', x: 0.7, y: 0.27, size: 1.35 },
      // The tail leads to the wrong one.
      { page: 3, says: 'Who ate', x: 0.52, y: 0.23, size: 1.35, tail: { x: 0.66, y: 0.5 } },
      { page: 4, says: 'Who ate', x: 0.3, y: 0.22, size: 1.35 },
      // The words hide the face.
      { page: 5, says: 'Nobody', x: 0.56, y: 0.55, size: 1.35 },
      { page: 6, says: 'Nobody', x: 0.56, y: 0.22, size: 1.35 },
    ],
    crop: 24 / 540,
  },
}
