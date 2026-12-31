//! Settings, read from the environment and plans.toml.

use std::{env, net::SocketAddr, path::PathBuf};

use anyhow::{Context, bail};
use serde::{Deserialize, Serialize};

use crate::legal::Legal;

#[derive(Clone)]
pub struct Config {
    /// Where people reach the server, without a slash at the end.
    pub public_url: String,
    pub listen: SocketAddr,
    pub database_url: String,
    pub connections: u32,
    pub postgrest_url: String,
    /// Shared with PostgREST.
    pub jwt_secret: String,
    pub data: PathBuf,
    /// Where pictures go. Without it they stay in `data`.
    pub r2: Option<R2>,
    pub web: PathBuf,
    pub site: PathBuf,
    /// Shows sign-in codes on the page and lets the development server in. Only ever on localhost.
    pub dev: bool,
    pub dev_origin: Option<String>,
    /// Believe X-Forwarded-For. Only when a proxy of yours sets it.
    pub trust_proxy: bool,
    pub smtp_url: Option<String>,
    pub mail_from: String,
    /// Who may open /admin. An address has to be proved before it can sign in, so having one here is enough.
    pub admins: Vec<String>,
    /// Who runs this server. Without it there are no terms and no privacy policy.
    pub legal: Option<Legal>,
    /// The client ID and its secret.
    pub google: Option<(String, String)>,
    pub google_url: String,
    pub openrouter_key: Option<String>,
    pub openrouter_url: String,
    pub stripe_key: Option<String>,
    pub stripe_url: String,
    pub stripe_webhook_secret: Option<String>,
    pub stripe_tax: bool,
    pub plans: Plans,
}

/// A private bucket at Cloudflare R2.
#[derive(Clone)]
pub struct R2 {
    pub endpoint: String,
    pub bucket: String,
    pub key_id: String,
    pub secret: String,
}

impl R2 {
    fn from_env() -> anyhow::Result<Option<R2>> {
        let names = [
            "R2_ENDPOINT",
            "R2_BUCKET",
            "R2_ACCESS_KEY_ID",
            "R2_SECRET_ACCESS_KEY",
        ];
        let gone: Vec<_> = names.into_iter().filter(|n| text(n).is_none()).collect();
        if gone.len() == names.len() {
            return Ok(None);
        }
        if !gone.is_empty() {
            bail!(
                "For R2, {} is missing too. Set all four, or none.",
                gone.join(" and ")
            );
        }
        let [endpoint, bucket, key_id, secret] = names.map(|n| or(n, ""));
        Ok(Some(R2 {
            endpoint: R2::address(&endpoint, &bucket)?,
            bucket,
            key_id,
            secret,
        }))
    }

    /// The dashboard shows the address with the bucket's name at the end. It works with and without.
    fn address(endpoint: &str, bucket: &str) -> anyhow::Result<String> {
        let url = reqwest::Url::parse(endpoint).context(
            "R2_ENDPOINT isn’t an address. It looks like https://….r2.cloudflarestorage.com",
        )?;
        let here = ["localhost", "127.0.0.1"].contains(&url.host_str().unwrap_or_default());
        if url.scheme() != "https" && !here {
            bail!("R2_ENDPOINT has to start with https://");
        }
        let path = url.path().trim_matches('/');
        if !path.is_empty() && path != bucket {
            bail!("R2_ENDPOINT ends with {path}, but R2_BUCKET is {bucket}");
        }
        Ok(url.origin().ascii_serialization())
    }
}

#[derive(Clone, Deserialize)]
pub struct Plans {
    pub text_model: String,
    pub image_model: String,
    pub currency: String,
    pub plans: Vec<Plan>,
}

#[derive(Clone, Deserialize, Serialize)]
pub struct Plan {
    pub id: String,
    pub name: String,
    pub words: String,
    /// In whole units of the currency.
    pub month: u32,
    pub year: u32,
    pub pictures: i32,
    pub scripts: i32,
    pub storage_mb: i64,
    pub credit: bool,
    /// How many books others may read. None is as many as they like.
    pub published: Option<i64>,
}

impl Plans {
    pub fn free(&self) -> &Plan {
        &self.plans[0]
    }
    pub fn get(&self, id: &str) -> Option<&Plan> {
        self.plans.iter().find(|p| p.id == id)
    }
}

