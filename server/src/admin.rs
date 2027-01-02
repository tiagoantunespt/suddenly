//! Numbers about everything, for whoever runs this server and nobody else: the addresses in ADMIN_EMAIL.

use std::sync::Arc;

use axum::{
    Json,
    extract::{FromRequestParts, Path, Query, State},
    http::request::Parts,
};
use serde::Deserialize;
use serde_json::{Map, Value, json};
use time::{Duration, OffsetDateTime, Time, format_description::well_known::Rfc3339};

use crate::{
    App, Ctx, Reply,
    auth::{Member, who},
    problem::{Problem, problem},
};

/// Someone who has proved that one of those addresses is theirs, in a browser. A Mac's token isn't enough.
pub struct Admin;

pub async fn is_admin(app: &App, m: &Member) -> Reply<bool> {
    if app.config.admins.is_empty() {
        return Ok(false);
    }
    Ok(sqlx::query_scalar("select exists (select 1 from private.users u join private.sessions s on s.user_id = u.id where u.id = $1 and s.id = $2 and s.kind = 'web' and u.email = any($3))").bind(m.id).bind(m.session).bind(&app.config.admins).fetch_one(&app.db).await?)
}

impl FromRequestParts<Arc<App>> for Admin {
    type Rejection = Problem;
    async fn from_request_parts(parts: &mut Parts, app: &Arc<App>) -> Result<Self, Problem> {
        if let Some(m) = who(app, &parts.headers).await?
            && is_admin(app, &m).await?
        {
            return Ok(Admin);
        }
        // The same words as for any address that isn't there.
        Err(problem(404, "missing", "There is nothing at this address."))
    }
}

// MARK: What happened

/// Name, rows with a time `at` and something to count `v`, and how to count them.
const METRICS: &[(&str, &str, &str)] = &[
    (
        "visitors",
        "select at, visitor as v from private.views where kind = 'view'",
        "count(distinct v)",
    ),
    (
        "views",
        "select at, visitor as v from private.views where kind = 'view'",
        "count(*)",
    ),
    (
        "downloads",
        "select at, visitor as v from private.views where kind = 'download'",
        "count(distinct v)",
    ),
    (
        "accounts",
        "select created_at as at, id as v from private.users",
        "count(*)",
    ),
    (
        "active",
        "select at, user_id as v from private.active",
        "count(distinct v)",
    ),
    (
        "comics",
        "select created_at as at, id as v from api.books",
        "count(*)",
    ),
    (
        "pictures",
        "select created_at as at, id as v from private.uses where kind = 'picture' and state = 'done'",
        "count(*)",
    ),
    (
        "scripts",
        "select created_at as at, id as v from private.uses where kind = 'script' and state = 'done'",
        "count(*)",
    ),
    (
        "cost",
        "select created_at as at, cost as v from private.uses where state = 'done'",
        "sum(v)",
    ),
];

/// The time being looked at, cut into `n` hours or days, and as much time before it to compare with.
struct Span {
    n: usize,
    step: i64,
    start: OffsetDateTime,
    before: OffsetDateTime,
    /// As far into the time before as we are into this one, so half a day isn't compared with a whole one.
    so_far: OffsetDateTime,
}

impl Span {
    fn new(days: i64, now: OffsetDateTime) -> Span {
        let (n, step) = if days <= 1 {
            (24, 3600)
        } else {
            (days, 86_400)
        };
        let whole = if days <= 1 {
            now.replace_time(Time::from_hms(now.hour(), 0, 0).expect("an hour"))
        } else {
            now.replace_time(Time::MIDNIGHT)
        };
        let start = whole - Duration::seconds(step * (n - 1));
        let length = Duration::seconds(step * n);
        Span {
            n: n as usize,
            step,
            start,
            before: start - length,
            so_far: now - length,
        }
    }
}

#[derive(Deserialize)]
pub struct Period {
    days: Option<i64>,
}

