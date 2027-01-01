//! Who is here right now, and how many came by. Without cookies and without anything about anyone: see
//! `private.views` in the migrations and `Visitors` in pages.rs.

use std::{
    collections::{HashMap, HashSet},
    sync::Mutex,
    time::{Duration, Instant},
};

use axum::{
    extract::State,
    http::{HeaderMap, StatusCode, header},
};
use serde::Deserialize;
use uuid::Uuid;

use crate::{
    App, Ctx, Reply,
    admin::is_admin,
    auth::{From, who},
    pages::is_bot,
    problem::Body,
};

/// An open page says so every 20 seconds. After three times without a word, they have left.
const PATIENCE: Duration = Duration::from_secs(65);
const MOST: usize = 50_000;

/// Something people can look at.
#[derive(Clone, Default)]
pub struct Spot {
    pub area: &'static str,
    pub screen: Option<&'static str>,
    pub article: Option<String>,
    pub owner: Option<Uuid>,
    pub book: Option<Uuid>,
    pub name: String,
    /// Only for what everybody may see.
    pub address: Option<String>,
}

#[derive(Clone)]
pub struct Guest {
    pub spot: Spot,
    pub place: Option<String>,
    pub system: &'static str,
    pub since: Instant,
    /// The admin, looking around.
    pub you: bool,
    path: String,
    seen: Instant,
}

#[derive(Default)]
pub struct Here(Mutex<HashMap<i64, Guest>>);

impl Here {
    fn came(&self, visitor: i64, mut g: Guest) {
        let mut all = self.0.lock().unwrap();
        if all.len() >= MOST {
            all.retain(|_, g| g.seen.elapsed() < PATIENCE);
        }
        if let Some(before) = all.get(&visitor).filter(|b| b.seen.elapsed() < PATIENCE) {
            g.since = before.since;
        } else if all.len() >= MOST {
            return;
        }
        all.insert(visitor, g);
    }

    /// Only if that is still where they are: going to the next page can overtake leaving the last one.
    fn left(&self, visitor: i64, path: &str) {
        let mut all = self.0.lock().unwrap();
        if all.get(&visitor).is_some_and(|g| g.path == path) {
            all.remove(&visitor);
        }
    }

    /// Everybody, the newest first.
    pub fn all(&self) -> Vec<Guest> {
        let mut all = self.0.lock().unwrap();
        all.retain(|_, g| g.seen.elapsed() < PATIENCE);
        let mut out: Vec<Guest> = all.values().cloned().collect();
        out.sort_by_key(|g| g.since.elapsed());
        out
    }
}

#[derive(Deserialize)]
pub struct Pulse {
    /// open, still, left or download.
    did: String,
    path: String,
    /// Where they came from, as the browser tells it, or a name from the address (?utm_source=…).
    #[serde(default)]
    from: String,
    #[serde(default)]
    zone: String,
}

const SCREENS: &[&str] = &[
    "shelf", "books", "page", "agents", "plan", "settings", "signin", "connect",
];

async fn spot(app: &App, path: &str) -> Reply<Option<Spot>> {
    let parts: Vec<&str> = path.split('/').filter(|p| !p.is_empty()).collect();
    let screen = |s: &str| SCREENS.iter().find(|x| **x == s).copied();
    let in_app = |s: &'static str| {
        Some(Spot {
            area: "app",
            screen: Some(s),
            name: s.into(),
            ..Default::default()
        })
    };
    Ok(match parts.as_slice() {
        [] => Some(Spot {
            area: "landing",
            address: Some("/".into()),
            ..Default::default()
        }),
        // Only what is there, so nobody can write articles of their own into the numbers.
        ["blog", rest @ ..] if rest.len() < 2 => {
            let article = rest.first().copied().unwrap_or_default();
            let there = article
                .bytes()
                .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-')
                && app
                    .config
                    .site
                    .join("blog")
                    .join(article)
                    .join("index.html")
                    .is_file();
            there.then(|| Spot {
                area: "blog",
                article: Some(article.into()),
                name: article.replace('-', " "),
                address: Some(match article {
                    "" => "/blog/".into(),
                    a => format!("/blog/{a}/"),
                }),
                ..Default::default()
            })
        }
        ["app"] => in_app("home"),
        ["app", s, ..] | [s @ ("signin" | "connect")] => screen(s).and_then(in_app),
        [h, rest @ ..] if h.starts_with('@') => {
            let slug = rest.first().copied();
            type Row = (
                Uuid,
                String,
                String,
                Option<Uuid>,
                Option<String>,
                Option<bool>,
            );
            let row: Option<Row> = sqlx::query_as(
                "select p.id, p.handle, p.name, b.id, b.title, b.visibility = 'public' from api.profiles p left join api.books b on b.owner = p.id and b.slug = $2 where p.handle = $1",
            )
            .bind(h[1..].to_lowercase())
            .bind(slug)
            .fetch_optional(&app.db)
            .await?;
            match (row, slug) {
                (Some((id, handle, name, ..)), None) => Some(Spot {
                    area: "page",
                    owner: Some(id),
                    name,
                    address: Some(format!("/@{handle}")),
                    ..Default::default()
                }),
                (Some((id, handle, _, Some(book), title, public)), Some(slug)) => {
                    // What isn't public has no name here either.
                    let public = public == Some(true);
                    Some(Spot {
                        area: "book",
                        owner: Some(id),
                        book: Some(book),
                        name: title.filter(|_| public).unwrap_or_default(),
                        address: public.then(|| format!("/@{handle}/{slug}")),
                        ..Default::default()
                    })
                }
                _ => None,
            }
        }
        _ => None,
    })
}

