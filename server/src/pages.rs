//! What the world sees: personal pages, books, feeds, and how many people came by.

use std::{collections::HashSet, sync::Mutex, time::Duration};

use axum::{
    Json,
    extract::{Path, Query, State},
    http::{HeaderMap, StatusCode, header},
    response::{Html, IntoResponse, Response},
};
use serde::Deserialize;
use serde_json::{Value, json};
use time::{Date, OffsetDateTime, format_description::well_known::Rfc2822};
use uuid::Uuid;

use crate::{
    App, Ctx, Reply,
    auth::{From, sha, who},
    billing, card,
    problem::{Body, missing, problem},
};

#[derive(sqlx::FromRow)]
struct Owner {
    id: Uuid,
    handle: String,
    name: String,
    open: bool,
    draft: Value,
    live: Value,
}

async fn owner(app: &App, handle: &str) -> Reply<Owner> {
    sqlx::query_as("select p.id, p.handle, p.name, s.open, s.draft, s.live from api.profiles p join api.sites s on s.owner = p.id where p.handle = $1")
        .bind(handle.to_lowercase())
        .fetch_optional(&app.db)
        .await?
        .ok_or_else(|| missing("That page"))
}

fn person(app: &App, o: &Owner) -> Value {
    json!({ "name": o.name, "handle": o.handle, "url": format!("{}/@{}", app.config.public_url, o.handle) })
}

/// Books as a shelf needs them: no panels, no words.
const SHELF: &str = "select jsonb_build_object('id', id, 'slug', slug, 'title', title, 'tagline', tagline, 'blurb', blurb, 'credits', credits, 'look', look, 'visibility', visibility, 'edition', edition,
    'published', published_at, 'cover', api.cover(b), 'pages', page_count, 'first', pages -> 0 ->> 'image')
    from api.books b where owner = $1 and (visibility = 'public' or $2) order by position, published_at desc";

#[derive(Deserialize, Default)]
pub struct Look {
    /// The key of a book shared by link.
    k: Option<String>,
    /// The owner looking at what they are still working on.
    draft: Option<String>,
}

pub async fn page_data(app: &App, headers: &HeaderMap, handle: &str, draft: bool) -> Reply<Value> {
    let o = owner(app, handle).await?;
    let mine = who(app, headers).await?.is_some_and(|m| m.id == o.id);
    if !o.open && !mine {
        return Err(missing("That page"));
    }
    let books: Vec<(Value,)> = sqlx::query_as(SHELF)
        .bind(o.id)
        .bind(false)
        .fetch_all(&app.db)
        .await?;
    let plan = billing::allowance(app, o.id).await?.plan;
    Ok(json!({
        "kind": "page",
        "owner": person(app, &o),
        "site": if draft && mine { &o.draft } else { &o.live },
        "books": books.into_iter().map(|b| b.0).collect::<Vec<_>>(),
        "credit": plan.credit,
        "legal": app.config.legal.is_some(),
        "mine": mine,
    }))
}

pub async fn page_json(
    State(app): Ctx,
    headers: HeaderMap,
    Path(handle): Path<String>,
    Query(q): Query<Look>,
) -> Reply<Response> {
    Ok(private(Json(
        page_data(&app, &headers, &handle, q.draft.is_some()).await?,
    )))
}

/// Answers that depend on who is asking.
fn private(r: impl IntoResponse) -> Response {
    ([(header::CACHE_CONTROL, "private, no-store")], r).into_response()
}

#[derive(sqlx::FromRow)]
struct Book {
    id: Uuid,
    slug: String,
    title: String,
    tagline: String,
    blurb: String,
    credits: String,
    visibility: String,
    key: String,
    look: Value,
    pages: Value,
    right_to_left: bool,
    edition: i32,
    cover: Value,
}