impl Period {
    fn days(&self) -> i64 {
        self.days
            .filter(|d| [1, 7, 30, 90].contains(d))
            .unwrap_or(30)
    }
}

/// How much of something there was in this time and the time before, and in each hour or day of both.
async fn measure(app: &App, span: &Span, from: &str, count: &str) -> Reply<Value> {
    let sql = format!(
        "select floor(extract(epoch from at - $1)::float8 / $2)::int, ({count})::float8 from ({from}) x where at >= $1 group by 1"
    );
    let found: Vec<(i32, Option<f64>)> = sqlx::query_as(&sql)
        .bind(span.before)
        .bind(span.step as f64)
        .fetch_all(&app.db)
        .await?;
    let mut all = vec![0.0; span.n * 2];
    for (i, v) in found {
        if let Some(slot) = all.get_mut(i as usize) {
            *slot = v.unwrap_or_default();
        }
    }
    // Counted anew, because the same person on two days is still one person.
    let sql = format!(
        "select coalesce({count} filter (where at >= $2), 0)::float8, coalesce({count} filter (where at < $3), 0)::float8 from ({from}) x where at >= $1"
    );
    let (now, before): (f64, f64) = sqlx::query_as(&sql)
        .bind(span.before)
        .bind(span.start)
        .bind(span.so_far)
        .fetch_one(&app.db)
        .await?;
    let (was, is) = all.split_at(span.n);
    Ok(json!({ "now": now, "before": before, "each": is, "was": was }))
}

/// What most visitors have in common: the site they came from, their time zone, their device.
async fn top(app: &App, since: OffsetDateTime, what: &str, only: &str, most: i64) -> Reply<Value> {
    rows(app, &format!("select {what} as name, count(distinct visitor) as n from private.views where at >= $1 and kind = 'view' and {what} is not null and {only} group by 1 order by 2 desc, 1 limit {most}"), since).await
}

/// Where people came from, and how many of them went on to download the app. Only the first page somebody opens knows
/// where they came from, and they may download from another: the same visitor's pages on that day belong together.
/// A name beats "direct", which is also what somebody gets who types the address in the second time.
async fn sources(app: &App, since: OffsetDateTime) -> Reply<Value> {
    rows(app, SOURCES, since).await
}
const SOURCES: &str = "with seen as (
       select source as name, count(distinct visitor) as n from private.views
       where at >= $1 and kind = 'view' and source is not null and area <> 'app' group by 1),
     told as (
       select d.visitor, coalesce(v.source, 'direct') as name,
         row_number() over (partition by d.id order by case when coalesce(v.source, 'direct') = 'direct' then 1 else 0 end, v.at desc) as nth
       from private.views d left join private.views v
         on v.visitor = d.visitor and v.kind = 'view' and v.source is not null and v.area <> 'app' and v.at <= d.at
       where d.at >= $1 and d.kind = 'download'),
     got as (select name, count(distinct visitor) as downloads from told where nth = 1 group by 1)
     select name, coalesce(n, 0) as n, coalesce(downloads, 0) as downloads
     from seen full join got using (name) order by 2 desc, 3 desc, 1 limit 12";

async fn rows(app: &App, sql: &str, since: OffsetDateTime) -> Reply<Value> {
    let sql = format!("select coalesce(jsonb_agg(to_jsonb(x)), '[]') from ({sql}) x");
    Ok(sqlx::query_scalar(&sql)
        .bind(since)
        .fetch_one(&app.db)
        .await?)
}

