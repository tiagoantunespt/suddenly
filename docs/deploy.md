# Putting Suddenly on the internet with Coolify

GitHub Actions builds the image, and Coolify runs it. [compose.coolify.yaml](../compose.coolify.yaml) has everything in it: Postgres, PostgREST, the server with the landing page and the web app, and a daily backup. Go in this order; the site works after step 3, and mail, R2, Google, AI and payments can be switched on one at a time.

Below, `https://comics.example.com` stands for your address.

## 1. Before Coolify

- **Image:** every push to `main` that touches the web side runs [the Web workflow](../.github/workflows/web.yml). It tests the server and puts the image at `ghcr.io/tiagoantunespt/suddenly`, as `latest` and as `sha-<commit>`. The workflow has two variables, under Settings, Secrets and variables, Actions, Variables: `SITE_URL` is the address of the site, and `DOWNLOAD_URL` comes with step 9. Both end up in the landing page, so run the workflow again after changing them.
- **Registry:** GitHub keeps a new image private. Coolify's server needs a login for `ghcr.io` (Integrations, Registries), or the package has to be made public in its settings.
- **Domain:** an `A` record to the Coolify server. With Cloudflare it can be "Proxied", which hides the server's address; the server recognises Cloudflare and still tells visitors apart. Set SSL/TLS to **Full (strict)** once the site has its certificate. Cloudflare keeps copies of the landing page's pictures and films for a few hours, so after changing one of those, press **Purge Everything** under Caching for this domain.
- **Server:** the four services together may use up to 5 GB of memory. The limits are in the compose file.

## 2. The application

1. In your project: **New resource**, **Public Git Repository**, then the repository's address. Coolify only reads the compose file from it.
2. **Build pack:** Docker Compose. **Base directory:** `/`. **Compose file:** `/compose.coolify.yaml`. Coolify suggests `compose.yaml`, which is the one for your own computer.
3. **Domains:** add one for the service `server` with port `5400`. The port is only for the proxy inside; visitors don't see it. Give the other services no domain. If Coolify adds `www` as well, set its www redirect to non-www.

**A new version:** push. Once the workflow has tested it and built the image, it moves the branch `live`, and Coolify deploys. That takes some setting up, once:

1. In Coolify, under **Git Source**, set the branch to `live`.
2. On the same application's **Webhooks** page, under Manual Git webhooks, GitHub, are an address and a secret. Reload the page after generating a secret, to be sure it was saved.
3. In the GitHub repository, under Settings, Webhooks, add a webhook with both. Content type: `application/json`. Events: just the push event.

Coolify ignores pushes to `main`, so it never deploys before the image is there. Without the webhook, press **Redeploy** in Coolify when the workflow is done.

**Back to an older one:** set `IMAGE_TAG` to `sha-<commit>` and redeploy. The database only moves forward, so an older version can stop at a table it doesn't know.

## 3. Environment variables

| Variable | Value | Needed |
| --- | --- | --- |
| `PUBLIC_URL` | `https://comics.example.com`, without a port or a slash at the end | At once |
| `MAIL_FROM` | `Suddenly <hello@comics.example.com>`, on a domain your mail service has verified | At once |
| `SMTP_URL` | See step 4 | For sign-ins |
| `ADMIN_EMAIL` | The address you sign in with yourself. That account, and no other, gets `/admin`. Several with commas between | For your numbers |
| `R2_ENDPOINT`, `R2_BUCKET`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY` | See step 5. All four or none | For pictures, before you tell anyone |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | See step 6 | For "Continue with Google" |
| `OPENROUTER_API_KEY` | See step 7 | For AI |
| `STRIPE_KEY` | See step 8 | For payments |
| `STRIPE_WEBHOOK_SECRET` | See step 8 | For payments |
| `STRIPE_TAX` | `1`, only once you are registered for tax in Stripe | Later |
| `LEGAL_NAME`, `LEGAL_ADDRESS`, `LEGAL_NUMBER`, `LEGAL_EMAIL`, `LEGAL_HOST` | See step 10. All five or none | Before you tell anyone |
| `IMAGE_TAG` | Which image to run, `sha-<commit>`. Without it, the newest | To go back |

`SERVICE_PASSWORD_64_POSTGRES` and `SERVICE_PASSWORD_64_JWT` appear by themselves. Leave them alone: Postgres keeps the password it was first given. Don't add `SUDDENLY_DEV`; it would show sign-in codes to anyone, and the server refuses to start with it.

Deploy. `https://comics.example.com/health` should answer `ok`. After changing a variable, deploy again.