async fn book_data(
    app: &App,
    headers: &HeaderMap,
    handle: &str,
    slug: &str,
    key: Option<&str>,
) -> Reply<Value> {
    let o = owner(app, handle).await?;
    let mine = who(app, headers).await?.is_some_and(|m| m.id == o.id);
    let b: Book = sqlx::query_as("select id, slug, title, tagline, blurb, credits, visibility, key, look, pages, right_to_left, edition, api.cover(b) as cover from api.books b where owner = $1 and slug = $2").bind(o.id).bind(slug).fetch_optional(&app.db).await?.ok_or_else(|| missing("That comic"))?;
    let may = mine
        || b.visibility == "public"
        || (b.visibility == "link"
            && key.is_some_and(|k| {
                subtle::ConstantTimeEq::ct_eq(k.as_bytes(), b.key.as_bytes()).into()
            }));
    if !may {
        // The same answer as for a book that doesn’t exist.
        return Err(missing("That comic"));
    }
    let mut more: Vec<Value> = sqlx::query_as::<_, (Value,)>(SHELF)
        .bind(o.id)
        .bind(false)
        .fetch_all(&app.db)
        .await?
        .into_iter()
        .map(|r| r.0)
        .filter(|x| x["id"] != b.id.to_string())
        .take(6)
        .collect();
    if !o.open {
        more.clear();
    }
    let plan = billing::allowance(app, o.id).await?.plan;
    Ok(json!({
        "kind": "book",
        "owner": person(app, &o),
        "site": if o.open || mine { o.live } else { json!({}) },
        "open": o.open,
        "book": {
            "id": b.id, "slug": b.slug, "title": b.title, "tagline": b.tagline, "blurb": b.blurb, "credits": b.credits, "look": b.look, "cover": b.cover, "pages": b.pages, "rightToLeft": b.right_to_left,
            "edition": b.edition, "visibility": b.visibility, "key": (mine || b.visibility == "link").then_some(b.key),
        },
        "more": more,
        "credit": plan.credit,
        "legal": app.config.legal.is_some(),
        "mine": mine,
    }))
}

pub async fn book_json(
    State(app): Ctx,
    headers: HeaderMap,
    Path((handle, slug)): Path<(String, String)>,
    Query(q): Query<Look>,
) -> Reply<Response> {
    Ok(private(Json(
        book_data(&app, &headers, &handle, &slug, q.k.as_deref()).await?,
    )))
}

// MARK: As HTML

pub fn escape(s: &str) -> String {
    s.chars()
        .fold(String::with_capacity(s.len()), |mut out, c| {
            match c {
                '&' => out.push_str("&amp;"),
                '<' => out.push_str("&lt;"),
                '>' => out.push_str("&gt;"),
                '"' => out.push_str("&quot;"),
                '\'' => out.push_str("&#39;"),
                // Not allowed anywhere in XML.
                c if c.is_control() && !"\n\t".contains(c) => {}
                c => out.push(c),
            }
            out
        })
}

struct Sheet {
    title: String,
    words: String,
    address: String,
    card: String,
    /// Private things stay out of search engines.
    hidden: bool,
    /// For readers without JavaScript, and search engines.
    plain: String,
    feed: Option<String>,
}

async fn shell(app: &App, data: &Value, s: Sheet) -> Reply<String> {
    let html = tokio::fs::read_to_string(app.config.web.join("page.html"))
        .await
        .map_err(|_| {
            problem(
                503,
                "not_built",
                "The web app isn’t built yet. Run `npm run build` in web/.",
            )
        })?;
    let (title, words, address, card) = (
        escape(&s.title),
        escape(&s.words),
        escape(&s.address),
        escape(&s.card),
    );
    let mut head = format!(
        r#"<title>{title}</title>
<meta name="description" content="{words}">
<link rel="canonical" href="{address}">
<meta property="og:type" content="website"><meta property="og:title" content="{title}"><meta property="og:description" content="{words}"><meta property="og:url" content="{address}">
<meta property="og:image" content="{card}"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta name="twitter:card" content="summary_large_image">"#
    );
    if s.hidden {
        head.push_str("\n<meta name=\"robots\" content=\"noindex\">");
    }
    if let Some(feed) = s.feed {
        head.push_str(&format!(
            "\n<link rel=\"alternate\" type=\"application/rss+xml\" title=\"{title}\" href=\"{}\">",
            escape(&feed)
        ));
    }
    // Inside a script element only "</script" and "<!--" could end the data early. Without any "<" there is neither.
    let data = data.to_string().replace('<', "\\u003c");
    Ok(html
        .replacen("<!--head-->", &head, 1)
        .replacen("<!--plain-->", &s.plain, 1)
        .replacen(
            "<!--data-->",
            &format!("<script type=\"application/json\" id=\"data\">{data}</script>"),
            1,
        ))
}

fn text<'a>(v: &'a Value, key: &str) -> &'a str {
    v[key].as_str().unwrap_or_default()
}

