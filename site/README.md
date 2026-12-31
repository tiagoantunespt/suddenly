# The landing page

One long comic page that shows what Suddenly does: a workbench that cuts, inks and letters by the app's own rules, the looks, the app, the page of your own, agents, prices and the film. Vite, TypeScript, GSAP and Lenis.

```bash
cd site && npm install && npm run dev
```

It runs at http://localhost:5391. Links to the web app go to the server on this Mac, if `docker compose up` is running.

## Build it

```bash
scripts/download.sh
```

makes `public/Suddenly.zip`, the app people download. The page needs it, and says how big it is. Then:

```bash
cd site && SITE_URL=https://your.address npm run build
```

[Suddenly's own server](../server/README.md) serves `dist/` at `/`, next to the web app. On another web server it works from any folder; then point the links to the web app at the right address in `src/links.ts`. Without `SITE_URL` everything works, except that other sites show no picture for a link to it.

- **Links** to the download, the source and the web app are in `src/links.ts`. An empty one hides its buttons. `source` is still empty.
- **Prices** come from `server/plans.toml` and the version from `scripts/Info.plist` when the page is built.

The workbench follows the app's rules for cutting, inking and lettering, written again in TypeScript in `src/comic`. If those rules change in the app, open http://localhost:5391/dev/compare.html: it letters one page and lists each balloon next to where the app puts it.

## The pictures

Everything is the app's own work or shows the app itself.

| In `public/`                                     | What it is                                                                                                  | How to make it again                          |
| ------------------------------------------------ | ----------------------------------------------------------------------------------------------------------- | --------------------------------------------- |
| `art`, `photos`, `looks`                         | The toys, plain and drawn by the app                                                                        | `art/toys.sh`, then `art/images.mjs`          |
| `comics`                                         | Pages exported from the app                                                                                 | `art/comics.sh`, then `art/images.mjs`        |
| `windows`                                        | The real app, photographed by itself                                                                        | `art/windows.sh`, then `art/images.mjs`       |
| `film`                                           | The film from `video/`                                                                                      | `art/film.sh`                                 |
| `fonts`                                          | The app's fonts                                                                                             | `art/fonts.mjs`                               |
| `share/page-*`, `share/book-*`, `share/reader.*` | Screenshots of the web app: one page in its eight designs, one comic in eight covers, the reader on a phone | By hand, from a server with a few books on it |
| `share/snail-*`                                  | A comic Claude made through the app's agent connection, in the four states the page went through            | By hand                                       |

Without scripts, or without WebGL, the page shows finished pictures instead of the workbench. With less motion asked for, it stands still.
