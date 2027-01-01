// What the pages say about themselves to searches, to other sites and to assistants, in the words they have anyway.

/** The words of some HTML, and nothing else. */
export const plain = (html: string) =>
  html
    .replace(/<[^>]+>/g, '')
    .replace(/&amp;/g, '&')
    .replace(/&nbsp;/g, ' ')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/\s+/g, ' ')
    .trim()

export const json = (o: unknown) =>
  `<script type="application/ld+json">${JSON.stringify(o).replace(/</g, '\\u003c')}</script>`

const source = 'https://github.com/tiagoantunespt/suddenly'
export const who = (url: string) => ({
  '@type': 'Organization',
  name: 'Suddenly',
  url: `${url}/`,
  logo: `${url}/icon-512.png`,
  sameAs: [source],
})

/** The questions a page answers. Nothing when it has none. */
export const asked = (html: string) => {
  const all = [...html.matchAll(/<details[^>]*>\s*<summary>([\s\S]*?)<\/summary>([\s\S]*?)<\/details>/g)]
  return all.length
    ? [
        {
          '@context': 'https://schema.org',
          '@type': 'FAQPage',
          mainEntity: all.map(([, q, a]) => ({
            '@type': 'Question',
            name: plain(q),
            acceptedAnswer: { '@type': 'Answer', text: plain(a) },
          })),
        },
      ]
    : []
}

/** The first page: where it is, what the app is and what it costs. Only a site that knows its own address can say so. */
export const home = (html: string, facts: Record<string, string>) => {
  const { url } = facts
  if (!url) return html
  const about = html.match(/<meta name="description" content="([^"]+)">/)![1]
  const app = {
    '@context': 'https://schema.org',
    '@type': 'SoftwareApplication',
    name: 'Suddenly',
    description: plain(about),
    url: `${url}/`,
    image: `${url}/og.jpg`,
    screenshot: [
      'windows/holiday-page-2200.webp',
      'windows/guide-cast-2000.webp',
      'blog/pictures/book-scenes-2000.webp',
    ].map((s) => `${url}/${s}`),
    applicationCategory: 'DesignApplication',
    operatingSystem: 'macOS 14 or later',
    softwareVersion: facts.version,
    ...(facts.download && { downloadUrl: new URL(facts.download, `${url}/`).href }),
    isAccessibleForFree: true,
    license: 'https://opensource.org/license/mit',
    featureList: [
      'Turns photos into comic panels in eight looks',
      'Letters a page from a script, with balloons, captions and sound effects',
      'Cuts people and pets out of photos on the Mac',
      'Storybook pages with the words under the picture',
      'Front and back covers, and book covers with a spine for print on demand',
      'Exports PDF, CBZ and PNG',
    ],
    offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
    publisher: who(url),
  }
  const site = { '@context': 'https://schema.org', '@type': 'WebSite', name: 'Suddenly', url: `${url}/` }
  return html.replace(
    '</head>',
    `<link rel="canonical" href="${url}/">
<meta property="og:url" content="${url}/">
${[app, site, ...asked(html)].map(json).join('\n')}
</head>`,
  )
}