pub async fn overview(State(app): Ctx, _: Admin, Query(q): Query<Period>) -> Reply<Json<Value>> {
    let days = q.days();
    let span = Span::new(days, OffsetDateTime::now_utc());

    let mut metrics = Map::new();
    for (name, from, count) in METRICS {
        metrics.insert(name.to_string(), measure(&app, &span, from, count).await?);
    }

    let places = rows(
        &app,
        "with v as (
           select v.visitor, v.area,
             case v.area when 'page' then p.name when 'book' then case when b.visibility = 'public' then b.title end when 'blog' then replace(v.article, '-', ' ') end as name,
             case v.area when 'landing' then '/' when 'blog' then '/blog/' || case when v.article > '' then v.article || '/' else '' end when 'page' then '/@' || p.handle when 'book' then case when b.visibility = 'public' then '/@' || p.handle || '/' || b.slug end end as address
           from private.views v left join api.profiles p on p.id = v.owner left join api.books b on b.id = v.book
           where v.at >= $1 and v.kind = 'view' and v.area <> 'app')
         select area, name, address, count(distinct visitor) as n, count(*) as views from v group by 1, 2, 3 order by 4 desc, 5 desc limit 8",
        span.start,
    )
    .await?;

    let models = rows(
        &app,
        "select kind, model, count(*) as n, coalesce(sum(cost), 0)::float8 as cost, count(*) filter (where source = 'trial') as free, coalesce(sum(cost) filter (where source = 'trial'), 0)::float8 as free_cost
         from private.uses where state = 'done' and created_at >= $1 group by 1, 2 order by 4 desc",
        span.start,
    )
    .await?;
    let artists = rows(
        &app,
        "select p.name, p.handle, count(*) filter (where u.kind = 'picture') as pictures, count(*) filter (where u.kind = 'script') as scripts, coalesce(sum(u.cost), 0)::float8 as cost
         from private.uses u left join api.profiles p on p.id = u.user_id where u.state = 'done' and u.created_at >= $1 group by u.user_id, p.name, p.handle order by 5 desc, 3 desc limit 6",
        span.start,
    )
    .await?;
    let trouble = rows(&app, "select kind, code, count(*) as n from private.ai_trouble where at >= $1 group by 1, 2 order by 3 desc", span.start).await?;
    let (busy,): (i64,) = sqlx::query_as("select count(*) from private.uses where state = 'held'")
        .fetch_one(&app.db)
        .await?;

    // How far the people who joined in this time have come.
    let newcomers: Value = sqlx::query_scalar(
        "select to_jsonb(x) from (select count(*) as joined, count(p.id) as page,
           count(*) filter (where exists (select 1 from private.sessions s where s.user_id = u.id and s.kind = 'mac') or exists (select 1 from api.books b where b.owner = u.id)) as mac,
           count(*) filter (where exists (select 1 from api.books b where b.owner = u.id)) as comic,
           count(*) filter (where exists (select 1 from private.uses d where d.user_id = u.id and d.state = 'done')) as drew,
           count(*) filter (where exists (select 1 from private.subscriptions s where s.user_id = u.id and s.plan <> $2 and s.status in ('active', 'trialing'))) as paid
         from private.users u left join api.profiles p on p.id = u.id where u.created_at >= $1) x",
    )
    .bind(span.start)
    .bind(&app.config.plans.free().id)
    .fetch_one(&app.db)
    .await?;

    let people = rows(
        &app,
        "select p.name, p.handle, u.created_at as joined, greatest((select max(at) from private.active a where a.user_id = u.id), (select max(seen_at) from private.sessions s where s.user_id = u.id)) as seen,
           (select count(*) from api.books b where b.owner = u.id) as comics, (select s.plan from private.subscriptions s where s.user_id = u.id and s.status in ('active', 'trialing')) as plan
         from private.users u left join api.profiles p on p.id = u.id where $1::timestamptz is not null order by u.created_at desc limit 8",
        span.start,
    )
    .await?;
    let reports = rows(&app, "select address, reason, words, created_at as at from private.reports where created_at >= $1 order by created_at desc limit 8", span.start).await?;
    let totals: Value = sqlx::query_scalar(
        "select jsonb_build_object('people', (select count(*) from private.users), 'comics', (select count(*) from api.books), 'pictures', (select count(*) from private.files),
           'picture_bytes', (select coalesce(sum(bytes), 0)::bigint from private.files), 'database_bytes', pg_database_size(current_database()), 'counting_since', (select min(at) from private.views))",
    )
    .fetch_one(&app.db)
    .await?;

    Ok(Json(json!({
        "days": days,
        "step": span.step,
        "start": span.start.format(&Rfc3339).map_err(anyhow::Error::from)?,
        "metrics": metrics,
        "pages": places,
        "sources": sources(&app, span.start).await?,
        // All of them: the page adds them up by country.
        "places": top(&app, span.start, "place", "true", 500).await?,
        "systems": top(&app, span.start, "system", "true", 8).await?,
        "browsers": top(&app, span.start, "browser", "true", 8).await?,
        "ai": { "models": models, "artists": artists, "trouble": trouble, "busy": busy, "on": app.config.openrouter_key.is_some() },
        "money": money(&app, span.start).await?,
        "newcomers": newcomers,
        "people": people,
        "weeks": weeks(&app).await?,
        "reports": reports,
        "totals": totals,
        "up": app.started.elapsed().as_secs(),
    })))
}

