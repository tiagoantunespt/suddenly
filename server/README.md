# The server

Accounts, people's pages and books, files, Suddenly's own AI and the plans that pay for it. One Rust program answers everything; [PostgREST](https://postgrest.org) sits behind it and serves the plain reading and editing, guarded by row-level security in Postgres.

```
Mac app, agents ─┐            ┌─ PostgREST ─┐
web app ─────────┼─ this ─────┤             ├─ Postgres
readers ─────────┘   server   ├─────────────┘
                              ├─ R2           pictures
                              ├─ OpenRouter   writing and drawing
                              └─ Stripe       plans
```

The app works without any of this. A server is only needed for pages on the web and for AI that people pay for through you.

## Start it

With [Docker](https://docs.docker.com/get-started/get-docker/) running, from the top of the repository:

```bash
docker compose up --build
```

Then open http://localhost:5400, with the web app at `/app`. Nothing else has to be installed. Without keys, a stand-in plays OpenRouter, Stripe and Google: it draws with pictures of toys, lets you pretend to pay, and lets you be anyone. Sign-in codes show up on the page. Accounts and books stay between starts; `docker compose down -v` forgets them.

The landing page's download link only works if `scripts/download.sh` made `site/public/Suddenly.zip` first. That needs a Mac.

**Without Docker:** `scripts/web.sh` runs the same things straight on a Mac, with the web app at http://localhost:5404/app changing as you edit. It needs Rust, Node and `brew install postgresql@18 postgrest`, uses the same ports, and keeps a database of its own in `server/.local`.

## Keys

They go into `server/.env`: copy [.env.example](.env.example). Run `docker compose up --build` again afterwards.

- **OpenRouter:** `OPENROUTER_API_KEY`, from [openrouter.ai/keys](https://openrouter.ai/keys). Set a spending limit on it there. The models are in [plans.toml](plans.toml).
- **Stripe:** `STRIPE_KEY`, a restricted key from the dashboard. The permissions it needs are listed in [.env.example](.env.example). Use a sandbox. Then make the products, prices and customer portal from `plans.toml`, with the account's ID from `stripe whoami`:

  ```bash
  scripts/stripe.sh acct_… test
  ```

  Stripe can't reach this computer, so the CLI has to pass its events on while you try paying. `stripe listen --print-secret` shows the value for `STRIPE_WEBHOOK_SECRET`.

  ```bash
  stripe listen --all-snapshot --forward-to localhost:5400/api/stripe/webhook
  ```
- **Cloudflare R2:** `R2_ENDPOINT`, `R2_BUCKET`, `R2_ACCESS_KEY_ID` and `R2_SECRET_ACCESS_KEY`, for pictures. Without them pictures stay on this disk, which is fine for trying things out. [docs/deploy.md](../docs/deploy.md#5-cloudflare-r2) says how to get them.
- **Google:** `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET`, for "Continue with Google". [docs/deploy.md](../docs/deploy.md#6-google) says how to get them. For this computer, the redirect URI is `http://localhost:5400/api/auth/google/back`.
- **Tax:** `STRIPE_TAX=1` has Stripe work it out. It collects nothing until you have registered in Stripe for the places where you owe tax.

## Signing in

- **Six numbers by email** always work. They make an account, open one, and stand in for a forgotten password.
- **A password** is there for those who want one. It comes with the numbers, for a new account or a new password, so nobody can set one for an address that isn't theirs. Changing it needs the old one or the numbers, and signs out everything else.
- **Google** can open an account with the same address if Google runs that address (gmail.com or a Workspace domain). For others it only checked the address once, so people sign in with the numbers first and connect Google in Settings.

The server does this itself (`src/auth.rs`, `src/passwords.rs`, `src/google.rs`), with [password-auth](https://crates.io/crates/password-auth) for Argon2id hashes, [zxcvbn](https://crates.io/crates/zxcvbn) to refuse passwords that are easy to guess, and [openidconnect](https://crates.io/crates/openidconnect) for Google. Browsers hold a random token in a cookie, and the database only keeps its hash.

## Pictures

A published page arrives as finished pictures: the page, the page without lettering, and every balloon. The server decodes each one, writes it again as WebP in three sizes, and keeps nothing of what was sent (`src/files.rs`). They go to a private R2 bucket, or to `DATA` on this disk without one (`src/store.rs`).

Nobody gets a picture except through this server, which looks at who is asking every time:

| Used in | Seen by |
| --- | --- |
| A public comic, or a personal page that is open | Everybody |
| A comic shared by link | Those with the key from the link (`?k=…`), and its owner |
| A private comic, or a draft | Its owner, signed in |

For anybody else it doesn't exist. The answer comes from where the picture is used at that moment, so hiding a comic hides its pictures at once. Only the owner's own comics count: naming somebody else's picture in a book opens nothing. Browsers may keep a public picture for an hour and have to ask again for the others. Caches in between may keep none, so a CDN in front doesn't go on showing a comic that was hidden.

Deleted pictures are out of reach immediately. Their files wait in `private.leaving` until they are really gone, also when R2 is away for a while.

The first start with R2 copies the pictures on this disk to the bucket and renames the folder to `files-moved`.

## The admin page

`/admin` shows who is here right now, visits, what the AI did and cost, money and people. Only accounts whose address is in `ADMIN_EMAIL` can open it, signed in with a browser. For everybody else the page isn't there, and `/api/admin/…` answers like any address that doesn't exist (`src/admin.rs`).

It ranks people and their pages and comics by visitors, views and readers, and `/admin/their-name` has everything about one of them. Comics that aren't public count, but are never named.

Pages tell the server when somebody opens them and, while they stay, every 20 seconds (`web/src/lib/pulse.ts`, `src/counting.rs`). There are no cookies. A visit is stored with the time, what was looked at, the site they came from, the time zone, and the kind of device and browser. Instead of an IP address it has a number made with a secret that changes every day and is never stored, so nobody can be followed from one day to the next. Who is here right now is only in the server's memory: with two servers, each would know half. Rows are deleted after 400 days.

## Plans

[plans.toml](plans.toml) holds names, prices and amounts. The web app, the landing page and Stripe all take them from there. After a change, restart the server, run [scripts/stripe.sh](../scripts/stripe.sh) again for the sandbox and for live, and rebuild the landing page. People who already pay go on paying what they did.

`published` is how many comics others can read, on the page or by link. Private ones don't count, and new editions are always fine. When a plan ends everything that is out stays out, but nothing can be added until there is room. The server checks this when a comic is published and when its readers change, so the database lets nobody change `visibility` directly.

Moving up is paid at once. Moving down, and leaving, wait for the end of what is paid for. In the first 14 days a plan can also be taken back at once, for all the money (`withdraw` in `src/billing.rs`).

A picture or a script is counted when it arrives. One that fails goes back.

## Putting it on the internet

**With Coolify:** [docs/deploy.md](../docs/deploy.md) goes through it, with mail, OpenRouter and Stripe. Elsewhere:

`compose.yaml` is for your own computer. Its image serves for real too: build it with `docker build --target server --build-arg SITE_URL=https://… .` and keep `/data` on a volume. What it needs around it:

1. A Postgres 18 with three roles. `compose.yaml` makes them for you; on a managed database run this once, with passwords of your own:

   ```sql
   create role member nologin;
   create role authenticator login noinherit password '…';
   grant member to authenticator;
   create role suddenly_server login password '…';
   create database suddenly;
   ```

2. PostgREST with `PGRST_DB_URI` (as `authenticator`), `PGRST_DB_SCHEMAS=api`, `PGRST_JWT_SECRET` and `PGRST_SERVER_HOST=127.0.0.1`. Nobody but this server should reach it.
3. This server with `DATABASE_URL` (as `suddenly_server`), `DATABASE_OWNER_URL` (the owner, for migrations when it starts), `POSTGREST_URL`, the same `JWT_SECRET`, `PUBLIC_URL`, `SMTP_URL`, `MAIL_FROM` and the keys. Leave `SUDDENLY_DEV` empty: the server refuses to show sign-in codes anywhere but on localhost. For pictures, set the four `R2_…` variables. Without them they are in the folder `DATA`, which then has to be on a disk that is backed up.
4. A proxy with a certificate in front. If it sets `X-Forwarded-For`, set `TRUST_PROXY=1`.
5. The Mac app built with `SERVER=https://…`, so it knows where accounts live: see [docs/release.md](../docs/release.md).

Before asking anyone for money you also need terms, a privacy policy and somebody who reads the reports readers send. The first two are there once the five `LEGAL_…` variables are set: [docs/deploy.md](../docs/deploy.md#10-before-you-tell-anyone) says how, and what to check.

## Tests

```bash
docker compose run --rm test
```

`tests/whole.rs` starts a fresh Postgres, PostgREST, the stand-ins and this server, then signs in every way there is, publishes, reads, draws, pays, cancels and tries to get at other people's things. Pictures are tried on a disk and in a bucket, with [s3s](https://crates.io/crates/s3s) playing R2 and checking the signatures.

Not tried yet: the real R2, the real OpenRouter, the real Stripe, the real Google and a real mail server.
