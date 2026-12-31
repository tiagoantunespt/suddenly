//! The server behind Suddenly’s personal pages, accounts and metered AI.

pub mod admin;
pub mod ai;
pub mod auth;
pub mod billing;
pub mod books;
pub mod card;
pub mod config;
pub mod counting;
pub mod files;
pub mod google;
pub mod legal;
pub mod limits;
pub mod mail;
pub mod pages;
pub mod passwords;
pub mod problem;
pub mod rest;
pub mod store;
pub mod visitor;
pub mod web;

use std::sync::Arc;

use config::Config;
use sqlx::{PgPool, postgres::PgPoolOptions};

pub type Reply<T> = Result<T, problem::Problem>;
pub type Ctx = axum::extract::State<Arc<App>>;

/// Everything a request needs.
pub struct App {
    pub config: Config,
    pub db: PgPool,
    pub http: reqwest::Client,
    pub store: store::Store,
    pub mail: mail::Mailer,
    pub limits: limits::Limits,
    pub visitors: pages::Visitors,
    pub here: counting::Here,
    /// Asked of the database once.
    pub zones: tokio::sync::OnceCell<std::collections::HashSet<String>>,
    pub started: std::time::Instant,
    /// Decoding pictures takes a lot of memory, so only a few at once.
    pub darkroom: tokio::sync::Semaphore,
    pub drawing: ai::Drawing,
    /// Rung when there are files to delete.
    pub leaving: tokio::sync::Notify,
    pub google: google::Google,
    /// Hashing a password takes a lot of memory too.
    pub locksmith: tokio::sync::Semaphore,
}

impl App {
    pub async fn new(config: Config) -> anyhow::Result<Arc<App>> {
        anyhow::ensure!(!config.database_url.is_empty(), "DATABASE_URL is missing");
        let db = PgPoolOptions::new()
            .max_connections(config.connections)
            .acquire_timeout(std::time::Duration::from_secs(8))
            .connect(&config.database_url)
            .await?;
        let http = reqwest::Client::builder()
            .user_agent("Suddenly/1.0")
            .connect_timeout(std::time::Duration::from_secs(10))
            .build()?;
        tokio::fs::create_dir_all(config.data.join("cards")).await?;
        Ok(Arc::new(App {
            mail: mail::Mailer::new(&config)?,
            store: store::Store::new(&config)?,
            limits: Default::default(),
            visitors: Default::default(),
            here: Default::default(),
            zones: Default::default(),
            started: std::time::Instant::now(),
            darkroom: tokio::sync::Semaphore::new(4),
            drawing: Default::default(),
            leaving: Default::default(),
            google: google::Google::new()?,
            locksmith: tokio::sync::Semaphore::new(4),
            db,
            http,
            config,
        }))
    }
}

/// The three roles the tables expect: `member` for signed-in people, one for PostgREST and one for this server.
async fn roles(db: &PgPool, password: &str) -> anyhow::Result<()> {
    let quoted: String = sqlx::query_scalar("select quote_literal($1)")
        .bind(password)
        .fetch_one(db)
        .await?;
    for (role, rights) in [
        ("member", "nologin".to_owned()),
        (
            "authenticator",
            format!("login noinherit password {quoted}"),
        ),
        ("suddenly_server", format!("login password {quoted}")),
    ] {
        let there: bool =
            sqlx::query_scalar("select exists (select from pg_roles where rolname = $1)")
                .bind(role)
                .fetch_one(db)
                .await?;
        sqlx::raw_sql(&format!(
            "{} role {role} {rights}",
            if there { "alter" } else { "create" }
        ))
        .execute(db)
        .await?;
    }
    sqlx::raw_sql("grant member to authenticator")
        .execute(db)
        .await?;
    Ok(())
}

/// Brings the database up to date. Runs as the owner of the tables, which the server itself is not.
pub async fn migrate(owner_url: &str) -> anyhow::Result<()> {
    let db = PgPoolOptions::new()
        .max_connections(1)
        .connect(owner_url)
        .await?;
    if let Some(password) = std::env::var("PG_PASSWORD").ok().filter(|p| !p.is_empty()) {
        roles(&db, &password).await?;
    }
    sqlx::migrate!("./migrations").run(&db).await?;
    // PostgREST remembers what the tables look like.
    sqlx::query("notify pgrst, 'reload schema'")
        .execute(&db)
        .await?;
    db.close().await;
    Ok(())
}
