//! The door to PostgREST. It lets signed-in people read and change their own rows; the database decides which those are.

use axum::{
    body::Body,
    extract::{Path, Request, State},
    http::{HeaderName, StatusCode, header},
    response::Response,
};

use crate::{
    Ctx, Reply,
    auth::{Member, pass},
    problem::problem,
};

const OPEN: &[&str] = &[
    "books",
    "sites",
    "profiles",
    "devices",
    "numbers",
    "uses",
    "rpc/publish_site",
    "rpc/discard_draft",
    "rpc/arrange",
];

pub async fn proxy(
    State(app): Ctx,
    member: Member,
    Path(path): Path<String>,
    request: Request,
) -> Reply<Response> {
    if !OPEN.contains(&path.as_str()) {
        return Err(problem(404, "missing", "There is no such list."));
    }
    let (parts, body) = request.into_parts();
    let query = parts
        .uri
        .query()
        .map(|q| format!("?{q}"))
        .unwrap_or_default();
    let mut ask = app
        .http
        .request(
            parts.method,
            format!("{}/{path}{query}", app.config.postgrest_url),
        )
        .bearer_auth(pass(&app.config.jwt_secret, member.id))
        .timeout(std::time::Duration::from_secs(20));
    for name in [
        header::ACCEPT,
        header::CONTENT_TYPE,
        header::RANGE,
        HeaderName::from_static("prefer"),
    ] {
        if let Some(v) = parts.headers.get(&name) {
            ask = ask.header(name, v);
        }
    }
    let body = axum::body::to_bytes(body, 400_000)
        .await
        .map_err(|_| problem(413, "too_big", "That’s too much to save at once."))?;
    let answer = ask.body(body).send().await.map_err(|e| {
        tracing::error!("postgrest: {e}");
        problem(
            503,
            "resting",
            "The shelf can’t be reached right now. Try again in a moment.",
        )
    })?;
    let mut out = Response::builder()
        .status(StatusCode::from_u16(answer.status().as_u16()).unwrap_or(StatusCode::BAD_GATEWAY))
        .header(header::CACHE_CONTROL, "private, no-store");
    for name in [header::CONTENT_TYPE, header::CONTENT_RANGE] {
        if let Some(v) = answer.headers().get(&name) {
            out = out.header(name, v);
        }
    }
    Ok(out
        .body(Body::from(
            answer.bytes().await.map_err(anyhow::Error::from)?,
        ))
        .map_err(anyhow::Error::from)?)
}