## 4. Mail

New accounts and forgotten passwords need a code sent by email, so this comes first. Any SMTP service will do. With Resend: verify your domain, make an API key, and set

```
SMTP_URL=smtps://resend:YOUR_API_KEY@smtp.resend.com:465
```

Characters like `@`, `/` or `:` in a password have to be written as `%40`, `%2F` and `%3A`.

Until it's set, codes are only written to the `server` log, which is enough to sign in yourself.

## 5. Cloudflare R2

The pictures of published comics go into a private bucket. Without it they stay on the server's disk, in the `pictures` volume, which works but fills up and is lost with the disk.

1. In the Cloudflare dashboard, open **R2 object storage** and choose **Create bucket**. Call it something like `suddenly-pictures`. Under Location, **Specify jurisdiction** keeps everything in the EU if you need that. It can't be changed later.
2. **Leave it private.** In the bucket's settings, add no custom domain and don't enable the public development URL. Either would show every picture to anyone, private comics included.
3. Back in the overview, next to **API Tokens**, choose **Manage**, then **Create Account API token**. Permission: **Object Read & Write**, for this one bucket only. Cloudflare shows the two keys only once.
4. Set the variables and deploy:

   ```
   R2_ENDPOINT=https://YOUR_ACCOUNT_ID.r2.cloudflarestorage.com
   R2_BUCKET=suddenly-pictures
   R2_ACCESS_KEY_ID=…
   R2_SECRET_ACCESS_KEY=…
   ```

   For a bucket in the EU the address is `https://YOUR_ACCOUNT_ID.eu.r2.cloudflarestorage.com`.

The log of `server` should then say `Pictures are kept in the R2 bucket suddenly-pictures`. When it starts, the server writes, reads and deletes a small file there, and stops with the reason if R2 refuses.

Pictures that are already on the disk are copied over at the first start. The old files stay in `/data/files-moved` until you remove them.

