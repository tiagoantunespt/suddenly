//! Signing in with a code sent by email, sessions, and connecting a Mac. Passwords and Google are next door.

use std::{net::SocketAddr, time::Duration};

use axum::{
    Json,
    extract::{ConnectInfo, FromRequestParts, Path, Request, State},
    http::{HeaderMap, HeaderValue, Method, header, request::Parts},
    middleware::Next,
    response::{IntoResponse, Response},
};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use hmac::{Hmac, KeyInit, Mac};
use rand::RngExt;
use serde::Deserialize;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::sync::Arc;
use uuid::Uuid;

use crate::{
    App, Ctx, Reply, admin, billing, books, counting, files, passwords,
    problem::{Body, Problem, missing, problem},
    visitor,
};

const COOKIE: &str = "suddenly";
/// Letters that can’t be mistaken for one another when read off a screen.
const CLEAR: &[u8] = b"BCDFGHJKLMNPQRSTVWXZ";

/// Someone signed in, in a browser or through a connected Mac.
#[derive(Clone, Copy, Debug)]
pub struct Member {
    pub id: Uuid,
    pub session: Uuid,
}

pub fn sha(data: impl AsRef<[u8]>) -> Vec<u8> {
    Sha256::digest(data).to_vec()
}

pub fn sign(secret: &str, data: &[u8]) -> Vec<u8> {
    let mut mac = Hmac::<Sha256>::new_from_slice(secret.as_bytes()).expect("any length will do");
    mac.update(data);
    mac.finalize().into_bytes().to_vec()
}

pub fn random_token() -> String {
    URL_SAFE_NO_PAD.encode(rand::random::<[u8; 32]>())
}

pub fn crumb<'a>(headers: &'a HeaderMap, name: &str) -> Option<&'a str> {
    headers
        .get_all(header::COOKIE)
        .iter()
        .filter_map(|v| v.to_str().ok())
        .flat_map(|v| v.split(';'))
        .find_map(|c| c.trim().strip_prefix(name)?.strip_prefix('='))
        .filter(|v| !v.is_empty())
}

fn cookie(headers: &HeaderMap) -> Option<&str> {
    crumb(headers, COOKIE)
}

fn bearer(headers: &HeaderMap) -> Option<&str> {
    headers
        .get(header::AUTHORIZATION)?
        .to_str()
        .ok()?
        .strip_prefix("Bearer ")
        .map(str::trim)
}

pub async fn who(app: &App, headers: &HeaderMap) -> Reply<Option<Member>> {
    let Some(token) = bearer(headers).or_else(|| cookie(headers)) else {
        return Ok(None);
    };
    let found: Option<(Uuid, Uuid, bool)> =
        sqlx::query_as("select user_id, id, seen_at < now() - interval '5 minutes' from private.sessions where token_hash = $1 and expires_at > now()").bind(sha(token)).fetch_optional(&app.db).await?;
    let Some((id, session, stale)) = found else {
        return Ok(None);
    };
    if stale {
        sqlx::query("update private.sessions set seen_at = now() where id = $1")
            .bind(session)
            .execute(&app.db)
            .await?;
        counting::active(app, id).await?;
    }
    Ok(Some(Member { id, session }))
}

impl FromRequestParts<Arc<App>> for Member {
    type Rejection = Problem;
    async fn from_request_parts(parts: &mut Parts, app: &Arc<App>) -> Result<Self, Problem> {
        who(app, &parts.headers)
            .await?
            .ok_or_else(|| problem(401, "signed_out", "Sign in first."))
    }
}

/// Where a request came from, as far as limits are concerned.
pub struct From(pub String);

impl FromRequestParts<Arc<App>> for From {
    type Rejection = Problem;
    async fn from_request_parts(parts: &mut Parts, app: &Arc<App>) -> Result<Self, Problem> {
        if app.config.trust_proxy
            && let Some(ip) = visitor::address(&parts.headers)
        {
            return Ok(From(visitor::neighbourhood(ip)));
        }
        Ok(From(
            parts
                .extensions
                .get::<ConnectInfo<SocketAddr>>()
                .map(|c| visitor::neighbourhood(c.0.ip()))
                .unwrap_or_default(),
        ))
    }
}