fn system(agent: &str) -> &'static str {
    [
        ("iPhone", "iPhone"),
        ("iPad", "iPad"),
        ("Android", "Android"),
        ("Macintosh", "Mac"),
        ("Windows", "Windows"),
        ("CrOS", "ChromeOS"),
        ("Linux", "Linux"),
    ]
    .iter()
    .find(|(k, _)| agent.contains(k))
    .map_or("Something else", |(_, n)| n)
}

fn browser(agent: &str) -> &'static str {
    [
        ("Edg", "Edge"),
        ("OPR/", "Opera"),
        ("SamsungBrowser", "Samsung Internet"),
        ("Firefox/", "Firefox"),
        ("FxiOS", "Firefox"),
        ("CriOS", "Chrome"),
        ("Chrome/", "Chrome"),
        ("Safari/", "Safari"),
    ]
    .iter()
    .find(|(k, _)| agent.contains(k))
    .map_or("Something else", |(_, n)| n)
}

/// The site someone came from, without the page there: that could say something about them.
fn source(from: &str, ours: &str) -> Option<String> {
    let host = |s: &str| {
        reqwest::Url::parse(s).ok().and_then(|u| {
            u.host_str()
                .map(|h| h.trim_start_matches("www.").to_lowercase())
        })
    };
    let name = host(from).unwrap_or_else(|| from.trim().to_lowercase());
    if host(ours).as_ref() == Some(&name) {
        return None;
    }
    let plain = !name.is_empty()
        && name.len() <= 80
        && name
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'.' | b'-' | b'_'));
    Some(if plain { name } else { "direct".into() })
}

/// Browsers still use these names, the database only the new ones.
const RENAMED: &[(&str, &str)] = &[
    ("Africa/Asmera", "Africa/Asmara"),
    ("America/Buenos_Aires", "America/Argentina/Buenos_Aires"),
    ("America/Catamarca", "America/Argentina/Catamarca"),
    ("America/Coral_Harbour", "America/Atikokan"),
    ("America/Cordoba", "America/Argentina/Cordoba"),
    ("America/Godthab", "America/Nuuk"),
    ("America/Indianapolis", "America/Indiana/Indianapolis"),
    ("America/Jujuy", "America/Argentina/Jujuy"),
    ("America/Louisville", "America/Kentucky/Louisville"),
    ("America/Mendoza", "America/Argentina/Mendoza"),
    ("Asia/Calcutta", "Asia/Kolkata"),
    ("Asia/Katmandu", "Asia/Kathmandu"),
    ("Asia/Rangoon", "Asia/Yangon"),
    ("Asia/Saigon", "Asia/Ho_Chi_Minh"),
    ("Atlantic/Faeroe", "Atlantic/Faroe"),
    ("Europe/Kiev", "Europe/Kyiv"),
    ("Pacific/Enderbury", "Pacific/Kanton"),
    ("Pacific/Ponape", "Pacific/Pohnpei"),
    ("Pacific/Truk", "Pacific/Chuuk"),
];

/// Time zones as the database knows them, so nobody can write things of their own into the numbers.
async fn zone(app: &App, name: &str) -> Reply<Option<String>> {
    let all = app
        .zones
        .get_or_try_init(async || {
            let rows: Vec<(String,)> =
                sqlx::query_as("select name from pg_timezone_names where name like '%/%'")
                    .fetch_all(&app.db)
                    .await?;
            Ok::<_, sqlx::Error>(rows.into_iter().map(|r| r.0).collect::<HashSet<_>>())
        })
        .await?;
    Ok(all
        .get(
            RENAMED
                .iter()
                .find(|(old, _)| *old == name)
                .map_or(name, |(_, new)| new),
        )
        .cloned())
}

