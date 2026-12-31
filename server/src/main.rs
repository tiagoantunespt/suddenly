use std::{net::SocketAddr, time::Duration};

use anyhow::Context;
use suddenly_server::{
    App, ai, auth, billing, card, config::Config, counting, files, migrate, web,
};
use tracing_subscriber::EnvFilter;

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    dotenvy::dotenv().ok();
    tracing_subscriber::fmt()
        .with_env_filter(
            EnvFilter::try_from_default_env().unwrap_or_else(|_| "info,sqlx=warn".into()),
        )
        .with_target(false)
        .init();
    match std::env::args().nth(1).as_deref() {
        None | Some("serve") => serve().await,
        Some("migrate") => {
            migrate(&std::env::var("DATABASE_OWNER_URL").context("DATABASE_OWNER_URL is missing")?)
                .await
        }
        Some("stripe-setup") => billing::set_up(&Config::from_env()?).await,
        Some(other) => anyhow::bail!("{other}? Use serve, migrate or stripe-setup."),
    }
}

async fn serve() -> anyhow::Result<()> {
    if let Ok(owner) = std::env::var("DATABASE_OWNER_URL") {
        migrate(&owner)
            .await
            .context("The database couldn’t be brought up to date")?;
    }
    let config = Config::from_env()?;
    let (listen, url) = (config.listen, config.public_url.clone());
    for (name, there) in [
        (
            "GOOGLE_CLIENT_ID or GOOGLE_CLIENT_SECRET",
            config.google.is_some(),
        ),
        ("R2_ENDPOINT", config.r2.is_some()),
        ("OPENROUTER_API_KEY", config.openrouter_key.is_some()),
        ("STRIPE_KEY", config.stripe_key.is_some()),
        (
            "STRIPE_WEBHOOK_SECRET",
            config.stripe_webhook_secret.is_some(),
        ),
        ("SMTP_URL", config.smtp_url.is_some()),
        ("ADMIN_EMAIL", !config.admins.is_empty()),
        ("LEGAL_NAME", config.legal.is_some()),
    ] {
        if !there {
            tracing::warn!(
                "{name} isn’t set, so {}",
                if name == "R2_ENDPOINT" {
                    "pictures stay on this disk"
                } else {
                    "that part is off"
                }
            );
        }
    }
    let app = App::new(config).await?;
    app.store.check().await?;
    files::move_in(&app).await?;
    let tidy = app.clone();
    tokio::spawn(async move {
        loop {
            for done in [
                ai::give_back_forgotten(&tidy).await,
                auth::forget_old(&tidy).await,
                counting::forget_old(&tidy).await,
                card::forget_old(&tidy).await,
            ] {
                if let Err(p) = done {
                    tracing::error!("{}", p.message);
                }
            }
            tokio::time::sleep(Duration::from_secs(300)).await;
        }
    });
    let leaving = app.clone();
    tokio::spawn(async move {
        loop {
            if let Err(p) = files::clear_out(&leaving).await {
                tracing::error!("{}", p.message);
            }
            let _ =
                tokio::time::timeout(Duration::from_secs(300), leaving.leaving.notified()).await;
        }
    });
    let socket = tokio::net::TcpListener::bind(listen)
        .await
        .with_context(|| format!("{listen} is taken"))?;
    tracing::info!("Suddenly is at {url}");
    axum::serve(
        socket,
        web::router(app).into_make_service_with_connect_info::<SocketAddr>(),
    )
    .with_graceful_shutdown(async {
        let mut end = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
            .expect("signals work");
        tokio::select! { _ = tokio::signal::ctrl_c() => {}, _ = end.recv() => {} }
    })
    .await?;
    Ok(())
}
