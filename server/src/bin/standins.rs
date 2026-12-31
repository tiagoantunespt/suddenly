//! Stands in for OpenRouter, Stripe and Google, so everything can be tried without keys, a bill or a card.
//! It answers in their shapes, draws with pictures of toys, and lets you pretend to pay and to be anyone.

use std::{
    collections::HashMap,
    io::Cursor,
    path::PathBuf,
    sync::{Arc, Mutex},
    time::Duration,
};

use axum::{
    Json, Router,
    extract::{Form, Path, Query, RawQuery, State},
    http::StatusCode,
    response::{Html, IntoResponse, Redirect, Response},
    routing::{get, post},
};
use base64::{
    Engine,
    engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD},
};
use rsa::{
    PrivateKey,
    pkcs1v15::SigningKey,
    signature::{SignatureEncoding, Signer},
    traits::PublicKeyParts,
};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use suddenly_server::{
    billing::{parse_form, signature},
    config::Plans,
    pages::escape,
};
use time::OffsetDateTime;

#[derive(Default)]
struct Books {
    customers: HashMap<String, String>,
    sessions: HashMap<String, HashMap<String, String>>,
    subscriptions: HashMap<String, Value>,
    products: HashMap<String, Value>,
    prices: Vec<Value>,
    n: u64,
}

impl Books {
    fn id(&mut self, kind: &str) -> String {
        self.n += 1;
        format!("{kind}_standin{}{:x}", self.n, rand::random::<u32>())
    }
}