fn book_list(books: &Value, base: &str) -> String {
    books
        .as_array()
        .into_iter()
        .flatten()
        .fold(String::new(), |out, b| {
            let cover = b["first"]
                .as_str()
                .map(|i| {
                    format!(
                        "<img src=\"/files/{i}/s.webp\" alt=\"\" width=\"240\" loading=\"lazy\">"
                    )
                })
                .unwrap_or_default();
            out + &format!(
                "<li><a href=\"{base}/{}\">{cover}{}</a> {}</li>",
                escape(text(b, "slug")),
                escape(text(b, "title")),
                escape(text(b, "tagline"))
            )
        })
}

async fn lost(app: &App) -> Reply<Response> {
    let sheet = Sheet {
        title: "Nothing here".into(),
        words: "This page doesn’t exist, or it isn’t public.".into(),
        address: app.config.public_url.clone(),
        card: String::new(),
        hidden: true,
        plain:
            "<main><h1>Nothing here</h1><p>This page doesn’t exist, or it isn’t public.</p></main>"
                .into(),
        feed: None,
    };
    Ok((
        StatusCode::NOT_FOUND,
        Html(shell(app, &json!({ "kind": "lost" }), sheet).await?),
    )
        .into_response())
}

pub async fn page_html(
    State(app): Ctx,
    headers: HeaderMap,
    Path(handle): Path<String>,
    Query(q): Query<Look>,
) -> Reply<Response> {
    let data = match page_data(&app, &headers, &handle, q.draft.is_some()).await {
        Err(p) if p.status == StatusCode::NOT_FOUND => return lost(&app).await,
        r => r?,
    };
    let (name, address) = (
        text(&data["owner"], "name").to_owned(),
        text(&data["owner"], "url").to_owned(),
    );
    let said = |k: &str| {
        data["site"]["header"][k]
            .as_str()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_owned)
    };
    let title = said("title").unwrap_or_else(|| name.clone());
    let sheet = Sheet {
        words: said("words").unwrap_or_else(|| format!("Comics by {name}.")),
        card: format!("{address}/card.png"),
        hidden: false,
        plain: format!(
            "<main><h1>{}</h1><ul>{}</ul></main>",
            escape(&title),
            book_list(&data["books"], &address)
        ),
        feed: Some(format!("{address}/feed.xml")),
        title: if title == name {
            title
        } else {
            format!("{title} by {name}")
        },
        address,
    };
    Ok(private(Html(shell(&app, &data, sheet).await?)))
}

pub async fn book_html(
    State(app): Ctx,
    headers: HeaderMap,
    Path((handle, slug)): Path<(String, String)>,
    Query(q): Query<Look>,
) -> Reply<Response> {
    book_sheet(&app, &headers, &handle, &slug, &q, "book").await
}

/// For putting a comic on another site.
pub async fn embed_html(
    State(app): Ctx,
    headers: HeaderMap,
    Path((handle, slug)): Path<(String, String)>,
    Query(q): Query<Look>,
) -> Reply<Response> {
    book_sheet(&app, &headers, &handle, &slug, &q, "embed").await
}

async fn book_sheet(
    app: &App,
    headers: &HeaderMap,
    handle: &str,
    slug: &str,
    q: &Look,
    kind: &str,
) -> Reply<Response> {
    let mut data = match book_data(app, headers, handle, slug, q.k.as_deref()).await {
        Err(p) if p.status == StatusCode::NOT_FOUND => return lost(app).await,
        r => r?,
    };
    data["kind"] = kind.into();
    let b = &data["book"];
    let (name, base) = (text(&data["owner"], "name"), text(&data["owner"], "url"));
    let words = [text(b, "tagline"), text(b, "blurb")]
        .into_iter()
        .find(|s| !s.is_empty())
        .map_or_else(
            || format!("A comic by {name}."),
            |s| s.chars().take(200).collect(),
        );
    let public = text(b, "visibility") == "public";
    let key =
        q.k.as_deref()
            .map(|k| format!("?k={k}"))
            .unwrap_or_default();
    // The words of the comic, so it can be found and read aloud.
    let opens = if text(b, "visibility") == "link" {
        &key
    } else {
        ""
    };
    let pages = b["pages"].as_array().into_iter().flatten().enumerate().fold(String::new(), |out, (i, p)| {
        let said = p["letters"].as_array().into_iter().flatten().map(|l| escape(text(l, "text"))).filter(|t| !t.is_empty()).collect::<Vec<_>>().join(" ");
        out + &format!("<figure><img src=\"/files/{}/m.webp{}\" alt=\"Page {}\" loading=\"lazy\"><figcaption>{said}</figcaption></figure>", escape(text(p, "image")), escape(opens), i + 1)
    });
    let sheet = Sheet {
        title: format!("{} by {name}", text(b, "title")),
        words,
        address: format!("{base}/{slug}"),
        card: format!("{base}/{slug}/card.png{key}"),
        hidden: !public || kind == "embed",
        plain: format!(
            "<main><h1>{}</h1><p>by <a href=\"{base}\">{}</a></p>{pages}</main>",
            escape(text(b, "title")),
            escape(name)
        ),
        feed: None,
    };
    Ok(private(Html(shell(app, &data, sheet).await?)))
}