pub async fn pulse(
    State(app): Ctx,
    From(ip): From,
    headers: HeaderMap,
    Body(p): Body<Pulse>,
) -> Reply<StatusCode> {
    app.limits
        .knock(format!("pulse|{ip}"), 3000, Duration::from_secs(3600))?;
    let agent = headers
        .get(header::USER_AGENT)
        .and_then(|v| v.to_str().ok())
        .unwrap_or_default();
    if is_bot(agent) || p.path.len() > 300 {
        return Ok(StatusCode::NO_CONTENT);
    }
    let visitor = app.visitors.mark(&format!("{ip}|{agent}"));
    if p.did == "left" {
        app.here.left(visitor, &p.path);
        return Ok(StatusCode::NO_CONTENT);
    }
    let Some(spot) = spot(&app, &p.path).await? else {
        return Ok(StatusCode::NO_CONTENT);
    };
    let member = who(&app, &headers).await?;
    let you = match &member {
        Some(m) => is_admin(&app, m).await?,
        None => false,
    };
    let (place, system) = (zone(&app, &p.zone).await?, system(agent));
    // The admin isn't a visitor, and neither are people looking at their own pages.
    let own = member.is_some_and(|m| Some(m.id) == spot.owner);
    let kind = match p.did.as_str() {
        "open" => Some("view"),
        "download" => Some("download"),
        _ => None,
    };
    if let Some(kind) = kind.filter(|_| !you && !own) {
        sqlx::query("insert into private.views (kind, visitor, area, screen, article, owner, book, source, place, system, browser) values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)")
            .bind(kind)
            .bind(visitor)
            .bind(spot.area)
            .bind(spot.screen)
            .bind(&spot.article)
            .bind(spot.owner)
            .bind(spot.book)
            .bind(source(&p.from, &app.config.public_url))
            .bind(&place)
            .bind(system)
            .bind(browser(agent))
            .execute(&app.db)
            .await?;
    }
    app.here.came(
        visitor,
        Guest {
            spot,
            place,
            system,
            since: Instant::now(),
            you,
            path: p.path,
            seen: Instant::now(),
        },
    );
    Ok(StatusCode::NO_CONTENT)
}

/// Remembers that someone used Suddenly this hour.
pub async fn active(app: &App, user: Uuid) -> Reply<()> {
    sqlx::query("insert into private.active (user_id, at) values ($1, date_trunc('hour', now())) on conflict do nothing").bind(user).execute(&app.db).await?;
    Ok(())
}

/// A bit more than a year is enough to compare with. What concerns money has to be kept for ten.
pub async fn forget_old(app: &App) -> Reply<()> {
    for (table, at, how_long) in [
        ("views", "at", "400 days"),
        ("active", "at", "400 days"),
        ("ai_trouble", "at", "400 days"),
        ("reports", "created_at", "400 days"),
        ("withdrawals", "at", "10 years"),
    ] {
        sqlx::query(&format!(
            "delete from private.{table} where {at} < now() - interval '{how_long}'"
        ))
        .execute(&app.db)
        .await?;
    }
    Ok(())
}

#[test]
fn only_the_site_people_came_from_is_kept() {
    let from = |s| source(s, "https://comics.example");
    assert_eq!(
        from("https://www.Example.org/private/diary?name=me").as_deref(),
        Some("example.org")
    );
    assert_eq!(from("newsletter").as_deref(), Some("newsletter"));
    assert_eq!(
        from("https://comics.example/@the-cat"),
        None,
        "they were here already"
    );
    for nothing in ["", "<script>", "a b c", &"x".repeat(90)] {
        assert_eq!(from(nothing).as_deref(), Some("direct"));
    }
}

#[test]
fn tells_devices_apart() {
    let safari = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15";
    let edge = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36 Edg/140.0.0.0";
    let phone = "Mozilla/5.0 (iPhone; CPU iPhone OS 19_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/140.0 Mobile/15E148 Safari/604.1";
    assert_eq!(
        [safari, edge, phone, ""].map(|a| (system(a), browser(a))),
        [
            ("Mac", "Safari"),
            ("Windows", "Edge"),
            ("iPhone", "Chrome"),
            ("Something else", "Something else")
        ]
    );
}

#[test]
fn people_leave() {
    let (here, guest) = (Here::default(), |path: &str| Guest {
        spot: Spot::default(),
        place: None,
        system: "Mac",
        since: Instant::now(),
        you: false,
        path: path.into(),
        seen: Instant::now(),
    });
    here.came(1, guest("/"));
    here.came(2, guest("/@a"));
    here.came(1, guest("/@a/b"));
    assert_eq!(here.all().len(), 2);
    here.left(1, "/");
    assert_eq!(here.all().len(), 2, "already somewhere else");
    here.left(1, "/@a/b");
    assert_eq!(here.all().len(), 1);
    here.came(
        3,
        Guest {
            seen: Instant::now() - PATIENCE,
            ..guest("/")
        },
    );
    assert_eq!(here.all().len(), 1, "gone quiet");
}