struct Stand {
    books: Mutex<Books>,
    pictures: Vec<(&'static str, PathBuf)>,
    plans: Plans,
    url: String,
    webhook: String,
    secret: String,
    http: reqwest::Client,
    pace: f64,
    /// What the pretend Google signs with, and who is on their way back from it.
    key: PrivateKey,
    guests: Mutex<HashMap<String, HashMap<String, String>>>,
    /// The next this many drawings fail, for tests.
    trouble: Mutex<u32>,
}

type S = State<Arc<Stand>>;

fn env(name: &str, usual: &str) -> String {
    std::env::var(name)
        .ok()
        .filter(|v| !v.is_empty())
        .unwrap_or(usual.into())
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    dotenvy::dotenv().ok();
    let port = env("STANDINS_PORT", "5403");
    let folder = PathBuf::from(env("STANDIN_PICTURES", "../site/public/photos"));
    let plans: Plans = toml::from_str(&std::fs::read_to_string(env("PLANS", "plans.toml"))?)?;
    let mut books = Books::default();
    for p in plans
        .plans
        .iter()
        .filter(|p| p.month > 0 && env("STANDINS_EMPTY", "").is_empty())
    {
        for (every, amount) in [("month", p.month), ("year", p.year)] {
            let key = format!("suddenly_{}_{every}", p.id);
            books.prices.push(json!({ "id": format!("price_{key}"), "object": "price", "active": true, "lookup_key": key, "unit_amount": amount * 100, "currency": plans.currency, "product": format!("suddenly_{}", p.id), "recurring": { "interval": every } }));
        }
    }
    let stand = Arc::new(Stand {
        books: Mutex::new(books),
        pictures: ["night", "lamp", "startled", "door"]
            .map(|n| (n, folder.join(format!("{n}.webp"))))
            .into(),
        plans,
        url: format!("http://localhost:{port}"),
        webhook: env("WEBHOOK_URL", "http://127.0.0.1:5400/api/stripe/webhook"),
        secret: env("STRIPE_WEBHOOK_SECRET", "whsec_standin"),
        http: reqwest::Client::new(),
        pace: env("STANDINS_PACE", "1").parse()?,
        key: PrivateKey::new(&mut rand::rng(), 2048)?,
        guests: Default::default(),
        trouble: Default::default(),
    });
    let app = Router::new()
        .route("/api/v1/chat/completions", post(write))
        .route("/api/v1/images", post(draw))
        .route(
            "/trouble/{n}",
            post(async |State(s): S, Path(n): Path<u32>| *s.trouble.lock().unwrap() = n),
        )
        .route("/v1/customers", post(customer))
        .route("/v1/products", get(products).post(make_product))
        .route("/v1/products/{id}", post(change_product))
        .route("/v1/prices", get(prices).post(make_price))
        .route("/v1/checkout/sessions", post(session))
        .route("/v1/billing_portal/sessions", post(portal_session))
        .route("/v1/subscriptions/{id}", get(subscription).delete(end))
        .route("/v1/charges/{id}", get(charge))
        .route(
            "/google/.well-known/openid-configuration",
            get(google_about),
        )
        .route("/google/jwks", get(google_keys))
        .route("/google/auth", get(google_page))
        .route("/google/choose", get(google_choose))
        .route("/google/token", post(google_token))
        .route("/pay/{id}", get(pay_page).post(pay))
        .route("/portal/{customer}", get(portal_page).post(portal))
        .layer(axum::extract::DefaultBodyLimit::max(20 << 20))
        .with_state(stand);
    let socket =
        tokio::net::TcpListener::bind(format!("{}:{port}", env("STANDINS_HOST", "127.0.0.1")))
            .await?;
    println!(
        "Stand-ins for OpenRouter, Stripe and Google are at http://localhost:{port}. Nothing here is real."
    );
    axum::serve(socket, app).await?;
    Ok(())
}

// MARK: Google

async fn google_about(State(s): S) -> Json<Value> {
    let at = |p: &str| format!("{}/google{p}", s.url);
    Json(json!({
        "issuer": at(""), "authorization_endpoint": at("/auth"), "token_endpoint": at("/token"), "jwks_uri": at("/jwks"),
        "response_types_supported": ["code"], "subject_types_supported": ["public"], "id_token_signing_alg_values_supported": ["RS256"],
    }))
}

async fn google_keys(State(s): S) -> Json<Value> {
    let part = |b: &[u8]| URL_SAFE_NO_PAD.encode(&b[b.iter().take_while(|x| **x == 0).count()..]);
    Json(
        json!({ "keys": [{ "kty": "RSA", "alg": "RS256", "use": "sig", "kid": "standin", "n": part(&s.key.n().to_be_bytes()), "e": part(&s.key.e().to_be_bytes()) }] }),
    )
}

async fn google_page(Query(q): Query<HashMap<String, String>>) -> Html<String> {
    let kept: String = q
        .iter()
        .map(|(k, v)| {
            format!(
                "<input type=hidden name=\"{}\" value=\"{}\">",
                escape(k),
                escape(v)
            )
        })
        .collect();
    let back = format!(
        "{}?error=access_denied&state={}",
        q.get("redirect_uri")
            .map(String::as_str)
            .unwrap_or_default(),
        q.get("state").map(String::as_str).unwrap_or_default()
    );
    Html(format!(
        "<!doctype html><title>Pretend Google</title>{STYLE}<b class=note>This stands in for Google. Be anyone you like.</b><h1>Choose an account</h1><form action=/google/choose>{kept}<p><input name=email type=email required value=\"reader@gmail.com\" aria-label=Email></p><p><label><input type=checkbox name=foreign value=1> An address Google doesn’t run</label></p><button class=main>Continue</button></form><p><a href=\"{}\">Cancel</a></p>",
        escape(&back)
    ))
}

async fn google_choose(State(s): S, Query(q): Query<HashMap<String, String>>) -> Response {
    let (Some(to), Some(state)) = (q.get("redirect_uri").cloned(), q.get("state").cloned()) else {
        return (StatusCode::BAD_REQUEST, "Nowhere to go back to").into_response();
    };
    let code = format!("standin{:x}", rand::random::<u128>());
    s.guests.lock().unwrap().insert(code.clone(), q);
    Redirect::to(&format!("{to}?code={code}&state={state}")).into_response()
}

async fn google_token(State(s): S, body: String) -> Response {
    let f = parse_form(&body);
    let get = |k: &str| f.get(k).cloned().unwrap_or_default();
    let guest = s.guests.lock().unwrap().remove(&get("code"));
    // Like the real one: a code works once, and only for whoever started.
    let Some(g) = guest.filter(|g| {
        g.get("code_challenge")
            == Some(&URL_SAFE_NO_PAD.encode(Sha256::digest(get("code_verifier"))))
    }) else {
        return (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": "invalid_grant" })),
        )
            .into_response();
    };
    let (email, now) = (
        g["email"].to_lowercase(),
        OffsetDateTime::now_utc().unix_timestamp(),
    );
    let mut claims = json!({
        "iss": format!("{}/google", s.url), "aud": g["client_id"], "sub": hex::encode(&Sha256::digest(&email)[..10]), "iat": now, "exp": now + 3600,
        "nonce": g["nonce"], "email": email, "email_verified": true,
    });
    if !g.contains_key("foreign") {
        claims["hd"] = json!(email.split('@').next_back());
    }
    let text = format!(
        "{}.{}",
        URL_SAFE_NO_PAD.encode(r#"{"alg":"RS256","typ":"JWT","kid":"standin"}"#),
        URL_SAFE_NO_PAD.encode(claims.to_string())
    );
    let mark = SigningKey::<Sha256>::new(s.key.clone()).sign(text.as_bytes());
    Json(json!({ "access_token": "standin", "token_type": "Bearer", "expires_in": 3600, "id_token": format!("{text}.{}", URL_SAFE_NO_PAD.encode(mark.to_bytes())) })).into_response()
}

// MARK: OpenRouter

fn number_before(text: &str, word: &str) -> Option<usize> {
    let at = text.find(word)?;
    text[..at].split_whitespace().last()?.parse().ok()
}

/// The privacy policy says that nobody trains on what we send, so a request that forgets to ask for it gets nothing.
fn may_train(b: &Value) -> Option<Response> {
    (b["provider"]["data_collection"] != "deny").then(|| {
        let why = "This request lets others train on it.";
        (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(json!({ "error": { "message": why } })),
        )
            .into_response()
    })
}

async fn write(State(s): S, Json(b): Json<Value>) -> Response {
    if let Some(no) = may_train(&b) {
        return no;
    }
    let ask = b["messages"]
        .as_array()
        .and_then(|m| m.last())
        .and_then(|m| m["content"].as_str())
        .unwrap_or_default()
        .to_owned();
    if ask.contains("REFUSE") {
        return (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": { "message": "This stand-in was asked to refuse." } })),
        )
            .into_response();
    }
    tokio::time::sleep(Duration::from_secs_f64(1.6 * s.pace)).await;
    let pages = number_before(&ask, " page").unwrap_or(1).clamp(1, 12);
    let panels = number_before(&ask, " panels").unwrap_or(5).clamp(1, 9);
    let line = |kind: &str, speaker: &str, text: &str| json!({ "kind": kind, "speaker": speaker, "text": text, "off_panel": false });
    let story = [
        (
            "Wide shot of a lighthouse at night. CAT sits alone on the sea wall.",
            vec![
                line("caption", "", "An ordinary night."),
                line("thought", "CAT", "Nobody has fed me since *lunch.*"),
            ],
        ),
        (
            "The robot KEEPER stands in the lit doorway of the lighthouse and waves.",
            vec![line("radio", "KEEPER", "Lamp on in three. Two.")],
        ),
        (
            "The lamp of the lighthouse bursts on, light in every direction.",
            vec![line("effect", "", "KLANG")],
        ),
        (
            "Close-up of CAT, startled, eyes wide.",
            vec![line("shout", "CAT", "WARN a cat!")],
        ),
        (
            "KEEPER in the doorway holds out a small bowl.",
            vec![
                line("radio", "KEEPER", "Dinner is also in three."),
                line("whisper", "CAT", "Carry on, then."),
            ],
        ),
        (
            "The lighthouse at night from far away, CAT and KEEPER side by side on the wall.",
            vec![line("caption", "", "A better night.")],
        ),
    ];
    let mut n = 0;
    let pages: Vec<Value> = (0..pages)
        .map(|_| {
            let panels: Vec<Value> = (0..panels)
                .map(|_| {
                    let (d, l) = &story[n % story.len()];
                    n += 1;
                    json!({ "description": d, "lines": l })
                })
                .collect();
            json!({ "panels": panels })
        })
        .collect();
    let answer = json!({ "title": "The Keeper’s Cat", "characters": [{ "name": "CAT", "look": "a small plush cat, black and cream, big yellow eyes, red neckerchief" }, { "name": "KEEPER", "look": "a round mint-green toy robot with a navy cap" }], "pages": pages });
    Json(json!({ "choices": [{ "message": { "role": "assistant", "content": answer.to_string() } }], "usage": { "cost": 0.021 } })).into_response()
}

async fn draw(State(s): S, Json(b): Json<Value>) -> Response {
    if let Some(no) = may_train(&b) {
        return no;
    }
    let prompt = b["prompt"].as_str().unwrap_or_default().to_lowercase();
    // The scene comes first. What everyone looks like comes after, and would match everything.
    let scene = prompt
        .split("characters, who")
        .next()
        .unwrap_or_default()
        .to_owned();
    if scene.contains("refuse") {
        return (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": { "message": "This stand-in was asked to refuse." } })),
        )
            .into_response();
    }
    tokio::time::sleep(Duration::from_secs_f64(1.4 * s.pace)).await;
    {
        let mut t = s.trouble.lock().unwrap();
        if *t > 0 {
            *t -= 1;
            return (
                StatusCode::INTERNAL_SERVER_ERROR,
                Json(json!({ "error": { "message": "trouble" } })),
            )
                .into_response();
        }
    }
    let has = |w: &[&str]| w.iter().any(|w| scene.contains(w));
    let which = if has(&["close-up", "startled", "face"]) {
        2
    } else if has(&["door"]) {
        3
    } else if has(&["bursts", "lamp"]) {
        1
    } else {
        0
    };
    let (w, h) = b["aspect_ratio"]
        .as_str()
        .and_then(|r| r.split_once(':'))
        .and_then(|(a, b)| Some((a.parse::<f64>().ok()?, b.parse::<f64>().ok()?)))
        .unwrap_or((1.0, 1.0));
    let path = s.pictures[which].1.clone();
    let data = tokio::task::spawn_blocking(move || -> anyhow::Result<Vec<u8>> {
        let p = image::open(path)?;
        let (pw, ph) = (p.width() as f64, p.height() as f64);
        let (cw, ch) = if pw / ph > w / h {
            (ph * w / h, ph)
        } else {
            (pw, pw * h / w)
        };
        let mut out = Cursor::new(Vec::new());
        p.crop_imm(
            ((pw - cw) / 2.0) as u32,
            ((ph - ch) / 2.0) as u32,
            cw as u32,
            ch as u32,
        )
        .to_rgb8()
        .write_to(&mut out, image::ImageFormat::Jpeg)?;
        Ok(out.into_inner())
    })
    .await;
    match data {
        Ok(Ok(d)) => Json(
            json!({ "data": [{ "b64_json": STANDARD.encode(d) }], "usage": { "cost": 0.039 } }),
        )
        .into_response(),
        other => (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(json!({ "error": { "message": format!("{:?}", other.map(|r| r.map(|_| ()))) } })),
        )
            .into_response(),
    }
}

// MARK: Stripe

async fn tell(s: &Arc<Stand>, kind: &str, object: Value) {
    let id = s.books.lock().unwrap().id("evt");
    let body = json!({ "id": id, "type": kind, "data": { "object": object } }).to_string();
    let header = signature(
        &s.secret,
        body.as_bytes(),
        OffsetDateTime::now_utc().unix_timestamp(),
    );
    match s
        .http
        .post(&s.webhook)
        .header("Stripe-Signature", header)
        .header("Content-Type", "application/json")
        .body(body)
        .send()
        .await
    {
        Ok(r) if r.status().is_success() => {}
        other => eprintln!(
            "the server didn’t take {kind}: {:?}",
            other.map(|r| r.status())
        ),
    }
}

async fn customer(State(s): S, body: String) -> Json<Value> {
    let mut b = s.books.lock().unwrap();
    let id = b.id("cus");
    b.customers.insert(
        id.clone(),
        parse_form(&body).remove("email").unwrap_or_default(),
    );
    Json(json!({ "id": id, "object": "customer" }))
}

async fn products(State(s): S, RawQuery(q): RawQuery) -> Json<Value> {
    let q = parse_form(&q.unwrap_or_default());
    let b = s.books.lock().unwrap();
    Json(
        json!({ "data": b.products.get(q.get("ids[]").map(String::as_str).unwrap_or_default()).into_iter().collect::<Vec<_>>() }),
    )
}

async fn make_product(State(s): S, body: String) -> Json<Value> {
    let f = parse_form(&body);
    let p = json!(f);
    s.books
        .lock()
        .unwrap()
        .products
        .insert(f["id"].clone(), p.clone());
    Json(p)
}

async fn change_product(Path(id): Path<String>) -> Json<Value> {
    Json(json!({ "id": id }))
}

async fn prices(State(s): S, RawQuery(q): RawQuery) -> Json<Value> {
    let q = parse_form(&q.unwrap_or_default());
    let b = s.books.lock().unwrap();
    Json(
        json!({ "data": b.prices.iter().filter(|p| p["lookup_key"].as_str() == q.get("lookup_keys[]").map(String::as_str)).collect::<Vec<_>>() }),
    )
}

async fn make_price(State(s): S, body: String) -> Json<Value> {
    let f = parse_form(&body);
    let mut b = s.books.lock().unwrap();
    for p in &mut b.prices {
        if p["lookup_key"] == f["lookup_key"].as_str() {
            p["lookup_key"] = Value::Null;
        }
    }
    let p = json!({ "id": b.id("price"), "active": true, "lookup_key": f["lookup_key"], "unit_amount": f["unit_amount"].parse::<u64>().unwrap_or(0), "currency": f["currency"], "product": f["product"], "recurring": { "interval": f["recurring[interval]"] } });
    b.prices.push(p.clone());
    Json(p)
}

async fn session(State(s): S, body: String) -> Json<Value> {
    let mut b = s.books.lock().unwrap();
    let id = b.id("cs");
    b.sessions.insert(id.clone(), parse_form(&body));
    Json(json!({ "id": id, "url": format!("{}/pay/{id}", s.url) }))
}

async fn portal_session(State(s): S, body: String) -> Json<Value> {
    let f = parse_form(&body);
    let mut back = reqwest::Url::parse(&format!("{}/portal/{}", s.url, f["customer"])).unwrap();
    back.query_pairs_mut().append_pair("back", &f["return_url"]);
    Json(json!({ "url": back.as_str() }))
}

async fn subscription(State(s): S, Path(id): Path<String>) -> Response {
    s.books
        .lock()
        .unwrap()
        .subscriptions
        .get(&id)
        .map(|v| Json(v.clone()).into_response())
        .unwrap_or(
            (
                StatusCode::NOT_FOUND,
                Json(json!({ "error": { "message": "No such subscription" } })),
            )
                .into_response(),
        )
}

async fn charge(Path(id): Path<String>) -> Json<Value> {
    Json(json!({ "id": id, "customer": id.trim_start_matches("ch_") }))
}

async fn end(State(s): S, Path(id): Path<String>) -> Json<Value> {
    let v = change(&s, &id, |v| v["status"] = "canceled".into());
    tell(&s, "customer.subscription.deleted", v.clone()).await;
    Json(v)
}

fn change(s: &Stand, id: &str, f: impl FnOnce(&mut Value)) -> Value {
    let mut b = s.books.lock().unwrap();
    let Some(v) = b.subscriptions.get_mut(id) else {
        return Value::Null;
    };
    f(v);
    v.clone()
}

const STYLE: &str = "<style>body{font:17px/1.5 system-ui;max-width:30rem;margin:12vh auto;padding:0 20px;color:#14121a;background:#fdfdff}b.note{display:block;background:#ffd62e;padding:10px 16px;border:2px solid #14121a}button{font:600 16px system-ui;padding:12px 18px;margin:6px 8px 6px 0;border-radius:12px;border:1px solid #0002;background:#fff;cursor:pointer}button.main{background:#14121a;color:#fff}</style>";

fn price(s: &Stand, id: &str) -> Option<Value> {
    s.books
        .lock()
        .unwrap()
        .prices
        .iter()
        .find(|p| p["id"] == id)
        .cloned()
}

fn plan_name(s: &Stand, p: &Value) -> String {
    s.plans
        .plans
        .iter()
        .find(|x| p["product"] == format!("suddenly_{}", x.id))
        .map(|x| x.name.clone())
        .unwrap_or_default()
}

async fn pay_page(State(s): S, Path(id): Path<String>) -> Response {
    let Some(f) = s.books.lock().unwrap().sessions.get(&id).cloned() else {
        return (StatusCode::NOT_FOUND, "No such checkout").into_response();
    };
    let p = price(&s, &f["line_items[0][price]"]).unwrap_or_default();
    Html(format!(
        "<!doctype html><title>Pretend checkout</title>{STYLE}<b class=note>This stands in for Stripe. No card, no money.</b><h1>Suddenly {}</h1><p>${} a {}</p><form method=post><button class=main>Pretend to pay</button></form><p><a href=\"{}\">Go back</a></p>",
        plan_name(&s, &p),
        p["unit_amount"].as_u64().unwrap_or(0) / 100,
        p["recurring"]["interval"].as_str().unwrap_or("month"),
        escape(&f["cancel_url"]),
    ))
    .into_response()
}

async fn pay(State(s): S, Path(id): Path<String>) -> Response {
    let Some(f) = s.books.lock().unwrap().sessions.get(&id).cloned() else {
        return (StatusCode::NOT_FOUND, "No such checkout").into_response();
    };
    let p = price(&s, &f["line_items[0][price]"]).unwrap_or_default();
    let now = OffsetDateTime::now_utc();
    let ends = now
        + time::Duration::days(if p["recurring"]["interval"] == "year" {
            365
        } else {
            30
        });
    let v = {
        let mut b = s.books.lock().unwrap();
        let sub = b.id("sub");
        let v = json!({ "id": sub, "object": "subscription", "customer": f["customer"], "status": "active", "cancel_at_period_end": false, "start_date": now.unix_timestamp(),
            "items": { "data": [{ "price": p, "current_period_start": now.unix_timestamp(), "current_period_end": ends.unix_timestamp() }] } });
        b.subscriptions.insert(sub, v.clone());
        v
    };
    tell(&s, "customer.subscription.created", v.clone()).await;
    tell(&s, "checkout.session.completed", json!({ "id": id, "customer": f["customer"], "subscription": v["id"], "payment_status": "paid" })).await;
    tell(
        &s,
        "invoice.paid",
        json!({ "parent": { "subscription_details": { "subscription": v["id"] } } }),
    )
    .await;
    Redirect::to(&f["success_url"]).into_response()
}

fn current(s: &Stand, customer: &str) -> Option<Value> {
    s.books
        .lock()
        .unwrap()
        .subscriptions
        .values()
        .find(|v| v["customer"] == customer && v["status"] != "canceled")
        .cloned()
}

async fn portal_page(
    State(s): S,
    Path(customer): Path<String>,
    Query(q): Query<HashMap<String, String>>,
) -> Html<String> {
    let back = escape(q.get("back").map(String::as_str).unwrap_or("/"));
    let Some(v) = current(&s, &customer) else {
        return Html(format!(
            "<!doctype html><title>Pretend billing</title>{STYLE}<b class=note>This stands in for Stripe.</b><p>No subscription.</p><a href=\"{back}\">Go back</a>"
        ));
    };
    let now = &v["items"]["data"][0]["price"];
    let button = |d: &str, words: &str| {
        format!(
            "<button name=do value=\"{}\">{}</button>",
            escape(d),
            escape(words)
        )
    };
    let mut switch = String::new();
    for p in s
        .books
        .lock()
        .unwrap()
        .prices
        .iter()
        .filter(|p| p["id"] != now["id"] && p["lookup_key"].is_string())
    {
        switch += &button(
            p["id"].as_str().unwrap_or_default(),
            &format!(
                "Switch to {} (${} a {})",
                plan_name(&s, p),
                p["unit_amount"].as_u64().unwrap_or(0) / 100,
                p["recurring"]["interval"].as_str().unwrap_or("month")
            ),
        );
    }
    let leaving = v["cancel_at_period_end"] == true;
    Html(format!(
        "<!doctype html><title>Pretend billing</title>{STYLE}<b class=note>This stands in for Stripe. No card, no money.</b><h1>Suddenly {}</h1><p>Status: {}{}</p><form method=post action=\"/portal/{customer}\">{switch}<br>{}{}{}{}</form><p><a href=\"{back}\">Go back to Suddenly</a></p>",
        plan_name(&s, now),
        v["status"].as_str().unwrap_or_default(),
        if leaving {
            ", ends when the period does"
        } else {
            ""
        },
        if leaving {
            button("stay", "Stay after all")
        } else {
            button("leave", "Cancel at the end of the period")
        },
        button("fail", "Let a payment fail"),
        button("mend", "Pay after all"),
        button("dispute", "Dispute a payment"),
    ))
}

async fn portal(
    State(s): S,
    Path(customer): Path<String>,
    Form(f): Form<HashMap<String, String>>,
) -> Redirect {
    let what = f.get("do").cloned().unwrap_or_default();
    if let Some(v) = current(&s, &customer) {
        let id = v["id"].as_str().unwrap_or_default().to_owned();
        if what == "dispute" {
            tell(
                &s,
                "charge.dispute.created",
                json!({ "id": "dp_1", "charge": format!("ch_{customer}") }),
            )
            .await;
        } else {
            let to = price(&s, &what);
            let v = change(&s, &id, |v| match what.as_str() {
                "leave" => v["cancel_at_period_end"] = true.into(),
                "stay" => v["cancel_at_period_end"] = false.into(),
                "fail" => v["status"] = "past_due".into(),
                "mend" => v["status"] = "active".into(),
                _ => {
                    if let Some(p) = to {
                        v["items"]["data"][0]["price"] = p;
                    }
                }
            });
            tell(
                &s,
                if what == "fail" {
                    "invoice.payment_failed"
                } else {
                    "customer.subscription.updated"
                },
                if what == "fail" {
                    json!({ "parent": { "subscription_details": { "subscription": id } } })
                } else {
                    v
                },
            )
            .await;
        }
    }
    Redirect::to(&format!(
        "/portal/{customer}?back={}",
        f.get("back")
            .cloned()
            .unwrap_or_else(|| "http://localhost:5404/app/plan".into())
    ))
}
