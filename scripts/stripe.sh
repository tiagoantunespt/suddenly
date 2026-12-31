#!/bin/bash
# Sets up Stripe the way server/plans.toml says: products, prices, the customer portal and, for a site on the web, its webhook.
# Uses the Stripe CLI and whoever is signed in there (stripe login). Run it again after changing a plan: it only changes what differs.
# Usage: scripts/stripe.sh <account, from "stripe whoami"> test
#        scripts/stripe.sh <account> live https://trysuddenly.com
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -ge 2 ] && { [ "$2" = test ] || [ "$2" = live ]; } || { sed -n 2,6p "$0" | cut -c3-; exit 1; }
account=$1 mode=$2 site=${3:-}
before=$(stripe whoami --format json)
field() { python3 -I -c 'import json,sys; print(json.load(sys.stdin).get(sys.argv[1]) or "")' "$1"; }
back() { local a=(); [ "$(field mode <<<"$before")" = live ] && a=(--live); stripe switch "$(field account_id <<<"$before")" ${a[@]+"${a[@]}"} >/dev/null 2>&1 || true; }
trap back EXIT
if [ "$mode" = live ]; then stripe switch "$account" --live >/dev/null 2>&1; else stripe switch "$account" >/dev/null 2>&1; fi
now=$(stripe whoami --format json)
[ "$(field account_id <<<"$now")" = "$account" ] && [ "$(field mode <<<"$now")" = "$mode" ] || { echo "The Stripe CLI isn't on $account in $mode mode."; exit 1; }
echo "$(field display_name <<<"$now"), $mode"
python3 -I scripts/stripe.py "$mode" "$site"