/// Another site must not be able to act for someone who happens to be signed in here.
pub async fn same_origin(
    State(app): Ctx,
    request: Request,
    next: Next,
) -> Result<Response, Problem> {
    let safe = matches!(
        *request.method(),
        Method::GET | Method::HEAD | Method::OPTIONS
    );
    if !safe && bearer(request.headers()).is_none() && cookie(request.headers()).is_some() {
        let origin = request
            .headers()
            .get(header::ORIGIN)
            .and_then(|v| v.to_str().ok());
        let ours = origin.is_some_and(|o| {
            o == app.config.public_url || app.config.dev_origin.as_deref() == Some(o)
        });
        if !ours {
            return Err(problem(
                403,
                "elsewhere",
                "That request came from another site.",
            ));
        }
    }
    Ok(next.run(request).await)
}

/// A short pass for PostgREST: says who is asking, and is worthless a minute later.
pub fn pass(secret: &str, who: Uuid) -> String {
    let body = json!({ "role": "member", "sub": who, "exp": time::OffsetDateTime::now_utc().unix_timestamp() + 60 });
    let text = format!(
        "{}.{}",
        URL_SAFE_NO_PAD.encode(r#"{"alg":"HS256","typ":"JWT"}"#),
        URL_SAFE_NO_PAD.encode(body.to_string())
    );
    format!(
        "{text}.{}",
        URL_SAFE_NO_PAD.encode(sign(secret, text.as_bytes()))
    )
}

// MARK: Email codes

#[derive(Deserialize)]
pub struct Start {
    email: String,
    /// Only looked at, to say whether it will do.
    password: Option<String>,
}

pub fn tidy(email: &str) -> Reply<String> {
    let e = email.trim().to_lowercase();
    let good = e.len() <= 254
        && !e.contains(|c: char| c.is_whitespace() || c.is_control() || "<>,;\"".contains(c))
        && e.split_once('@').is_some_and(|(a, b)| {
            !a.is_empty()
                && !b.contains('@')
                && b.contains('.')
                && !b.starts_with('.')
                && !b.ends_with('.')
        });
    if good {
        Ok(e)
    } else {
        Err(problem(
            400,
            "bad_email",
            "That doesn’t look like an email address.",
        ))
    }
}

fn seal(app: &App, email: &str, code: &str) -> Vec<u8> {
    sign(
        &app.config.jwt_secret,
        format!("code|{email}|{code}").as_bytes(),
    )
}

pub async fn start(State(app): Ctx, From(ip): From, Body(b): Body<Start>) -> Reply<Json<Value>> {
    let email = tidy(&b.email)?;
    // Better to hear now that it's too weak than after typing in the code.
    if let Some(p) = &b.password {
        passwords::check(p, &email)?;
    }
    app.limits
        .knock(format!("start|{email}"), 5, Duration::from_secs(900))?;
    app.limits.knock(
        format!("start-ip|{ip}"),
        if app.config.dev { 1000 } else { 30 },
        Duration::from_secs(3600),
    )?;
    let code = format!("{:06}", rand::rng().random_range(0..1_000_000));
    sqlx::query("insert into private.codes (email, code_hash, expires_at) values ($1, $2, now() + interval '10 minutes') on conflict (email) do update set code_hash = excluded.code_hash, tries = 0, expires_at = excluded.expires_at")
        .bind(&email)
        .bind(seal(&app, &email, &code))
        .execute(&app.db)
        .await?;
    app.mail.code(&email, &code, b.password.is_some()).await?;
    // On someone’s own Mac there is usually no mail server, and the code has to get to them somehow.
    let shown = (app.config.dev && !app.mail.is_set_up()).then_some(code);
    Ok(Json(json!({ "sent": true, "code": shown })))
}

#[derive(Deserialize)]
pub struct Finish {
    email: String,
    code: String,
    /// Becomes the password, for a new account or instead of a forgotten one. It comes along with the code, and is
    /// never kept waiting for it: otherwise somebody else could have theirs waiting for the owner's code.
    password: Option<String>,
}

/// Checks a code and uses it up.
pub async fn prove(app: &App, email: &str, code: &str) -> Reply<()> {
    let code: String = code.chars().filter(char::is_ascii_digit).collect();
    let wrong = || {
        problem(
            400,
            "wrong_code",
            "That isn’t the code. Check the latest email, or ask for a new one.",
        )
    };
    // Counting the try and reading the code is one step, so many guesses at once don’t get extra tries.
    let row: Option<(Vec<u8>,)> =
        sqlx::query_as("update private.codes set tries = tries + 1 where email = $1 and expires_at > now() and tries < 5 returning code_hash").bind(email).fetch_optional(&app.db).await?;
    let Some((hash,)) = row else {
        return Err(wrong());
    };
    if !bool::from(subtle::ConstantTimeEq::ct_eq(
        hash.as_slice(),
        seal(app, email, &code).as_slice(),
    )) {
        return Err(wrong());
    }
    if sqlx::query("delete from private.codes where email = $1 and code_hash = $2")
        .bind(email)
        .bind(&hash)
        .execute(&app.db)
        .await?
        .rows_affected()
        == 0
    {
        return Err(wrong());
    }
    Ok(())
}

/// The account for an address that has just been proved, and whether it is new.
pub async fn find_or_make(app: &App, email: &str) -> Reply<(Uuid, bool)> {
    Ok(sqlx::query_as("insert into private.users (id, email) values ($1, $2) on conflict (email) do update set email = excluded.email returning id, xmax = 0").bind(Uuid::now_v7()).bind(email).fetch_one(&app.db).await?)
}

pub async fn finish(State(app): Ctx, headers: HeaderMap, Body(b): Body<Finish>) -> Reply<Response> {
    let email = tidy(&b.email)?;
    if let Some(p) = &b.password {
        passwords::check(p, &email)?;
    }
    prove(&app, &email, &b.code).await?;
    let (user, fresh) = find_or_make(&app, &email).await?;
    if let Some(p) = b.password {
        passwords::set(&app, user, p, None, true).await?;
        if !fresh {
            passwords::told(&app, email);
        }
    }
    let token = open_session(&app, user, &headers).await?;
    let (new,): (bool,) =
        sqlx::query_as("select not exists (select 1 from api.profiles where id = $1)")
            .bind(user)
            .fetch_one(&app.db)
            .await?;
    Ok(with_cookie(
        &app,
        Some(&token),
        Json(json!({ "new": new })).into_response(),
    ))
}

/// Which ways in there are besides the code and a password.
pub async fn ways(State(app): Ctx) -> Json<Value> {
    Json(json!({ "google": app.config.google.is_some(), "legal": app.config.legal.is_some() }))
}

/// Codes hold an address, also of people who never came in.
pub async fn forget_old(app: &App) -> Reply<()> {
    for table in ["codes", "pairings", "sessions"] {
        sqlx::query(&format!(
            "delete from private.{table} where expires_at < now()"
        ))
        .execute(&app.db)
        .await?;
    }
    Ok(())
}

pub async fn open_session(app: &App, user: Uuid, headers: &HeaderMap) -> Reply<String> {
    let token = random_token();
    let name = browser(
        headers
            .get(header::USER_AGENT)
            .and_then(|v| v.to_str().ok())
            .unwrap_or_default(),
    );
    sqlx::query("insert into private.sessions (id, user_id, token_hash, kind, name, expires_at) values ($1, $2, $3, 'web', $4, now() + interval '60 days')").bind(Uuid::now_v7()).bind(user).bind(sha(&token)).bind(name).execute(&app.db).await?;
    sqlx::query("delete from private.sessions where user_id = $1 and expires_at < now()")
        .bind(user)
        .execute(&app.db)
        .await?;
    counting::active(app, user).await?;
    Ok(token)
}

fn browser(agent: &str) -> String {
    let what = [
        ("Edg/", "Edge"),
        ("OPR/", "Opera"),
        ("Firefox/", "Firefox"),
        ("Chrome/", "Chrome"),
        ("Safari/", "Safari"),
    ]
    .iter()
    .find(|(k, _)| agent.contains(k))
    .map_or("A browser", |(_, n)| n);
    let system = [
        ("iPhone", "iPhone"),
        ("iPad", "iPad"),
        ("Android", "Android"),
        ("Mac OS X", "Mac"),
        ("Windows", "Windows"),
        ("Linux", "Linux"),
    ]
    .iter()
    .find(|(k, _)| agent.contains(k))
    .map(|(_, n)| n);
    system.map_or(what.to_owned(), |s| format!("{what} on {s}"))
}

pub fn with_cookie(app: &App, token: Option<&str>, mut r: Response) -> Response {
    let secure = if app.config.is_secure() {
        "; Secure"
    } else {
        ""
    };
    let text = match token {
        Some(t) => format!("{COOKIE}={t}; Path=/; HttpOnly; SameSite=Lax; Max-Age=5184000{secure}"),
        None => format!("{COOKIE}=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0{secure}"),
    };
    r.headers_mut().insert(
        header::SET_COOKIE,
        HeaderValue::from_str(&text).expect("a token is plain text"),
    );
    r
}

pub async fn out(State(app): Ctx, member: Member) -> Reply<Response> {
    sqlx::query("delete from private.sessions where id = $1")
        .bind(member.session)
        .execute(&app.db)
        .await?;
    Ok(with_cookie(
        &app,
        None,
        Json(json!({ "out": true })).into_response(),
    ))
}

// MARK: The account

pub async fn me(State(app): Ctx, member: Member) -> Reply<Json<Value>> {
    let (email, password, google): (String, bool, Option<String>) = sqlx::query_as("select u.email, u.password_hash is not null, g.email from private.users u left join private.google g on g.user_id = u.id where u.id = $1").bind(member.id).fetch_one(&app.db).await?;
    let profile: Option<(String, String)> =
        sqlx::query_as("select handle, name from api.profiles where id = $1")
            .bind(member.id)
            .fetch_optional(&app.db)
            .await?;
    let allowance = billing::allowance(&app, member.id).await?;
    let used = files::storage(&app, member.id).await?;
    Ok(Json(json!({
        "id": member.id,
        "session": member.session,
        "email": email,
        "password": password,
        "google": google,
        "profile": profile.map(|(handle, name)| json!({ "handle": handle, "name": name, "url": format!("{}/@{handle}", app.config.public_url) })),
        "allowance": allowance,
        "storage": { "used": used, "most": allowance.plan.storage_mb * 1_000_000 },
        "sharing": { "used": books::shared(&app.db, member.id).await?, "most": allowance.plan.published },
        "drawing": app.config.openrouter_key.is_some(),
        "selling": app.config.stripe_key.is_some(),
        "legal": app.config.legal.is_some(),
        "admin": admin::is_admin(&app, &member).await?,
    })))
}

/// Names that would let someone pass for us, or that the development server uses.
const RESERVED: &[&str] = &[
    "suddenly",
    "admin",
    "administrator",
    "root",
    "support",
    "help",
    "helpdesk",
    "team",
    "staff",
    "official",
    "security",
    "billing",
    "abuse",
    "legal",
    "press",
    "info",
    "contact",
    "mail",
    "www",
    "api",
    "app",
    "about",
    "blog",
    "news",
    "status",
    "login",
    "signin",
    "signup",
    "account",
    "settings",
    "me",
    "you",
    "everyone",
    "anonymous",
    "null",
    "undefined",
    "vite",
    "fs",
    "id",
    "react-refresh",
];

#[derive(Deserialize)]
pub struct Claim {
    handle: String,
    name: String,
}

pub fn check_handle(h: &str) -> Reply<()> {
    let ok = (3..=30).contains(&h.len())
        && h.bytes()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-')
        && !h.starts_with('-')
        && !h.ends_with('-')
        && !h.contains("--");
    if !ok {
        return Err(problem(
            400,
            "bad_handle",
            "Use 3 to 30 small letters, numbers and single dashes.",
        ));
    }
    if RESERVED.contains(&h) {
        return Err(problem(409, "taken", "That address isn’t available."));
    }
    Ok(())
}

/// Picks an address, the first time or later. Old addresses stop working, and the web app says so.
pub async fn claim(State(app): Ctx, member: Member, Body(b): Body<Claim>) -> Reply<Json<Value>> {
    let handle = b.handle.trim().to_lowercase();
    check_handle(&handle)?;
    let name = b.name.trim();
    if name.is_empty() || name.chars().count() > 60 {
        return Err(problem(400, "bad_name", "Use a name of up to 60 letters."));
    }
    let r = sqlx::query("insert into api.profiles (id, handle, name) values ($1, $2, $3) on conflict (id) do update set handle = excluded.handle, name = excluded.name").bind(member.id).bind(&handle).bind(name).execute(&app.db).await;
    if let Err(sqlx::Error::Database(e)) = &r
        && e.is_unique_violation()
    {
        return Err(problem(409, "taken", "Someone already has that address."));
    }
    r?;
    sqlx::query("insert into api.sites (owner) values ($1) on conflict do nothing")
        .bind(member.id)
        .execute(&app.db)
        .await?;
    Ok(Json(json!({ "handle": handle, "name": name })))
}

pub async fn free(
    State(app): Ctx,
    member: Member,
    Path(handle): Path<String>,
) -> Reply<Json<Value>> {
    if let Err(p) = check_handle(&handle) {
        return Ok(Json(json!({ "free": false, "why": p.message })));
    }
    let (taken,): (bool,) =
        sqlx::query_as("select exists (select 1 from api.profiles where handle = $1 and id <> $2)")
            .bind(&handle)
            .bind(member.id)
            .fetch_one(&app.db)
            .await?;
    Ok(Json(
        json!({ "free": !taken, "why": taken.then_some("Someone already has that address.") }),
    ))
}

/// Everything goes: books, page, pictures, sessions. A running subscription is ended first, so nobody pays for an account that is gone.
pub async fn close(State(app): Ctx, member: Member) -> Reply<Response> {
    billing::end_now(&app, member.id).await?;
    sqlx::query("delete from private.users where id = $1")
        .bind(member.id)
        .execute(&app.db)
        .await?;
    app.leaving.notify_one();
    Ok(with_cookie(
        &app,
        None,
        Json(json!({ "closed": true })).into_response(),
    ))
}

pub async fn drop_session(
    State(app): Ctx,
    member: Member,
    Path(id): Path<Uuid>,
) -> Reply<Json<Value>> {
    sqlx::query("delete from private.sessions where id = $1 and user_id = $2")
        .bind(id)
        .bind(member.id)
        .execute(&app.db)
        .await?;
    Ok(Json(json!({ "gone": true })))
}

// MARK: Connecting a Mac
//
// The Mac asks for a pair of codes and opens the browser. The person signed in there checks that both show
// the same short code and says yes. The Mac, which has been asking every couple of seconds, gets its token.

#[derive(Deserialize)]
pub struct Device {
    #[serde(default)]
    name: String,
}

pub async fn pair(State(app): Ctx, From(ip): From, Body(b): Body<Device>) -> Reply<Json<Value>> {
    app.limits
        .knock(format!("pair|{ip}"), 30, Duration::from_secs(3600))?;
    let short = {
        let mut dice = rand::rng();
        let mut half = || {
            (0..4)
                .map(|_| CLEAR[dice.random_range(0..CLEAR.len())] as char)
                .collect::<String>()
        };
        format!("{}-{}", half(), half())
    };
    let device = random_token();
    let name: String = b
        .name
        .trim()
        .chars()
        .filter(|c| !c.is_control())
        .take(60)
        .collect();
    sqlx::query("delete from private.pairings where expires_at < now()")
        .execute(&app.db)
        .await?;
    sqlx::query("insert into private.pairings (user_code, device_hash, name, expires_at) values ($1, $2, $3, now() + interval '10 minutes')").bind(&short).bind(sha(&device)).bind(if name.is_empty() { "A Mac" } else { &name }).execute(&app.db).await?;
    let base = app
        .config
        .dev_origin
        .as_deref()
        .unwrap_or(&app.config.public_url);
    Ok(Json(
        json!({ "device_code": device, "user_code": short, "url": format!("{base}/connect?code={short}"), "interval": 2, "expires_in": 600 }),
    ))
}

pub async fn pairing(
    State(app): Ctx,
    member: Member,
    Path(code): Path<String>,
) -> Reply<Json<Value>> {
    app.limits.knock(
        format!("pairing|{}", member.id),
        60,
        Duration::from_secs(600),
    )?;
    let row: Option<(String, bool)> = sqlx::query_as("select name, user_id is not null from private.pairings where user_code = $1 and expires_at > now()").bind(code.to_uppercase()).fetch_optional(&app.db).await?;
    let (name, done) = row.ok_or_else(|| {
        problem(
            404,
            "expired",
            "This code has run out. Press Connect in Suddenly on your Mac to get a new one.",
        )
    })?;
    Ok(Json(json!({ "name": name, "done": done })))
}

pub async fn approve(
    State(app): Ctx,
    member: Member,
    Path(code): Path<String>,
) -> Reply<Json<Value>> {
    app.limits.knock(
        format!("pairing|{}", member.id),
        60,
        Duration::from_secs(600),
    )?;
    let r = sqlx::query("update private.pairings set user_id = $2 where user_code = $1 and expires_at > now() and user_id is null").bind(code.to_uppercase()).bind(member.id).execute(&app.db).await?;
    if r.rows_affected() == 0 {
        return Err(problem(
            404,
            "expired",
            "This code has run out. Press Connect in Suddenly on your Mac to get a new one.",
        ));
    }
    Ok(Json(json!({ "done": true })))
}

#[derive(Deserialize)]
pub struct Collect {
    device_code: String,
}

pub async fn collect(State(app): Ctx, Body(b): Body<Collect>) -> Reply<Json<Value>> {
    let hash = sha(&b.device_code);
    let row: Option<(Option<Uuid>,)> = sqlx::query_as(
        "select user_id from private.pairings where device_hash = $1 and expires_at > now()",
    )
    .bind(&hash)
    .fetch_optional(&app.db)
    .await?;
    match row {
        None => Err(problem(
            410,
            "expired",
            "The code ran out before it was used. Try connecting again.",
        )),
        Some((None,)) => Ok(Json(json!({ "waiting": true }))),
        Some((Some(user),)) => {
            let row: Option<(String,)> = sqlx::query_as(
                "delete from private.pairings where device_hash = $1 returning name",
            )
            .bind(&hash)
            .fetch_optional(&app.db)
            .await?;
            let (name,) = row.ok_or_else(|| missing("That code"))?;
            let token = format!("sdl_{}", random_token());
            sqlx::query("insert into private.sessions (id, user_id, token_hash, kind, name, expires_at) values ($1, $2, $3, 'mac', $4, now() + interval '400 days')").bind(Uuid::now_v7()).bind(user).bind(sha(&token)).bind(name).execute(&app.db).await?;
            counting::active(&app, user).await?;
            Ok(Json(json!({ "token": token })))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn emails_are_tidied_or_refused() {
        assert_eq!(tidy(" Cat@Example.COM ").unwrap(), "cat@example.com");
        for bad in [
            "",
            "cat",
            "cat@",
            "@x.com",
            "a@b",
            "a b@c.com",
            "a@b@c.com",
            "a@.com",
            "a@b.",
            "Cat <a@b.com>",
        ] {
            assert!(tidy(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn handles_are_safe_in_addresses() {
        for good in ["cat", "the-keeper", "a1b", "2026-comics"] {
            assert!(check_handle(good).is_ok(), "{good}");
        }
        for bad in [
            "ab", "-cat", "cat-", "the--cat", "Cat", "cat.com", "cat/dog", "admin", "gato_", "ação",
        ] {
            assert!(check_handle(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn finds_the_cookie_among_others() {
        let mut h = HeaderMap::new();
        h.insert(
            header::COOKIE,
            "suddenly_theme=dark; suddenly=abc; other=1"
                .parse()
                .unwrap(),
        );
        assert_eq!(cookie(&h), Some("abc"));
        h.insert(header::COOKIE, "xsuddenly=abc".parse().unwrap());
        assert_eq!(cookie(&h), None);
    }
}
