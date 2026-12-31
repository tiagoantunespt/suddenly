# Security

## Report a problem

Please report it privately: [open a private report](https://github.com/tiagoantunespt/suddenly/security/advisories/new), or press **Report a vulnerability** on the repository's Security tab. Don't open an issue or a pull request for it, because everybody can read those.

Say what somebody could do with it, how to repeat it, and which version or address you tried. You will be kept up to date in the report, and named in the fix if you want to be.

## What it covers

- **The Mac app,** its command line and the connection for agents: the newest release.
- **The server and the web app:** the newest `main`, which is what [trysuddenly.com](https://trysuddenly.com) runs.

Particularly interesting: reading or changing somebody else's comics, pictures or account; a comic file that does more than open; an agent that reaches further than comics; an update the app shouldn't have accepted.

## When you look for problems

- Use a server on your own computer (`docker compose up --build`) and accounts of your own.
- On trysuddenly.com, don't touch other people's accounts, don't slow it down, and stop as soon as you have shown the problem.

Research done this way is welcome.