pub async fn feed(State(app): Ctx, Path(handle): Path<String>) -> Reply<Response> {
    let data = page_data(&app, &HeaderMap::new(), &handle, false).await?;
    let base = text(&data["owner"], "url");
    let name = escape(text(&data["owner"], "name"));
    let items = data["books"].as_array().into_iter().flatten().fold(String::new(), |out, b| {
        let link = format!("{base}/{}", text(b, "slug"));
        let when = OffsetDateTime::parse(text(b, "published"), &time::format_description::well_known::Rfc3339).ok().and_then(|t| t.format(&Rfc2822).ok()).unwrap_or_default();
        let cover = escape(&format!("<p><a href=\"{link}\"><img src=\"{}/files/{}/m.webp\" alt=\"\"></a></p><p>{}</p>", app.config.public_url, text(b, "first"), escape(text(b, "blurb"))));
        out + &format!("<item><title>{}</title><link>{link}</link><guid isPermaLink=\"false\">{}-{}</guid><pubDate>{when}</pubDate><description>{cover}</description></item>", escape(text(b, "title")), text(b, "id"), b["edition"])
    });
    let xml = format!(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?><rss version=\"2.0\"><channel><title>{name}</title><link>{base}</link><description>Comics by {name}</description>{items}</channel></rss>"
    );
    Ok((
        [
            (header::CONTENT_TYPE, "application/rss+xml; charset=utf-8"),
            (header::CACHE_CONTROL, "public, max-age=600"),
        ],
        xml,
    )
        .into_response())
}

pub async fn page_card(State(app): Ctx, Path(handle): Path<String>) -> Reply<Response> {
    let data = page_data(&app, &HeaderMap::new(), &handle, false).await?;
    let title = data["site"]["header"]["title"]
        .as_str()
        .filter(|t| !t.trim().is_empty())
        .unwrap_or(text(&data["owner"], "name"));
    let covers = data["books"]
        .as_array()
        .into_iter()
        .flatten()
        .take(3)
        .map(|b| card::cover(&b["cover"]))
        .collect();
    card::answer(
        &app,
        card::Card {
            title: title.into(),
            by: format!("@{}", text(&data["owner"], "handle")),
            covers,
            colors: data["site"]["colors"].clone(),
        },
    )
    .await
}

pub async fn book_card(
    State(app): Ctx,
    Path((handle, slug)): Path<(String, String)>,
    Query(q): Query<Look>,
) -> Reply<Response> {
    let data = book_data(&app, &HeaderMap::new(), &handle, &slug, q.k.as_deref()).await?;
    card::answer(
        &app,
        card::Card {
            title: text(&data["book"], "title").into(),
            by: format!("by {}", text(&data["owner"], "name")),
            covers: vec![card::cover(&data["book"]["cover"])],
            colors: data["site"]["colors"].clone(),
        },
    )
    .await
}

// MARK: Who came by
//
// Counted without cookies, and without keeping anything about anyone: a visitor is a hash that only exists in
// memory, made with a secret that changes every day.

pub struct Visitors(Mutex<(Date, [u8; 32], HashSet<Vec<u8>>)>);

impl Default for Visitors {
    fn default() -> Self {
        Visitors(Mutex::new((
            OffsetDateTime::now_utc().date(),
            rand::random(),
            HashSet::new(),
        )))
    }
}

