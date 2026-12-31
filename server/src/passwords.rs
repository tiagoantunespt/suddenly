//! Passwords, for those who want one. RustCrypto's `password-auth` keeps them as Argon2id hashes.

use std::{sync::LazyLock, time::Duration};

use axum::{Json, extract::State, http::HeaderMap, response::Response};
use serde::Deserialize;
use serde_json::{Value, json};
use uuid::Uuid;

use crate::{
    App, Ctx, Reply,
    auth::{From, Member, open_session, prove, tidy, with_cookie},
    mail,
    problem::{Body, problem},
};

/// Compared with when there is no such account, so that takes as long as a wrong password.
static NOBODY: LazyLock<String> =
    LazyLock::new(|| password_auth::generate_hash("nobody has this password"));

/// Long enough and not one of those everybody tries first.
pub fn check(password: &str, email: &str) -> Reply<()> {
    let n = password.chars().count();
    if n < 8 {
        return Err(problem(400, "weak", "Use at least 8 characters."));
    }
    if n > 200 {
        return Err(problem(400, "weak", "Use at most 200 characters."));
    }
    let start: String = password.chars().take(72).collect();
    let near: Vec<&str> = email
        .split(['@', '.', '+', '-', '_'])
        .chain([email, "suddenly"])
        .filter(|w| w.len() > 2)
        .collect();
    if u8::from(zxcvbn::zxcvbn(&start, &near).score()) < 3 {
        return Err(problem(
            400,
            "weak",
            "That one is easy to guess. Try three or four words that don’t belong together.",
        ));
    }
    Ok(())
}

/// Hashing takes a lot of memory on purpose, so only a few at once.
async fn hash(app: &App, password: String) -> Reply<String> {
    let _turn = app.locksmith.acquire().await.map_err(anyhow::Error::from)?;
    Ok(tokio::task::spawn_blocking(move || password_auth::generate_hash(password)).await?)
}

async fn fits(app: &App, password: String, hash: Option<String>) -> Reply<bool> {
    if password.len() > 1000 {
        return Ok(false);
    }
    let _turn = app.locksmith.acquire().await.map_err(anyhow::Error::from)?;
    Ok(tokio::task::spawn_blocking(move || {
        password_auth::verify_password(password, hash.as_deref().unwrap_or(&NOBODY)).is_ok()
            && hash.is_some()
    })
    .await?)
}

/// Sets a password and, if there was one before, signs out everything but `keep`: whoever knew the old one is out.
pub async fn set(
    app: &App,
    user: Uuid,
    password: String,
    keep: Option<Uuid>,
    always_sign_out: bool,
) -> Reply<()> {
    let hash = hash(app, password).await?;
    let mut t = app.db.begin().await?;
    let (had,): (bool,) = sqlx::query_as(
        "select password_hash is not null from private.users where id = $1 for update",
    )
    .bind(user)
    .fetch_one(&mut *t)
    .await?;
    sqlx::query("update private.users set password_hash = $2 where id = $1")
        .bind(user)
        .bind(hash)
        .execute(&mut *t)
        .await?;
    if had || always_sign_out {
        sqlx::query("delete from private.sessions where user_id = $1 and id is distinct from $2")
            .bind(user)
            .bind(keep)
            .execute(&mut *t)
            .await?;
    }
    t.commit().await?;
    Ok(())
}

#[derive(Deserialize)]
pub struct SignIn {
    email: String,
    password: String,
}

pub async fn sign_in(
    State(app): Ctx,
    From(ip): From,
    headers: HeaderMap,
    Body(b): Body<SignIn>,
) -> Reply<Response> {
    let email = tidy(&b.email)?;
    app.limits.knock(
        format!("password-ip|{ip}"),
        if app.config.dev { 1000 } else { 60 },
        Duration::from_secs(3600),
    )?;
    // Someone guessing can use these up, but the code by email still works for the owner.
    app.limits
        .knock(format!("password|{email}"), 10, Duration::from_secs(900))?;
    let found: Option<(Uuid, Option<String>)> =
        sqlx::query_as("select id, password_hash from private.users where email = $1")
            .bind(&email)
            .fetch_optional(&app.db)
            .await?;
    let (user, kept) = found.map_or((None, None), |(id, h)| (Some(id), h));
    let right = fits(&app, b.password.clone(), kept.clone()).await?;
    let Some(user) = user.filter(|_| right) else {
        return Err(problem(
            400,
            "wrong_password",
            "The email or the password isn’t right. You can also sign in with six numbers by email.",
        ));
    };
    if kept.is_some_and(|h| password_auth::is_hash_obsolete(&h).unwrap_or(false)) {
        let better = hash(&app, b.password).await?;
        sqlx::query("update private.users set password_hash = $2 where id = $1")
            .bind(user)
            .bind(better)
            .execute(&app.db)
            .await?;
    }
    let token = open_session(&app, user, &headers).await?;
    Ok(with_cookie(
        &app,
        Some(&token),
        axum::response::IntoResponse::into_response(Json(json!({ "in": true }))),
    ))
}

#[derive(Deserialize)]
pub struct Change {
    password: String,
    /// The one until now, or a code sent to the account's address.
    current: Option<String>,
    code: Option<String>,
}

pub async fn change(State(app): Ctx, member: Member, Body(b): Body<Change>) -> Reply<Json<Value>> {
    app.limits.knock(
        format!("change|{}", member.id),
        10,
        Duration::from_secs(900),
    )?;
    let (email, kept): (String, Option<String>) =
        sqlx::query_as("select email, password_hash from private.users where id = $1")
            .bind(member.id)
            .fetch_one(&app.db)
            .await?;
    check(&b.password, &email)?;
    // A browser left open somewhere isn't enough to change it.
    match (b.current, b.code) {
        (_, Some(code)) => prove(&app, &email, &code).await?,
        (Some(current), None) => {
            if !fits(&app, current, kept).await? {
                return Err(problem(
                    400,
                    "wrong_password",
                    "That isn’t your current password.",
                ));
            }
        }
        (None, None) => {
            return Err(problem(
                400,
                "proof",
                "Give your current password, or the six numbers from your email.",
            ));
        }
    }
    set(&app, member.id, b.password, Some(member.session), false).await?;
    told(&app, email);
    Ok(Json(json!({ "changed": true })))
}

pub fn told(app: &std::sync::Arc<App>, email: String) {
    mail::tell(
        app,
        email,
        "Your Suddenly password was changed",
        "The password of your Suddenly account was just set or changed.".into(),
    );
}

#[test]
fn weak_passwords_are_refused() {
    for bad in [
        "",
        "short",
        "password",
        "password123",
        "12345678",
        "qwertyuiop",
        "lighthouse",
        "keeperkeeper",
        "Suddenly1!",
        &"a".repeat(201),
    ] {
        assert!(check(bad, "the-keeper@example.com").is_err(), "{bad}");
    }
    for good in [
        "fish lamp tuesday robot",
        "gT7#mm-42vQz",
        "um gato às três da manhã",
    ] {
        assert!(check(good, "the-keeper@example.com").is_ok(), "{good}");
    }
}