// MARK: What people made

/// Visits to people's pages and comics, and who read those comics. The nil uuid stands for the page itself.
/// Visits come from `private.views`. Readers come from `private.visits`, which its owner sees as well and which began earlier.
const SEEN: &str = "v as (
     select owner, case area when 'page' then '00000000-0000-0000-0000-000000000000' else book end as book, visitor from private.views
     where at >= $1 and kind = 'view' and owner is not null and (area = 'page' or book is not null)),
   r as (
     select owner, book, readers, finished from private.visits
     where day::timestamp at time zone 'utc' >= $1 and book <> '00000000-0000-0000-0000-000000000000')";

#[derive(Deserialize)]
pub struct Look {
    days: Option<i64>,
    /// person or page
    #[serde(default)]
    by: String,
    #[serde(default)]
    sort: String,
    #[serde(default)]
    q: String,
}

/// The most visited, the most read, or whoever is being looked for.
pub async fn pages(State(app): Ctx, _: Admin, Query(q): Query<Look>) -> Reply<Json<Value>> {
    let since = Span::new(Period { days: q.days }.days(), OffsetDateTime::now_utc()).start;
    let sort = ["visitors", "readers", "finished"]
        .into_iter()
        .find(|s| *s == q.sort)
        .unwrap_or("views");
    let text = q.q.trim().to_lowercase();
    let sql = if q.by == "page" {
        by_page(
            "(a.book = '00000000-0000-0000-0000-000000000000' or b.visibility = 'public') and position($2 in lower(concat_ws(' ', b.title, p.name, '@' || p.handle))) > 0",
        )
    } else {
        format!(
            "with {SEEN},
               vs as (select owner, count(*) as views, count(distinct visitor) as visitors from v group by 1),
               rs as (select owner, sum(readers)::int as readers, sum(finished)::int as finished from r group by 1)
             select p.name, p.handle, coalesce(vs.visitors, 0) as visitors, coalesce(vs.views, 0) as views, coalesce(rs.readers, 0) as readers, coalesce(rs.finished, 0) as finished,
               (select count(*) from api.books b where b.owner = p.id and b.visibility = 'public') as comics
             from api.profiles p left join vs on vs.owner = p.id left join rs on rs.owner = p.id
             where ($2 <> '' or vs.owner is not null or rs.owner is not null) and position($2 in lower(p.name || ' @' || p.handle)) > 0"
        )
    };
    let sql = format!(
        "select coalesce(jsonb_agg(to_jsonb(x)), '[]'), coalesce(max(x.of), 0) from (select *, count(*) over () as of from ({sql}) y order by {sort} desc nulls last, views desc, readers desc nulls last, name limit 100) x"
    );
    let (found, of): (Value, i64) = sqlx::query_as(&sql)
        .bind(since)
        .bind(text)
        .fetch_one(&app.db)
        .await?;
    Ok(Json(json!({ "rows": found, "of": of })))
}

