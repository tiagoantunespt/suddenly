#!/bin/bash
# Runs everything behind Suddenly's web side on this Mac: Postgres, PostgREST, the Rust server, the web app,
# and stand-ins for OpenRouter, Stripe and Google when there are no keys in server/.env. Ctrl-C stops all of it.
#
#   scripts/web.sh           http://localhost:5404/app while working on it, http://localhost:5400 as served for real
#   scripts/web.sh --server  the same without the development server for the web app
set -euo pipefail
cd "$(dirname "$0")/../server"
PG="$(brew --prefix postgresql@18 2>/dev/null)/bin"; [ -x "$PG/postgres" ] || PG="$(dirname "$(command -v postgres || echo /nowhere/x)")"
for need in "$PG/postgres" "$(command -v postgrest || echo postgrest)"; do
  [ -x "$need" ] || { echo "Missing $(basename "$need"). Install it with: brew install postgresql@18 postgrest"; exit 1; }
done
export LC_ALL=en_US.UTF-8
HERE="$PWD/.local"; mkdir -p "$HERE"

random() { openssl rand -hex 24; }
if [ ! -f .env ]; then
  sed -e "s/^JWT_SECRET=$/JWT_SECRET=$(random)/" -e "s/^PG_PASSWORD=$/PG_PASSWORD=$(random)/" .env.example > .env
  chmod 600 .env
  echo "Made server/.env. Keys for OpenRouter and Stripe go there."
fi
set -a; . ./.env; set +a

PIDS=(); STARTED_PG=
stop() {
  trap - EXIT INT TERM
  for p in "${PIDS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null || true; done
  [ -n "$STARTED_PG" ] && "$PG/pg_ctl" -D "$HERE/pg" -m fast stop >/dev/null 2>&1 || true
}
trap stop EXIT INT TERM

if [ ! -d "$HERE/pg" ]; then
  "$PG/initdb" -D "$HERE/pg" -U postgres --auth=scram-sha-256 --pwfile=<(echo "$PG_PASSWORD") -E UTF8 >/dev/null
fi
if ! "$PG/pg_ctl" -D "$HERE/pg" status >/dev/null 2>&1; then
  "$PG/pg_ctl" -D "$HERE/pg" -l "$HERE/postgres.log" -o "-p 5402 -c listen_addresses=127.0.0.1 -c unix_socket_directories=''" -w start >/dev/null
  STARTED_PG=1
fi
ADMIN="postgres://postgres:$PG_PASSWORD@127.0.0.1:5402"
sql() { "$PG/psql" "$ADMIN/$1" -v ON_ERROR_STOP=1 -qtAc "$2"; }
if [ "$(sql postgres "select count(*) from pg_roles where rolname = 'member'")" = 0 ]; then
  sql postgres "create role member nologin; create role authenticator login noinherit password '$PG_PASSWORD'; grant member to authenticator; create role suddenly_server login password '$PG_PASSWORD'"
fi
[ "$(sql postgres "select count(*) from pg_database where datname = 'suddenly'")" = 1 ] || sql postgres "create database suddenly"

cargo build --quiet
export DATABASE_URL="postgres://suddenly_server:$PG_PASSWORD@127.0.0.1:5402/suddenly" DATABASE_OWNER_URL="$ADMIN/suddenly" POSTGREST_URL=http://127.0.0.1:5401
target/debug/suddenly-server migrate

PGRST_DB_URI="postgres://authenticator:$PG_PASSWORD@127.0.0.1:5402/suddenly" PGRST_DB_SCHEMAS=api PGRST_JWT_SECRET="$JWT_SECRET" PGRST_SERVER_HOST=127.0.0.1 PGRST_SERVER_PORT=5401 PGRST_OPENAPI_MODE=disabled PGRST_LOG_LEVEL=error \
  postgrest >"$HERE/postgrest.log" 2>&1 & PIDS+=($!)

STANDINS=
if [ -z "${OPENROUTER_API_KEY:-}" ]; then export OPENROUTER_API_KEY=standin OPENROUTER_URL=http://127.0.0.1:5403/api/v1; STANDINS="OpenRouter"; fi
if [ -z "${STRIPE_KEY:-}" ]; then export STRIPE_KEY=standin STRIPE_URL=http://127.0.0.1:5403 STRIPE_WEBHOOK_SECRET=whsec_standin; STANDINS="${STANDINS:+$STANDINS, }Stripe"; fi
if [ -z "${GOOGLE_CLIENT_ID:-}" ]; then export GOOGLE_CLIENT_ID=standin GOOGLE_CLIENT_SECRET=standin GOOGLE_URL=http://localhost:5403/google; STANDINS="${STANDINS:+$STANDINS, }Google"; fi
if [ -n "$STANDINS" ]; then target/debug/standins >"$HERE/standins.log" 2>&1 & PIDS+=($!); fi

if [ "${1:-}" != --server ]; then
  export DEV_ORIGIN=http://localhost:5404
  [ -d ../web/node_modules ] || (cd ../web && npm install --no-fund --no-audit)
  (cd ../web && exec npx vite --port 5404 --strictPort) & PIDS+=($!)
fi
target/debug/suddenly-server & PIDS+=($!)
sleep 1
echo
[ -n "$STANDINS" ] && echo "No keys for $STANDINS in server/.env, so stand-ins answer. Nothing is real and nothing costs money."
echo "Web app: ${DEV_ORIGIN:-http://localhost:5400}/app"
wait "${PIDS[${#PIDS[@]}-1]}"
