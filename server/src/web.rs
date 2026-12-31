//! Who answers what.

use std::sync::Arc;

use axum::{
    Router,
    extract::{DefaultBodyLimit, State},
    http::{HeaderName, HeaderValue, Request, header},
    middleware::{self, Next},
    response::{IntoResponse, Redirect, Response},
    routing::{any, delete, get, post, put},
};
use tower_http::{
    compression::{
        CompressionLayer, Predicate,
        predicate::{DefaultPredicate, NotForContentType},
    },
    services::{ServeDir, ServeFile},
};

use crate::{
    App, Ctx, admin, ai, auth, billing, books, counting, files, google, legal, pages, passwords,
    problem::problem, rest,
};

pub fn router(app: Arc<App>) -> Router {
    let api = Router::new()
        .route("/auth/start", post(auth::start))
        .route("/auth/finish", post(auth::finish))
        .route("/auth/password", post(passwords::sign_in))
        .route("/auth/google", get(google::go))
        .route("/auth/google/back", get(google::back))
        .route("/auth/ways", get(auth::ways))
        .route("/auth/out", post(auth::out))
        .route("/me", get(auth::me).delete(auth::close))
        .route("/me/claim", post(auth::claim))
        .route("/me/password", post(passwords::change))
        .route("/me/google", delete(google::part))
        .route("/me/free/{handle}", get(auth::free))
        .route("/sessions/{id}", delete(auth::drop_session))
        .route("/device", post(auth::pair))
        .route("/device/token", post(auth::collect))
        .route("/device/{code}", get(auth::pairing))
        .route("/device/{code}/approve", post(auth::approve))
        .route(
            "/editions",
            post(books::begin).layer(DefaultBodyLimit::max(6 << 20)),
        )
        .route("/editions/{id}/publish", post(books::publish))
        .route("/books/{id}", delete(books::delete))
        .route("/books/{id}/visibility", post(books::open_to))
        .route(
            "/files",
            post(files::post).layer(DefaultBodyLimit::max(files::LARGEST)),
        )
        .route(
            "/files/{hash}",
            put(files::put).layer(DefaultBodyLimit::max(files::LARGEST)),
        )
        .route("/plans", get(billing::plans))
        .route("/billing/checkout", post(billing::checkout))
        .route("/billing/portal", post(billing::portal))
        .route("/billing/withdraw", post(billing::withdraw))
        .route("/stripe/webhook", post(billing::webhook))
        .route("/public/pages/{handle}", get(pages::page_json))
        .route("/public/books/{handle}/{slug}", get(pages::book_json))
        .route("/public/visit", post(pages::visit))
        .route("/public/pulse", post(counting::pulse))
        .route("/admin/overview", get(admin::overview))
        .route("/admin/live", get(admin::live))
        .route("/admin/pages", get(admin::pages))
        .route("/admin/people/{handle}", get(admin::person))
        .route("/public/report", post(pages::report))
        .fallback(async || problem(404, "missing", "There is nothing at this address."));

    let web = &app.config.web;
    let shell = ServeFile::new(web.join("index.html"));
    let mut all = Router::new()
        .nest("/api", api)
        .route("/rest/{*path}", any(rest::proxy))
        .route("/ai/v1/chat/completions", post(ai::chat))
        .route(
            "/ai/v1/images",
            post(ai::images).layer(DefaultBodyLimit::max(18 << 20)),
        )
        .route("/files/{id}/{name}", get(files::get))
        .route("/@{handle}", get(pages::page_html))
        .route("/@{handle}/feed.xml", get(pages::feed))
        .route("/@{handle}/card.png", get(pages::page_card))
        .route("/@{handle}/{slug}", get(pages::book_html))
        .route("/@{handle}/{slug}/embed", get(pages::embed_html))
        .route("/@{handle}/{slug}/card.png", get(pages::book_card))
        .route("/health", get(health))
        .route_service("/connect", shell.clone())
        .route_service("/signin", shell.clone())
        .route_service("/admin", shell.clone())
        .route_service("/admin/{handle}", shell.clone())
        .nest_service(
            "/app/assets",
            ServeDir::new(web.join("assets")).precompressed_br(),
        )
        .nest_service("/app/art", ServeDir::new(web.join("art")))
        .route_service("/app", shell.clone())
        .route_service("/app/{*path}", shell)
        .merge(legal::pages(&app));
    // The landing page, once it is built.
    all = if app.config.site.join("index.html").exists() {
        all.fallback_service(ServeDir::new(&app.config.site))
    } else {
        all.fallback(async || Redirect::temporary("/app"))
    };

    all.layer(middleware::from_fn_with_state(
        app.clone(),
        auth::same_origin,
    ))
    .layer(middleware::from_fn_with_state(app.clone(), headers))
    .layer(CompressionLayer::new().compress_when(squeezable()))
    .with_state(app)
}

/// Text gets smaller. Films don't, and a compressed answer has no length, so it can't be sent in parts, which Safari
/// needs to play one. Cloudflare always asks for a compressed answer.
fn squeezable() -> impl Predicate {
    DefaultPredicate::new()
        .and(NotForContentType::const_new("video/"))
        .and(NotForContentType::const_new("audio/"))
        .and(NotForContentType::const_new("application/zip"))
}

async fn health(State(app): Ctx) -> Response {
    match sqlx::query("select 1").execute(&app.db).await {
        Ok(_) => "ok".into_response(),
        Err(_) => problem(503, "no_database", "The database can’t be reached.").into_response(),
    }
}

/// People can put their own CSS on their pages, so pages may load nothing from elsewhere: no pictures that phone
/// home, no fonts, no frames, and never a script.
const POLICY: &str = "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self' data:; connect-src 'self'; frame-src 'self'; object-src 'none'; base-uri 'none'; form-action 'self'";

async fn headers(State(_): Ctx, request: Request<axum::body::Body>, next: Next) -> Response {
    let path = request.uri().path().to_owned();
    let mut r = next.run(request).await;
    let h = r.headers_mut();
    let set = |h: &mut axum::http::HeaderMap, k: HeaderName, v: &str| {
        if !h.contains_key(&k)
            && let Ok(v) = HeaderValue::from_str(v)
        {
            h.insert(k, v);
        }
    };
    set(h, header::X_CONTENT_TYPE_OPTIONS, "nosniff");
    set(
        h,
        header::REFERRER_POLICY,
        "strict-origin-when-cross-origin",
    );
    if h.get(header::CONTENT_TYPE)
        .is_some_and(|t| t.as_bytes().starts_with(b"text/html"))
    {
        // A comic may sit in a frame on any site. Nothing else may.
        let frames = if path.starts_with("/@") && path.ends_with("/embed") {
            "*"
        } else {
            "'self'"
        };
        set(
            h,
            header::CONTENT_SECURITY_POLICY,
            &format!("{POLICY}; frame-ancestors {frames}"),
        );
        set(h, header::CACHE_CONTROL, "no-cache");
    } else if path.starts_with("/app/assets/") {
        // Built files carry their contents in their names.
        set(
            h,
            header::CACHE_CONTROL,
            "public, max-age=31536000, immutable",
        );
    } else if path.starts_with("/api/") || path.starts_with("/files/") {
        // Pictures say themselves how long they keep. This is for the ones that can't be seen, or not yet.
        set(h, header::CACHE_CONTROL, "no-store");
    }
    r
}