/// One row for each page and comic. What isn't public has neither name nor address here.
fn by_page(only: &str) -> String {
    format!(
        "with {SEEN},
           vs as (select owner, book, count(*) as views, count(distinct visitor) as visitors from v group by 1, 2),
           rs as (select owner, book, sum(readers)::int as readers, sum(finished)::int as finished from r group by 1, 2),
           a as (select * from vs full join rs using (owner, book))
         select case when b.id is null then 'page' else 'book' end as area, case when b.id is null then p.name when b.visibility = 'public' then b.title end as name, p.name as maker, p.handle,
           case when b.id is null then '/@' || p.handle when b.visibility = 'public' then '/@' || p.handle || '/' || b.slug end as address,
           coalesce(a.visitors, 0) as visitors, coalesce(a.views, 0) as views,
           case when b.id is not null then coalesce(a.readers, 0) end as readers, case when b.id is not null then coalesce(a.finished, 0) end as finished
         from a join api.profiles p on p.id = a.owner left join api.books b on b.id = a.book
         where (b.id is not null or a.book = '00000000-0000-0000-0000-000000000000') and {only}"
    )
}

/// Everything about one person's page and comics.
pub async fn person(
    State(app): Ctx,
    _: Admin,
    Path(handle): Path<String>,
    Query(q): Query<Period>,
) -> Reply<Json<Value>> {
    let days = q.days();
    let span = Span::new(days, OffsetDateTime::now_utc());
    let found: Option<(uuid::Uuid, Value)> = sqlx::query_as(
        "select p.id, jsonb_build_object('name', p.name, 'handle', p.handle, 'joined', u.created_at, 'open', (select s.open from api.sites s where s.owner = p.id),
           'seen', greatest((select max(at) from private.active a where a.user_id = p.id), (select max(seen_at) from private.sessions s where s.user_id = p.id)),
           'comics', (select count(*) from api.books b where b.owner = p.id), 'public', (select count(*) from api.books b where b.owner = p.id and b.visibility = 'public'),
           'plan', (select s.plan from private.subscriptions s where s.user_id = p.id and s.status in ('active', 'trialing')))
         from api.profiles p join private.users u on u.id = p.id where p.handle = $1",
    )
    .bind(handle.to_lowercase())
    .fetch_optional(&app.db)
    .await?;
    let Some((id, who)) = found else {
        return Err(problem(404, "nobody", "Nobody has that name."));
    };

    // An id is only hexadecimal digits and dashes, so it can stand in the query itself.
    let views = format!(
        "select at, visitor as v from private.views where kind = 'view' and owner = '{id}'"
    );
    let read = |what: &str| {
        format!(
            "select day::timestamp at time zone 'utc' as at, {what} as v from private.visits where owner = '{id}' and book <> '00000000-0000-0000-0000-000000000000'"
        )
    };
    let drawn = |what: &str, kind: &str| {
        format!(
            "select created_at as at, {what} as v from private.uses where user_id = '{id}' and state = 'done' and kind {kind}"
        )
    };
    let mut metrics = Map::new();
    for (name, from, count) in [
        ("visitors", views.clone(), "count(distinct v)"),
        ("views", views, "count(*)"),
        ("readers", read("readers"), "sum(v)"),
        ("finished", read("finished"), "sum(v)"),
        ("pictures", drawn("id", "= 'picture'"), "count(*)"),
        ("scripts", drawn("id", "= 'script'"), "count(*)"),
        ("cost", drawn("cost", "is not null"), "sum(v)"),
    ] {
        metrics.insert(name.into(), measure(&app, &span, &from, count).await?);
    }
    let mine = format!("owner = '{id}'");
    let pages = rows(
        &app,
        &format!(
            "select * from ({}) y order by views desc, readers desc nulls last, name limit 200",
            by_page(&format!("a.owner = '{id}'"))
        ),
        span.start,
    )
    .await?;
    Ok(Json(json!({
        "days": days,
        "step": span.step,
        "start": span.start.format(&Rfc3339).map_err(anyhow::Error::from)?,
        "who": who,
        "metrics": metrics,
        "pages": pages,
        "sources": top(&app, span.start, "source", &mine, 8).await?,
        "places": top(&app, span.start, "place", &mine, 500).await?,
        "systems": top(&app, span.start, "system", &mine, 8).await?,
        "browsers": top(&app, span.start, "browser", &mine, 8).await?,
        "currency": app.config.plans.currency,
    })))
}

