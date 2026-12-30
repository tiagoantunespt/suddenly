#!/bin/bash
# Starts the server in its container, with stand-ins for OpenRouter, Stripe and Google when server/.env has no keys for them.
set -euo pipefail

export PUBLIC_URL="${PUBLIC_URL:-http://localhost:5400}"

if [[ ! "$PUBLIC_URL" =~ ^https?://(localhost|127\.0\.0\.1)(:|/|$) ]]; then
  # The passwords in compose.yaml are for everyone to read, and pretend payments would give plans away.
  if [ "$JWT_SECRET" = only-for-this-computer-not-for-the-internet ]; then echo "Set JWT_SECRET and PG_PASSWORD to random values before serving $PUBLIC_URL."; exit 1; fi
  exec suddenly-server "$@"
fi

# On this computer: sign-in codes on the page, unless server/.env says otherwise.
export SUDDENLY_DEV="${SUDDENLY_DEV-1}"
STANDINS=
if [ -z "${OPENROUTER_API_KEY:-}" ]; then export OPENROUTER_API_KEY=standin OPENROUTER_URL=http://127.0.0.1:5403/api/v1; STANDINS="OpenRouter"; fi
if [ -z "${STRIPE_KEY:-}" ]; then export STRIPE_KEY=standin STRIPE_URL=http://127.0.0.1:5403 STRIPE_WEBHOOK_SECRET=whsec_standin; STANDINS="${STANDINS:+$STANDINS, }Stripe"; fi
if [ -z "${GOOGLE_CLIENT_ID:-}" ]; then export GOOGLE_CLIENT_ID=standin GOOGLE_CLIENT_SECRET=standin GOOGLE_URL=http://localhost:5403/google; STANDINS="${STANDINS:+$STANDINS, }Google"; fi
if [ -n "$STANDINS" ]; then
  STANDINS_HOST=0.0.0.0 STANDIN_PICTURES=/app/site/photos standins >/dev/null &
  for _ in {1..50}; do (exec 3<>/dev/tcp/127.0.0.1/5403) 2>/dev/null && break; sleep 0.1; done
  echo "No keys for $STANDINS in server/.env, so stand-ins answer. Nothing is real and nothing costs money."
fi
exec suddenly-server "$@"
