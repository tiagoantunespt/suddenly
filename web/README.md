# The web app and people's pages

What people see at `/app` (their shelf, their books, their page, agents, plan and settings) and at `/@name` (a page, its books and the reader). React, TypeScript and Vite. [The server](../server/README.md) serves both and answers their questions.

To work on it, start the server from the top of the repository:

```bash
DEV_ORIGIN=http://localhost:5404 docker compose up --build
```

and the web app here:

```bash
npm install && npm run dev
```

It's then at http://localhost:5404/app and changes as you edit.

- `npm run build` writes `dist/`, which the server serves. `npm run check` only checks the types.
- `src/app` is behind the sign-in, `src/site` holds the pages in their eight designs, `src/read` the reader, `src/book` the books in 3D with their covers and bindings.
- `src/site/designs.ts` lists the designs with their colors and type. Each one is some CSS in `src/site/designs.css`. `lay` turns whatever is stored for a page into something that can be shown.
- People's own CSS stays on their page: the editor shows it in a frame, and the server's content rules let it load nothing from elsewhere and run nothing. Their links can only go to web and mail addresses.