// MARK: Money and people

/// What the plans bring in each month, as Stripe last told us. Years count for a twelfth.
async fn money(app: &App, since: OffsetDateTime) -> Reply<Value> {
    let plans = &app.config.plans;
    type Row = (String, Option<String>, String, bool, bool, i64, i64);
    let found: Vec<Row> = sqlx::query_as(
        "select plan, every, status, ending, frozen, count(*), count(*) filter (where starts_at >= $1) from private.subscriptions where subscription is not null group by 1, 2, 3, 4, 5",
    )
    .bind(since)
    .fetch_all(&app.db)
    .await?;
    let mut each: Vec<(i64, f64)> = vec![(0, 0.0); plans.plans.len()];
    let (mut ending, mut late, mut frozen, mut new) = (0, 0, 0, 0);
    for (plan, every, status, leaves, disputed, n, fresh) in found {
        if status == "past_due" {
            late += n;
        }
        let Some(i) = plans
            .plans
            .iter()
            .position(|p| p.id == plan && p.month > 0)
            .filter(|_| ["active", "trialing"].contains(&status.as_str()))
        else {
            continue;
        };
        let p = &plans.plans[i];
        // Someone in their trial has paid nothing yet.
        let price = if status == "trialing" {
            0.0
        } else if every.as_deref() == Some("year") {
            f64::from(p.year) / 12.0
        } else {
            f64::from(p.month)
        };
        each[i].0 += n;
        each[i].1 += price * n as f64;
        new += fresh;
        ending += if leaves { n } else { 0 };
        frozen += if disputed { n } else { 0 };
    }
    let list: Vec<Value> = plans
        .plans
        .iter()
        .zip(&each)
        .filter(|(p, _)| p.month > 0)
        .map(|(p, (n, sum))| json!({ "id": p.id, "name": p.name, "people": n, "month": sum }))
        .collect();
    Ok(json!({
        "currency": plans.currency, "month": each.iter().map(|e| e.1).sum::<f64>(), "people": each.iter().map(|e| e.0).sum::<i64>(),
        "new": new, "ending": ending, "late": late, "frozen": frozen, "plans": list, "on": app.config.stripe_key.is_some(),
    }))
}

/// Of the people who joined in each of the last eight weeks, how many came back in the weeks after.
async fn weeks(app: &App) -> Reply<Value> {
    let found: Vec<(time::Date, i64, Vec<i32>, Vec<i64>)> = sqlx::query_as(
        "with p as (select id, date_trunc('week', created_at at time zone 'utc') as w from private.users where created_at at time zone 'utc' >= date_trunc('week', now() at time zone 'utc') - interval '7 weeks'),
           back as (select p.w, (extract(epoch from date_trunc('week', a.at at time zone 'utc') - p.w) / 604800)::int as i, count(distinct p.id) as n from p join private.active a on a.user_id = p.id group by 1, 2)
         select s.w::date, s.n, coalesce(array_agg(b.i order by b.i) filter (where b.i > 0), '{}'), coalesce(array_agg(b.n order by b.i) filter (where b.i > 0), '{}')
         from (select w, count(*) as n from p group by 1) s left join back b on b.w = s.w group by 1, 2 order by 1",
    )
    .fetch_all(&app.db)
    .await?;
    let today = OffsetDateTime::now_utc().date();
    let out = found.into_iter().map(|(w, n, at, back)| {
        // Weeks that haven't come yet stay empty, weeks nobody came back in are zero.
        let gone = (today - w).whole_days() / 7;
        let each: Vec<i64> = (1..=gone.min(7))
            .map(|i| {
                at.iter()
                    .position(|x| i64::from(*x) == i)
                    .map_or(0, |k| back[k])
            })
            .collect();
        json!({ "week": w.to_string(), "people": n, "back": each })
    });
    Ok(out.collect())
}

