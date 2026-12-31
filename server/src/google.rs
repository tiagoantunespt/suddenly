//! Signing in with Google, and connecting it to an account. The `openidconnect` library does the checking.

use std::{
    pin::Pin,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

use anyhow::Context;
use axum::{
    extract::{Query, State},
    http::{HeaderMap, HeaderValue, header},
    response::{IntoResponse, Redirect, Response},
};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use openidconnect::{
    AsyncHttpClient, AuthorizationCode, ClientId, ClientSecret, CsrfToken, EndpointMaybeSet,
    EndpointNotSet, EndpointSet, HttpRequest, HttpResponse, IssuerUrl, Nonce, PkceCodeChallenge,
    PkceCodeVerifier, RedirectUrl, Scope, TokenResponse,
    core::{CoreAuthenticationFlow, CoreClient, CoreProviderMetadata},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use uuid::Uuid;

use crate::{
    App, Ctx, Reply,
    auth::{self, From, Member, crumb, random_token, sign, tidy, who},
    billing::home,
    config::Config,
    mail,
};

/// Remembers who is on their way to Google and back. Only this browser has it.
const TRIP: &str = "suddenly_trip";

type Client = CoreClient<
    EndpointSet,
    EndpointNotSet,
    EndpointNotSet,
    EndpointNotSet,
    EndpointMaybeSet,
    EndpointMaybeSet,
>;

/// The library's way of asking, over the HTTP client the rest of the server uses.
struct Http(reqwest::Client);

impl<'c> AsyncHttpClient<'c> for Http {
    type Error = Lost;
    type Future = Pin<Box<dyn Future<Output = Result<HttpResponse, Lost>> + Send + 'c>>;
    fn call(&'c self, ask: HttpRequest) -> Self::Future {
        Box::pin(async move {
            let answer = self.0.execute(ask.try_into()?).await?;
            let mut out = HttpResponse::new(Vec::new());
            *out.status_mut() = answer.status();
            *out.headers_mut() = answer.headers().clone();
            *out.body_mut() = answer.bytes().await?.to_vec();
            Ok(out)
        })
    }
}

pub struct Google {
    http: Http,
    /// Google's addresses and keys, fetched once an hour.
    known: Mutex<Option<(Instant, CoreProviderMetadata)>>,
}

impl Google {
    pub fn new() -> anyhow::Result<Google> {
        // The library asks for a client that follows no redirects.
        Ok(Google {
            http: Http(
                reqwest::Client::builder()
                    .redirect(reqwest::redirect::Policy::none())
                    .timeout(Duration::from_secs(10))
                    .build()?,
            ),
            known: Default::default(),
        })
    }

    async fn client(&self, c: &Config) -> anyhow::Result<Client> {
        let (id, secret) = c
            .google
            .clone()
            .context("GOOGLE_CLIENT_ID or GOOGLE_CLIENT_SECRET is missing")?;
        let known = self
            .known
            .lock()
            .unwrap()
            .as_ref()
            .filter(|k| k.0.elapsed() < Duration::from_secs(3600))
            .map(|k| k.1.clone());
        let about = match known {
            Some(k) => k,
            None => {
                let fresh = CoreProviderMetadata::discover_async(
                    IssuerUrl::new(c.google_url.clone())?,
                    &self.http,
                )
                .await?;
                *self.known.lock().unwrap() = Some((Instant::now(), fresh.clone()));
                fresh
            }
        };
        Ok(CoreClient::from_provider_metadata(
            about,
            ClientId::new(id),
            Some(ClientSecret::new(secret)),
        )
        .set_redirect_uri(RedirectUrl::new(format!(
            "{}/api/auth/google/back",
            c.public_url
        ))?))
    }
}

#[derive(Debug)]
struct Lost(reqwest::Error);
impl std::fmt::Display for Lost {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        write!(f, "{}", self.0)
    }
}
impl std::error::Error for Lost {}
impl std::convert::From<reqwest::Error> for Lost {
    fn from(e: reqwest::Error) -> Self {
        Lost(e)
    }
}

#[derive(Serialize, Deserialize)]
struct Trip {
    state: String,
    nonce: String,
    verifier: String,
    then: String,
    /// Set when someone signed in wants to connect Google to their account.
    who: Option<Uuid>,
    until: i64,
}

impl Trip {
    fn seal(&self, secret: &str) -> anyhow::Result<String> {
        let body = URL_SAFE_NO_PAD.encode(serde_json::to_vec(self)?);
        let mark = URL_SAFE_NO_PAD.encode(sign(secret, format!("google|{body}").as_bytes()));
        Ok(format!("{body}.{mark}"))
    }

    fn open(secret: &str, sealed: &str, now: i64) -> Option<Trip> {
        let (body, mark) = sealed.split_once('.')?;
        if !same(
            &URL_SAFE_NO_PAD.decode(mark).ok()?,
            &sign(secret, format!("google|{body}").as_bytes()),
        ) {
            return None;
        }
        serde_json::from_slice::<Trip>(&URL_SAFE_NO_PAD.decode(body).ok()?)
            .ok()
            .filter(|t| t.until > now)
    }
}

fn same(a: &[u8], b: &[u8]) -> bool {
    subtle::ConstantTimeEq::ct_eq(a, b).into()
}

/// Only ever sends people on to our own screens.
fn inside(then: &str) -> &str {
    let ours = ["/app", "/connect", "/admin"].iter().any(|p| {
        then.strip_prefix(p)
            .is_some_and(|rest| rest.is_empty() || rest.starts_with(['/', '?']))
    });
    if ours && !then.contains(['\\', '\r', '\n']) {
        then
    } else {
        "/app"
    }
}

/// Back to a screen of ours, forgetting the trip.
fn land(app: &App, to: &str, token: Option<&str>) -> Response {
    let mut r = Redirect::to(&format!("{}{to}", home(&app.config))).into_response();
    if let Some(t) = token {
        r = auth::with_cookie(app, Some(t), r);
    }
    r.headers_mut()
        .append(header::SET_COOKIE, trip_cookie(app, "", 0));
    r
}

fn trip_cookie(app: &App, value: &str, age: u32) -> HeaderValue {
    let secure = if app.config.is_secure() {
        "; Secure"
    } else {
        ""
    };
    HeaderValue::from_str(&format!(
        "{TRIP}={value}; Path=/api/auth/google; HttpOnly; SameSite=Lax; Max-Age={age}{secure}"
    ))
    .expect("sealed trips are plain text")
}

/// To the screen they came from, which says what went wrong.
fn sorry(app: &App, connecting: bool, then: &str, what: &str) -> Response {
    let to = if connecting {
        "/app/settings"
    } else if then.starts_with("/connect") {
        then
    } else {
        "/signin"
    };
    land(
        app,
        &format!(
            "{to}{}oops={what}",
            if to.contains('?') { "&" } else { "?" }
        ),
        None,
    )
}

fn now() -> i64 {
    time::OffsetDateTime::now_utc().unix_timestamp()
}

#[derive(Deserialize)]
pub struct Go {
    #[serde(default)]
    then: String,
    connect: Option<String>,
}

pub async fn go(
    State(app): Ctx,
    From(ip): From,
    headers: HeaderMap,
    Query(q): Query<Go>,
) -> Reply<Response> {
    app.limits.knock(
        format!("google|{ip}"),
        if app.config.dev { 1000 } else { 60 },
        Duration::from_secs(3600),
    )?;
    let (then, connecting) = (inside(&q.then), q.connect.is_some());
    let member = if connecting {
        who(&app, &headers).await?
    } else {
        None
    };
    if connecting && member.is_none() {
        return Ok(land(&app, "/signin", None));
    }
    let client = match app.google.client(&app.config).await {
        Ok(c) => c,
        Err(e) => {
            tracing::error!("google: {e:#}");
            return Ok(sorry(&app, connecting, then, "google"));
        }
    };
    let (challenge, verifier) = PkceCodeChallenge::new_random_sha256();
    let trip = Trip {
        state: random_token(),
        nonce: random_token(),
        verifier: verifier.secret().clone(),
        then: then.to_owned(),
        who: member.map(|m| m.id),
        until: now() + 600,
    };
    let (state, nonce) = (trip.state.clone(), trip.nonce.clone());
    let (url, _, _) = client
        .authorize_url(
            CoreAuthenticationFlow::AuthorizationCode,
            move || CsrfToken::new(state.clone()),
            move || Nonce::new(nonce.clone()),
        )
        .add_scope(Scope::new("email".into()))
        .set_pkce_challenge(challenge)
        .add_extra_param("prompt", "select_account")
        .url();
    let mut r = Redirect::to(url.as_str()).into_response();
    r.headers_mut().append(
        header::SET_COOKIE,
        trip_cookie(&app, &trip.seal(&app.config.jwt_secret)?, 600),
    );
    Ok(r)
}

#[derive(Deserialize)]
pub struct Back {
    #[serde(default)]
    state: String,
    #[serde(default)]
    code: String,
    #[serde(default)]
    error: String,
}

struct Someone {
    subject: String,
    email: String,
    /// Whether Google can say today that the address is theirs. For addresses it doesn't run, it only checked once.
    vouched: bool,
}

async fn ask(app: &App, code: String, trip: &Trip) -> anyhow::Result<Someone> {
    let client = app.google.client(&app.config).await?;
    let answer = client
        .exchange_code(AuthorizationCode::new(code))?
        .set_pkce_verifier(PkceCodeVerifier::new(trip.verifier.clone()))
        .request_async(&app.google.http)
        .await?;
    let token = answer.id_token().context("Google sent no ID token")?;
    // Checks the signature, who made it, who it is for, its age and that it answers this very trip.
    let claims = token.claims(&client.id_token_verifier(), &Nonce::new(trip.nonce.clone()))?;
    let email = tidy(claims.email().map(|e| e.as_str()).unwrap_or_default())
        .map_err(|p| anyhow::anyhow!(p.message))?;
    // `hd` says it's an organization's address that Google runs. The library doesn't know that one; the token is checked by now.
    let text = token.to_string();
    let all: Value = serde_json::from_slice(
        &URL_SAFE_NO_PAD.decode(text.split('.').nth(1).unwrap_or_default())?,
    )?;
    let vouched = claims.email_verified() == Some(true)
        && (email.ends_with("@gmail.com") || all["hd"].as_str().is_some_and(|h| !h.is_empty()));
    Ok(Someone {
        subject: claims.subject().to_string(),
        email,
        vouched,
    })
}

pub async fn back(State(app): Ctx, headers: HeaderMap, Query(q): Query<Back>) -> Reply<Response> {
    let Some(trip) = crumb(&headers, TRIP)
        .and_then(|c| Trip::open(&app.config.jwt_secret, c, now()))
        .filter(|t| same(t.state.as_bytes(), q.state.as_bytes()))
    else {
        return Ok(sorry(&app, false, "", "google"));
    };
    let connecting = trip.who.is_some();
    if !q.error.is_empty() {
        let what = if q.error == "access_denied" {
            "google-no"
        } else {
            "google"
        };
        return Ok(sorry(&app, connecting, &trip.then, what));
    }
    let someone = match ask(&app, q.code, &trip).await {
        Ok(s) => s,
        Err(e) => {
            tracing::error!("google: {e:#}");
            return Ok(sorry(&app, connecting, &trip.then, "google"));
        }
    };
    let known: Option<(Uuid,)> =
        sqlx::query_as("select user_id from private.google where subject = $1")
            .bind(&someone.subject)
            .fetch_optional(&app.db)
            .await?;

    if let Some(user) = trip.who {
        // Still the same person as when they left.
        if who(&app, &headers).await?.is_none_or(|m| m.id != user) {
            return Ok(land(&app, "/signin", None));
        }
        match known {
            Some((other,)) if other != user => return Ok(sorry(&app, true, "", "google-taken")),
            Some(_) => {}
            None => {
                sqlx::query("insert into private.google (subject, user_id, email) values ($1, $2, $3) on conflict (user_id) do update set subject = excluded.subject, email = excluded.email, created_at = now()").bind(&someone.subject).bind(user).bind(&someone.email).execute(&app.db).await?;
                tell(&app, user, &someone.email).await?;
            }
        }
        return Ok(land(&app, &trip.then, None));
    }

    let user = match known {
        Some((user,)) => user,
        None if !someone.vouched => return Ok(sorry(&app, false, &trip.then, "google-vouch")),
        None => {
            // Both sides have proved the address, so it's the same person.
            let (user, new) = auth::find_or_make(&app, &someone.email).await?;
            let made = sqlx::query("insert into private.google (subject, user_id, email) values ($1, $2, $3) on conflict do nothing").bind(&someone.subject).bind(user).bind(&someone.email).execute(&app.db).await?;
            if made.rows_affected() == 0 {
                return Ok(sorry(&app, false, &trip.then, "google-vouch"));
            }
            if !new {
                tell(&app, user, &someone.email).await?;
            }
            user
        }
    };
    let token = auth::open_session(&app, user, &headers).await?;
    Ok(land(&app, &trip.then, Some(&token)))
}

async fn tell(app: &Arc<App>, user: Uuid, google: &str) -> Reply<()> {
    let (email,): (String,) = sqlx::query_as("select email from private.users where id = $1")
        .bind(user)
        .fetch_one(&app.db)
        .await?;
    mail::tell(
        app,
        email,
        "Google can now sign in to your Suddenly account",
        format!("The Google account {google} was connected to your Suddenly account."),
    );
    Ok(())
}

pub async fn part(State(app): Ctx, member: Member) -> Reply<axum::Json<Value>> {
    sqlx::query("delete from private.google where user_id = $1")
        .bind(member.id)
        .execute(&app.db)
        .await?;
    Ok(axum::Json(json!({ "gone": true })))
}

#[test]
fn only_our_own_screens() {
    for good in ["/app", "/admin", "/app/settings", "/connect?code=ABCD-EFGH"] {
        assert_eq!(inside(good), good);
    }
    for bad in [
        "",
        "https://evil.example",
        "//evil.example",
        "/apple",
        "/administrator",
        "/app\\@evil.example",
        "/api/auth/out",
        "app",
        "/app\r\nX: y",
    ] {
        assert_eq!(inside(bad), "/app", "{bad}");
    }
}

#[test]
fn trips_cannot_be_made_up_or_kept() {
    let trip = Trip {
        state: "s".into(),
        nonce: "n".into(),
        verifier: "v".into(),
        then: "/app".into(),
        who: None,
        until: 100,
    };
    let sealed = trip.seal("secret").unwrap();
    assert_eq!(Trip::open("secret", &sealed, 99).unwrap().state, "s");
    assert!(Trip::open("secret", &sealed, 100).is_none(), "too late");
    assert!(Trip::open("other", &sealed, 99).is_none());
    let (_, mark) = sealed.split_once('.').unwrap();
    let forged = URL_SAFE_NO_PAD.encode(
        serde_json::to_vec(&Trip {
            who: Some(Uuid::nil()),
            ..trip
        })
        .unwrap(),
    );
    assert!(Trip::open("secret", &format!("{forged}.{mark}"), 99).is_none());
}
