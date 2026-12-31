"""What scripts/stripe.sh does once the CLI is on the right account. Secrets Stripe sends back are never printed."""
import json, pathlib, re, subprocess, sys

mode, site = sys.argv[1], sys.argv[2].rstrip("/")
here = pathlib.Path(__file__).resolve().parent.parent
VERSION = re.search(r'const VERSION: &str = "([^"]+)"', (here / "server/src/billing.rs").read_text())[1]
EVENTS = re.findall(r'"([^"]+)"', re.search(r"pub const EVENTS: &\[&str\] = &\[(.*?)\];", (here / "server/src/billing.rs").read_text(), re.S)[1])


def ask(verb, path, form=()):
    args = ["stripe", verb, f"/v1/{path}", "-v", VERSION, *(["--live"] if mode == "live" else []), *(x for k, v in form for x in ("-d", f"{k}={v}"))]
    if verb == "delete": args.append("--confirm")
    r = subprocess.run(args, capture_output=True, text=True)
    try: out = json.loads(r.stdout)
    except ValueError: sys.exit(f"{verb} {path}: {(r.stderr or r.stdout).strip()[:500]}")
    if "error" in out: sys.exit(f"{verb} {path}: {out['error'].get('message')}")
    if out.get("livemode") not in (None, mode == "live"): sys.exit("That was the wrong mode.")
    return out


# The plans, as the server reads them.
text = (here / "server/plans.toml").read_text()
currency = re.search(r'^currency = "(\w+)"', text, re.M)[1]
plans = [{k: a or b for k, a, b in re.findall(r'^(\w+) = (?:"(.*)"|(\S+))$', block, re.M)} for block in text.split("[[plans]]")[1:]]
plans = [p for p in plans if int(p["month"])]

sold = []
for p in plans:
    product, words = f"suddenly_{p['id']}", [("name", f"Suddenly {p['name']}"), ("description", p["words"])]
    known = ask("get", "products", [("ids[]", product)])["data"]
    if not known: ask("post", "products", [("id", product), *words])
    elif any(known[0][k] != v for k, v in words): ask("post", f"products/{product}", words)
    prices = []
    for every in ("month", "year"):
        key, cents = f"suddenly_{p['id']}_{every}", int(p[every]) * 100
        old = ask("get", "prices", [("lookup_keys[]", key), ("active", "true")])["data"]
        right = old and (old[0]["unit_amount"], old[0]["currency"], old[0]["recurring"]["interval"]) == (cents, currency, every)
        price = old[0] if right else ask("post", "prices", [("product", product), ("currency", currency), ("unit_amount", cents), ("recurring[interval]", every), ("lookup_key", key), ("transfer_lookup_key", "true")])
        prices.append(price["id"])
        print(f"  {key}: {p[every]} {currency}, {'as it was' if right else 'new'}")
    sold.append((product, prices))

# The portal. Moving up is paid at once. Moving down waits for the end of the month or year that is paid for,
# so nobody draws a bigger plan's pictures and then gets the money back.
form = [("business_profile[headline]", "Your Suddenly plan"), ("metadata[app]", "suddenly"),
        ("features[customer_update][enabled]", "true"), *(("features[customer_update][allowed_updates][]", x) for x in ("name", "address", "tax_id")),
        ("features[invoice_history][enabled]", "true"), ("features[payment_method_update][enabled]", "true"),
        ("features[subscription_cancel][enabled]", "true"), ("features[subscription_cancel][mode]", "at_period_end"),
        ("features[subscription_update][enabled]", "true"), ("features[subscription_update][default_allowed_updates][]", "price"), ("features[subscription_update][proration_behavior]", "always_invoice"),
        ("features[subscription_update][schedule_at_period_end][conditions][0][type]", "decreasing_item_amount"), ("features[subscription_update][schedule_at_period_end][conditions][1][type]", "shortening_interval")]
for i, (product, prices) in enumerate(sold):
    form += [(f"features[subscription_update][products][{i}][product]", product), *((f"features[subscription_update][products][{i}][prices][]", x) for x in prices)]
if site: form.append(("default_return_url", f"{site}/app/plan"))
old = [c for c in ask("get", "billing_portal/configurations", [("active", "true"), ("limit", "100")])["data"] if c["metadata"].get("app") == "suddenly"]
portal = ask("post", "billing_portal/configurations" + (f"/{old[0]['id']}" if old else ""), form)
print(f"  portal: {portal['id']}, {'updated' if old else 'new'}{', the default' if portal['is_default'] else ''}")

if site:
    url = f"{site}/api/stripe/webhook"
    old = [w for w in ask("get", "webhook_endpoints", [("limit", "100")])["data"] if w["url"] == url]
    events = [("enabled_events[]", e) for e in EVENTS]
    if old and old[0]["api_version"] not in (None, VERSION): sys.exit(f"The webhook for {url} speaks {old[0]['api_version']}, not {VERSION}. Delete it in Stripe and run this again.")
    if old: ask("post", f"webhook_endpoints/{old[0]['id']}", events)
    else: old = [ask("post", "webhook_endpoints", [("url", url), ("api_version", VERSION), ("description", "Suddenly"), *events])]
    print(f"  webhook: {old[0]['id']} to {url}, {len(events)} events. Its secret is in Stripe's dashboard, for STRIPE_WEBHOOK_SECRET.")