// MARK: What is happening

pub async fn live(State(app): Ctx, _: Admin) -> Reply<Json<Value>> {
    let here: Vec<Value> = app
        .here
        .all()
        .iter()
        .take(200)
        .map(|g| json!({ "area": g.spot.area, "screen": g.spot.screen, "name": g.spot.name, "address": g.spot.address, "place": g.place, "system": g.system, "seconds": g.since.elapsed().as_secs(), "you": g.you }))
        .collect();
    let found: Vec<(i32, i64)> = sqlx::query_as("select floor(extract(epoch from now() - at) / 60)::int, count(*) from private.views where at > now() - interval '30 minutes' and kind = 'view' group by 1").fetch_all(&app.db).await?;
    let mut minutes = [0; 30];
    for (ago, n) in found {
        if let Some(slot) = 29usize.checked_sub(ago.max(0) as usize) {
            minutes[slot] = n;
        }
    }
    let news = rows(
        &app,
        "select * from (
           (select u.created_at as at, 'joined' as what, p.name as who, null as about from private.users u left join api.profiles p on p.id = u.id order by 1 desc limit 20)
           union all (select b.created_at, 'comic', p.name, case when b.visibility = 'public' then b.title end from api.books b join api.profiles p on p.id = b.owner order by 1 desc limit 20)
           union all (select u.created_at, u.kind, p.name, null from private.uses u left join api.profiles p on p.id = u.user_id where u.state = 'done' order by 1 desc limit 40)
           union all (select at, 'download', null, place from private.views where kind = 'download' order by 1 desc limit 20)
           union all (select s.created_at, 'mac', p.name, null from private.sessions s left join api.profiles p on p.id = s.user_id where s.kind = 'mac' order by 1 desc limit 20)
           union all (select s.starts_at, 'plan', p.name, s.plan from private.subscriptions s left join api.profiles p on p.id = s.user_id where s.status in ('active', 'trialing') and s.starts_at is not null order by 1 desc limit 20)
           union all (select created_at, 'report', null, null from private.reports order by 1 desc limit 20)
         ) x where at > $1 order by at desc limit 40",
        OffsetDateTime::now_utc() - Duration::days(30),
    )
    .await?;
    Ok(Json(
        json!({ "here": here, "minutes": minutes, "news": news }),
    ))
}

#[test]
fn compares_like_with_like() {
    let now = OffsetDateTime::parse("2026-12-30T15:20:00Z", &Rfc3339).unwrap();
    let s = Span::new(7, now);
    let say = |t: OffsetDateTime| t.format(&Rfc3339).unwrap();
    assert_eq!(
        (s.n, say(s.start), say(s.before), say(s.so_far)),
        (
            7,
            "2026-12-24T00:00:00Z".into(),
            "2026-12-17T00:00:00Z".into(),
            "2026-12-23T15:20:00Z".into()
        )
    );
    let s = Span::new(1, now);
    assert_eq!(
        (s.n, say(s.start), say(s.so_far)),
        (
            24,
            "2026-12-29T16:00:00Z".into(),
            "2026-12-29T15:20:00Z".into()
        )
    );
}
