# Helping with Suddenly

Thank you for being here. Bug reports, ideas, fixes, translations of the guides and drawings are all welcome. Everybody who takes part follows the [code of conduct](CODE_OF_CONDUCT.md).

## Before you start

- **Something is broken:** [open an issue](https://github.com/tiagoantunespt/suddenly/issues/new/choose). The steps that lead to it help the most.
- **A small fix:** go ahead and open a pull request.
- **Something bigger,** such as a new feature, a new dependency or a change to the file format: open an issue first, so nobody writes something that can't be merged.
- **A security problem:** never in an issue. [SECURITY.md](SECURITY.md) says how.

Issues marked [good first issue](https://github.com/tiagoantunespt/suddenly/labels/good%20first%20issue) are a good place to begin.

## Set it up

Take only the part you need. [docs/architecture.md](docs/architecture.md) explains how they fit together.

| Part | You need | Start it |
| --- | --- | --- |
| The Mac app | macOS 14 and Xcode 16, or later | `scripts/build-app.sh debug`, then `open build/debug/Suddenly.app` |
| The server and the web app | Docker | `docker compose up --build`, then http://localhost:5400 |
| The landing page | Node 22 or later | `cd site && npm install && npm run dev` |

A debug build keeps its own settings and talks to the server on your computer, so it leaves the Suddenly you use alone. The server needs no keys: stand-ins play the AI, the payments and Google. Please never use real keys or real people's photos in tests.

## Make a change

1. Fork the repository and make a branch from `main`.
2. Change one thing. Two things are two pull requests.
3. Add or change a test that would have caught it.
4. Run the checks for the part you touched:

   | Command | What it does |
   | --- | --- |
   | `scripts/check.sh --fix` | Lays out the code, then lints it and checks the types. Add `swift`, `rust`, `web` or `shell` for one part only |
   | `scripts/test.sh` | The app's unit tests |
   | `scripts/rehearse.sh` | Uses the real app the way a person would. `scripts/rehearse.sh Tests/Rehearsals/editing.txt` does one list of steps |
   | `docker compose run --rm test` | The server's tests, with a database of their own |

5. Open a pull request and say what changes for the person using it. A picture says a lot when something looks different.

GitHub runs the same checks. For your first pull requests, a maintainer has to start them. Everything has to pass, and a maintainer has to approve, before it can be merged. Nobody else can push to `main`.

## How the code is written

- **Tools decide the layout,** never a review. The settings are in `.swift-format` and `biome.jsonc`, and Rust uses its usual ones. The Swift layout comes from Xcode 26; with an older one, leave it to the checks to tell you.
- **Comments say why,** in plain words, where the code can't.
- **Words people see** are short and calm. A message about a problem says what to do next.
- **A comic must never be lost.** Every change to one can be undone, and files made by older versions still open.
- **Nothing leaves the Mac unasked.** Anything that sends words or pictures somewhere says so first, and the app works without it.
- **The server trusts nobody.** What people may see or change is decided by the database's own rules wherever possible, and `server/tests/whole.rs` tries to break them.
- **Few dependencies.** The app has one. A new one needs a good reason and a licence that goes with MIT.

`git blame` can skip the commits that only moved code around:

```bash
git config blame.ignoreRevsFile .git-blame-ignore-revs
```

## Using AI

Fine. You answer for what you send: read it, run it, and be able to explain it.

## Licence

What you contribute is under the [MIT License](LICENSE), like the rest. Only send what you made yourself or are allowed to pass on, pictures and fonts included, and say where it comes from.