impl Visitors {
    fn today(&self) -> std::sync::MutexGuard<'_, (Date, [u8; 32], HashSet<Vec<u8>>)> {
        let mut v = self.0.lock().unwrap();
        let today = OffsetDateTime::now_utc().date();
        if v.0 != today || v.2.len() > 2_000_000 {
            *v = (today, rand::random(), HashSet::new());
        }
        v
    }

    fn is_new(&self, who: &str, what: &str) -> bool {
        let mut v = self.today();
        let mark = sha([v.1.as_slice(), who.as_bytes(), b"|", what.as_bytes()].concat());
        v.2.insert(mark)
    }

    /// A number for someone, good until midnight. Without the secret it can't be worked out again.
    pub fn mark(&self, who: &str) -> i64 {
        let hash = sha([self.today().1.as_slice(), who.as_bytes()].concat());
        i64::from_be_bytes(hash[..8].try_into().expect("a hash is longer than that"))
    }
}

pub fn is_bot(agent: &str) -> bool {
    let agent = agent.to_lowercase();
    ["bot", "crawl", "spider", "preview"]
        .iter()
        .any(|x| agent.contains(x))
}

#[derive(Deserialize)]
pub struct Visit {
    handle: String,
    slug: Option<String>,
    #[serde(default)]
    finished: bool,
}

pub async fn visit(
    State(app): Ctx,
    From(ip): From,
    headers: HeaderMap,
    Body(b): Body<Visit>,
) -> Reply<StatusCode> {
    app.limits
        .knock(format!("visit|{ip}"), 600, Duration::from_secs(3600))?;
    let agent = headers
        .get(header::USER_AGENT)
        .and_then(|v| v.to_str().ok())
        .unwrap_or_default();
    if is_bot(agent) {
        return Ok(StatusCode::NO_CONTENT);
    }
    let row: Option<(Uuid, Option<Uuid>)> =
        sqlx::query_as("select p.id, (select b.id from api.books b where b.owner = p.id and b.slug = $2) from api.profiles p where p.handle = $1").bind(b.handle.to_lowercase()).bind(b.slug.as_deref()).fetch_optional(&app.db).await?;
    let Some((owner, book)) = row.filter(|r| b.slug.is_none() || r.1.is_some()) else {
        return Err(missing("That page"));
    };
    // People looking at their own page aren’t readers.
    if who(&app, &headers).await?.is_some_and(|m| m.id == owner) {
        return Ok(StatusCode::NO_CONTENT);
    }
    let book = book.unwrap_or_default();
    if app.visitors.is_new(
        &format!("{ip}|{agent}"),
        &format!("{owner}|{book}|{}", b.finished),
    ) {
        let (read, done) = if b.finished { (0, 1) } else { (1, 0) };
        sqlx::query("insert into private.visits (owner, book, day, readers, finished) values ($1, $2, current_date, $3, $4) on conflict (owner, book, day) do update set readers = private.visits.readers + excluded.readers, finished = private.visits.finished + excluded.finished")
            .bind(owner)
            .bind(book)
            .bind(read)
            .bind(done)
            .execute(&app.db)
            .await?;
    }
    Ok(StatusCode::NO_CONTENT)
}

#[derive(Deserialize)]
pub struct Report {
    address: String,
    reason: String,
    #[serde(default)]
    words: String,
}

pub async fn report(State(app): Ctx, From(ip): From, Body(b): Body<Report>) -> Reply<StatusCode> {
    app.limits
        .knock(format!("report|{ip}"), 10, Duration::from_secs(3600))?;
    let short = |s: &str, n| s.chars().take(n).collect::<String>();
    sqlx::query("insert into private.reports (id, address, reason, words) values ($1, $2, $3, $4)")
        .bind(Uuid::now_v7())
        .bind(short(&b.address, 500))
        .bind(short(&b.reason, 60))
        .bind(short(&b.words, 2000))
        .execute(&app.db)
        .await?;
    tracing::warn!(
        "reported: {}",
        short(&b.address, 200).replace(char::is_control, " ")
    );
    Ok(StatusCode::NO_CONTENT)
}

#[test]
fn a_visitor_counts_once() {
    let v = Visitors::default();
    assert!(v.is_new("1.2.3.4|Safari", "book"));
    assert!(!v.is_new("1.2.3.4|Safari", "book"));
    assert!(v.is_new("1.2.3.4|Safari", "page"));
    assert!(v.is_new("1.2.3.5|Safari", "book"));
}