R2 has 10 GB free each month and charges nothing for sending pictures out: see [its prices](https://developers.cloudflare.com/r2/pricing/). Use one bucket for each installation, and never share it with a test site.

## 6. Google

For "Continue with Google". Without it the button isn't there, and everything else works.

1. In the [Google Cloud console](https://console.cloud.google.com/auth/overview), make a project and set up **Google Auth Platform**: the app's name, your support address, audience **External**.
2. **Branding:** add your address, the privacy policy and the terms, and your domain under authorized domains.
3. **Data access:** `openid` and `.../auth/userinfo.email` are all it asks for.
4. **Clients:** create one of type **Web application** with this authorized redirect URI, exactly:

   ```
   https://comics.example.com/api/auth/google/back
   ```

   Put the client ID and secret into `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` and deploy. Google shows the secret only once, and changes there can take from five minutes to a few hours to work.
5. **Audience:** publish the app. Google shows your name and logo to people only after it has verified the branding, which needs a home page and a privacy policy on your own domain.

## 7. OpenRouter

Make a key at [openrouter.ai/keys](https://openrouter.ai/keys) and set a spending limit on it. Put it into `OPENROUTER_API_KEY`. The models are in [server/plans.toml](../server/plans.toml).

The free plan includes 6 pictures and 5 scripts for each account, so every new account can cost you up to about $0.35.

## 8. Stripe

`scripts/stripe.sh` makes the products, the prices, the customer portal and the webhook from `server/plans.toml`, through the [Stripe CLI](https://docs.stripe.com/stripe-cli). Run `stripe login` once, and `stripe whoami` for the accounts' IDs. It can be run again at any time and only changes what differs.

1. **Sandbox**, for trying things on your own computer: [the server's README](../server/README.md#keys) says how.
2. **Live:**

   ```bash
   scripts/stripe.sh acct_… live https://comics.example.com
   ```

3. **Key:** in live mode, at [dashboard.stripe.com/apikeys](https://dashboard.stripe.com/apikeys), create a key for **your own integration** with **custom permissions**. It starts with `rk_live_`. Put it into `STRIPE_KEY`.

   | Resource | Permission |
   | --- | --- |
   | Customers, Checkout Sessions, Customer portal, Subscriptions | Write |
   | Prices, Charges and Refunds | Read |

   Prices may be listed under Plans.
4. **Webhook secret:** at [dashboard.stripe.com/webhooks](https://dashboard.stripe.com/webhooks), open the one for your address and reveal its signing secret (`whsec_…`). Put it into `STRIPE_WEBHOOK_SECRET`.
5. **Redeploy.** Until both are there, the plans can be seen but not bought.
6. **What people see on their card:** set the **Statement descriptor** under Settings, Business, Business details. People dispute charges they don't recognize.

`STRIPE_TAX=1` has Stripe work out tax. It collects nothing until you have registered in Stripe for the places where you owe it.

## 9. The Mac app

```bash
scripts/release.sh 1.1 "What is new"
```

It makes a signed app that Apple has checked, and a GitHub release with it. [release.md](release.md) says what it needs. The workflow's variable `DOWNLOAD_URL` is `https://github.com/tiagoantunespt/suddenly/releases/latest/download/Suddenly.zip`, which always leads to the newest release. The page also shows the version, so press **Redeploy** in Coolify when the workflow is done. Without `DOWNLOAD_URL` the landing page has no download button and says that the app is on its way.

The app has to know the address of the server, which is trysuddenly.com unless `SERVER` says otherwise.

## 10. Before you tell anyone

- **Backups:** the `backup` service keeps a copy of the database for each day of the month, but on the same disk. Turn on backups or snapshots of the whole server at your host. With R2 the pictures are safe from a broken disk, but R2 keeps no older copies: what is deleted there is gone.
- **Reports:** somebody has to read what readers report. They are on `/admin`.
- **Terms and privacy:** `/terms` and `/privacy` exist once the server knows who runs it:

  | Variable | What goes in |
  | --- | --- |
  | `LEGAL_NAME` | The company, as registered |
  | `LEGAL_ADDRESS` | Its address, with the country |
  | `LEGAL_NUMBER` | Its company and tax number |
  | `LEGAL_EMAIL` | An address that a person reads. Withdrawals go there |
  | `LEGAL_HOST` | Whose computer the server runs on, and in which country: `Some Host GmbH, in Germany` |

  Everyone can read these. They are in no file of the project, so a copy of it never speaks in your name. Then deploy, and links appear on the landing page, at sign-in, on the plans, in Settings and on people's pages.

  The words are in [site/terms.html](../site/terms.html) and [site/privacy.html](../site/privacy.html). They describe what this code does, for a company in Portugal that uses the services in this guide. They are not legal advice. Have a lawyer read them, and change them if you are somewhere else, use other services or change what is stored.
- **Taking a plan back:** for 14 days after buying one, people see **Withdraw from contract** on the Plan page, as EU law asks. It ends the plan and writes to them and to `LEGAL_EMAIL`. The server's key can't move money, so give it back by hand in Stripe, within 14 days.

## When something is wrong

| What you see | Look at |
| --- | --- |
| "No available server" or 404 | The domain needs `:5400` and has to be on `server`. Is `server` healthy? |
| The server stops at once | The first lines of its log say which setting is missing or wrong |
| "That request came from another site." | `PUBLIC_URL` has to be exactly the address in the browser |
| "R2 refuses the key" | The token needs Object Read & Write for this bucket, the name has to be right, and the secret is the S3 one, not the token itself |
| "There is no R2 bucket" | The name, and `.eu.` in `R2_ENDPOINT` for a bucket in the EU |
| Google says `redirect_uri_mismatch` | The redirect URI in Google's console has to match `PUBLIC_URL` letter for letter |
| Paid, but no plan | The webhook's deliveries in Stripe. 400 means the wrong `STRIPE_WEBHOOK_SECRET`. All 200 and still no plan: look for "a price we don't know" in the server's log |
| "password authentication failed" | The Postgres password was changed after the first deploy |