pub fn text(name: &str) -> Option<String> {
    env::var(name)
        .ok()
        .map(|v| v.trim().to_owned())
        .filter(|v| !v.is_empty())
}

fn or(name: &str, usual: &str) -> String {
    text(name).unwrap_or_else(|| usual.to_owned())
}

impl Config {
    pub fn from_env() -> anyhow::Result<Config> {
        let public_url = or("PUBLIC_URL", "http://localhost:5400")
            .trim_end_matches('/')
            .to_owned();
        let dev = text("SUDDENLY_DEV").as_deref() == Some("1");
        let host = reqwest::Url::parse(&public_url)
            .context("PUBLIC_URL isn’t an address")?
            .host_str()
            .unwrap_or_default()
            .to_owned();
        if dev && !["localhost", "127.0.0.1"].contains(&host.as_str()) {
            bail!(
                "SUDDENLY_DEV shows sign-in codes to anyone who asks. Turn it off before serving {public_url}."
            );
        }
        let jwt_secret = text("JWT_SECRET").context("JWT_SECRET is missing. Use at least 32 random characters, the same ones PostgREST has.")?;
        if jwt_secret.len() < 32 {
            bail!("JWT_SECRET is too short. PostgREST wants at least 32 characters.");
        }
        let plans_path = or("PLANS", "plans.toml");
        let plans: Plans = toml::from_str(
            &std::fs::read_to_string(&plans_path)
                .with_context(|| format!("{plans_path} can’t be read"))?,
        )
        .with_context(|| format!("{plans_path} has a mistake in it"))?;
        if plans.plans.is_empty() || plans.plans[0].month != 0 {
            bail!("The first plan in {plans_path} has to be the free one.");
        }
        Ok(Config {
            public_url,
            listen: or("LISTEN", "127.0.0.1:5400")
                .parse()
                .context("LISTEN isn’t an address and port")?,
            // Setting up Stripe does without one.
            database_url: or("DATABASE_URL", ""),
            connections: or("DATABASE_CONNECTIONS", "10").parse()?,
            postgrest_url: or("POSTGREST_URL", "http://127.0.0.1:5401"),
            jwt_secret,
            data: or("DATA", "data").into(),
            r2: R2::from_env()?,
            web: or("WEB", "../web/dist").into(),
            site: or("SITE", "../site/dist").into(),
            dev,
            dev_origin: text("DEV_ORIGIN").filter(|_| dev),
            trust_proxy: text("TRUST_PROXY").as_deref() == Some("1"),
            smtp_url: text("SMTP_URL"),
            admins: or("ADMIN_EMAIL", "")
                .split(',')
                .map(|a| a.trim().to_lowercase())
                .filter(|a| !a.is_empty())
                .collect(),
            legal: Legal::from_env()?,
            mail_from: or("MAIL_FROM", "Suddenly <hello@localhost>"),
            google: text("GOOGLE_CLIENT_ID").zip(text("GOOGLE_CLIENT_SECRET")),
            google_url: or("GOOGLE_URL", "https://accounts.google.com"),
            openrouter_key: text("OPENROUTER_API_KEY"),
            openrouter_url: or("OPENROUTER_URL", "https://openrouter.ai/api/v1")
                .trim_end_matches('/')
                .to_owned(),
            stripe_key: text("STRIPE_KEY"),
            stripe_url: or("STRIPE_URL", "https://api.stripe.com")
                .trim_end_matches('/')
                .to_owned(),
            stripe_webhook_secret: text("STRIPE_WEBHOOK_SECRET"),
            stripe_tax: text("STRIPE_TAX").as_deref() == Some("1"),
            plans,
        })
    }

    pub fn is_secure(&self) -> bool {
        self.public_url.starts_with("https://")
    }
}

#[test]
fn an_r2_address_comes_in_two_shapes() {
    let ok = |e| R2::address(e, "comics").unwrap();
    for e in [
        "https://abc.r2.cloudflarestorage.com",
        "https://abc.r2.cloudflarestorage.com/",
        "https://abc.r2.cloudflarestorage.com/comics",
    ] {
        assert_eq!(ok(e), "https://abc.r2.cloudflarestorage.com");
    }
    for bad in [
        "abc.r2.cloudflarestorage.com",
        "http://abc.r2.cloudflarestorage.com",
        "https://abc.r2.cloudflarestorage.com/other",
    ] {
        assert!(R2::address(bad, "comics").is_err(), "{bad}");
    }
}
