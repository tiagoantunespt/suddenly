//! Plans, what is left of them, and Stripe.
//!
//! Stripe is the only one who knows whether someone has paid. Whatever event arrives, in whatever order, the server
//! asks Stripe how the subscription stands now and copies that.

use std::sync::Arc;

use std::{collections::HashMap, time::Duration};

use axum::{Json, body::Bytes, extract::State, http::HeaderMap};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use time::{Month, OffsetDateTime};
use uuid::Uuid;

use crate::{
    App, Ctx, Reply,
    auth::{Member, sign},
    config::{Config, Plan},
    mail,
    problem::{Body, Problem, problem},
};

const VERSION: &str = "2026-09-30.endive";
/// Tells our checkouts apart in Stripe’s dashboard.
const LABEL: &str = "suddenly_kwtmzrpa";

/// How long people can take back a plan they bought. It is the law in the EU, and everybody gets it.
const UNDO: time::Duration = time::Duration::days(14);
const RUNNING: &[&str] = &["active", "trialing", "past_due"];

/// What someone may still do.
#[derive(Serialize)]
pub struct Allowance {
    pub plan: Plan,
    /// How Stripe describes the subscription: active, past_due, canceled… or "none".
    pub status: String,
    pub every: Option<String>,
    #[serde(with = "time::serde::rfc3339::option")]
    pub until: Option<OffsetDateTime>,
    #[serde(with = "time::serde::rfc3339::option")]
    pub renews: Option<OffsetDateTime>,
    pub ending: bool,
    pub frozen: bool,
    /// Until when the plan can be taken back, for someone who just bought it.
    #[serde(with = "time::serde::rfc3339::option")]
    pub undo: Option<OffsetDateTime>,
    pub pictures_used: i64,
    pub scripts_used: i64,
    #[serde(skip)]
    pub since: OffsetDateTime,
}

impl Allowance {
    pub fn is_paid(&self) -> bool {
        self.plan.month > 0
    }
    pub fn source(&self) -> &'static str {
        if self.is_paid() { "plan" } else { "trial" }
    }
}

#[derive(sqlx::FromRow)]
struct Row {
    plan: String,
    every: Option<String>,
    status: String,
    starts_at: Option<OffsetDateTime>,
    ends_at: Option<OffsetDateTime>,
    ending: bool,
    frozen: bool,
    bought_at: Option<OffsetDateTime>,
}

fn plus_months(t: OffsetDateTime, n: i32) -> OffsetDateTime {
    let total = t.year() * 12 + t.month() as i32 - 1 + n;
    let (year, month) = (
        total.div_euclid(12),
        Month::try_from(total.rem_euclid(12) as u8 + 1).expect("1 to 12"),
    );
    let day = t.day().min(month.length(year));
    t.replace_day(1)
        .and_then(|t| t.replace_year(year))
        .and_then(|t| t.replace_month(month))
        .and_then(|t| t.replace_day(day))
        .unwrap_or(t)
}

/// Pictures come every month, also when someone pays by the year. Finds the month we are in.
fn month_around(start: OffsetDateTime, now: OffsetDateTime) -> (OffsetDateTime, OffsetDateTime) {
    let mut n =
        ((now.year() - start.year()) * 12 + now.month() as i32 - start.month() as i32).max(0);
    if n > 0 && plus_months(start, n) > now {
        n -= 1;
    }
    (plus_months(start, n), plus_months(start, n + 1))
}

pub fn day(t: OffsetDateTime) -> String {
    format!("on {} {}", t.day(), t.month())
}

pub async fn allowance(app: &App, who: Uuid) -> Reply<Allowance> {
    let row: Option<Row> = sqlx::query_as("select plan, every, status, starts_at, ends_at, ending, frozen, case when not exists (select from private.withdrawals w where w.subscription = s.subscription) then bought_at end as bought_at from private.subscriptions s where user_id = $1").bind(who).fetch_optional(&app.db).await?;
    let plans = &app.config.plans;
    let now = OffsetDateTime::now_utc();
    let paid = row
        .as_ref()
        .filter(|r| ["active", "trialing"].contains(&r.status.as_str()))
        .and_then(|r| plans.get(&r.plan))
        .filter(|p| p.month > 0);
    let (plan, since, until) = match (paid, row.as_ref().and_then(|r| r.starts_at)) {
        (Some(p), Some(start)) => {
            let (a, b) = month_around(start, now);
            (p.clone(), a, Some(b))
        }
        _ => (plans.free().clone(), OffsetDateTime::UNIX_EPOCH, None),
    };
    let source = if plan.month > 0 { "plan" } else { "trial" };
    let (pictures_used, scripts_used): (i64, i64) =
        sqlx::query_as("select count(*) filter (where kind = 'picture'), count(*) filter (where kind = 'script') from private.uses where user_id = $1 and source = $2 and created_at >= $3").bind(who).bind(source).bind(since).fetch_one(&app.db).await?;
    let frozen = row.as_ref().is_some_and(|r| r.frozen);
    let mut plan = plan;
    if frozen {
        plan.pictures = 0;
        plan.scripts = 0;
    }
    Ok(Allowance {
        status: row.as_ref().map_or("none".into(), |r| r.status.clone()),
        every: row.as_ref().and_then(|r| r.every.clone()),
        renews: row.as_ref().and_then(|r| r.ends_at),
        ending: row.as_ref().is_some_and(|r| r.ending),
        undo: row
            .as_ref()
            .filter(|r| RUNNING.contains(&r.status.as_str()))
            .and_then(|r| r.bought_at)
            .map(|t| t + UNDO)
            .filter(|t| *t > now),
        plan,
        since,
        until,
        frozen,
        pictures_used,
        scripts_used,
    })
}

pub async fn plans(State(app): Ctx) -> Json<Value> {
    Json(json!({ "currency": app.config.plans.currency, "plans": app.config.plans.plans }))
}

// MARK: Asking Stripe

/// Stripe takes forms, with nested names like `line_items[0][price]`.
pub async fn stripe(
    http: &reqwest::Client,
    c: &Config,
    method: reqwest::Method,
    path: &str,
    form: &[(String, String)],
    once: Option<String>,
) -> Reply<Value> {
    let Some(key) = &c.stripe_key else {
        return Err(problem(
            503,
            "not_set_up",
            "This server can’t take payments yet (STRIPE_KEY).",
        ));
    };
    let mut r = http
        .request(method.clone(), format!("{}/v1/{path}", c.stripe_url))
        .bearer_auth(key)
        .header("Stripe-Version", VERSION)
        .timeout(Duration::from_secs(25));
    r = if method == reqwest::Method::GET {
        r.query(form)
    } else {
        r.form(form)
    };
    if let Some(k) = once {
        r = r.header("Idempotency-Key", k);
    }
    let away = || {
        problem(
            502,
            "stripe_away",
            "The payment page can’t be reached right now. Try again in a moment.",
        )
    };
    let a = r.send().await.map_err(|e| {
        tracing::error!("stripe: {}", e.without_url());
        away()
    })?;
    let ok = a.status().is_success();
    let root: Value = a.json().await.map_err(|_| away())?;
    if ok {
        return Ok(root);
    }
    tracing::error!(
        "stripe refused {path}: {} {}",
        root["error"]["code"],
        root["error"]["message"]
    );
    Err(away())
}

fn f(pairs: &[(&str, &str)]) -> Vec<(String, String)> {
    pairs
        .iter()
        .map(|(a, b)| (a.to_string(), b.to_string()))
        .collect()
}

fn product(plan: &str) -> String {
    format!("suddenly_{plan}")
}

fn lookup(plan: &str, every: &str) -> String {
    format!("suddenly_{plan}_{every}")
}

async fn customer(app: &App, who: Uuid) -> Reply<String> {
    if let Some((Some(id),)) = sqlx::query_as::<_, (Option<String>,)>(
        "select customer from private.subscriptions where user_id = $1",
    )
    .bind(who)
    .fetch_optional(&app.db)
    .await?
    {
        return Ok(id);
    }
    let (email,): (String,) = sqlx::query_as("select email from private.users where id = $1")
        .bind(who)
        .fetch_one(&app.db)
        .await?;
    let c = stripe(
        &app.http,
        &app.config,
        reqwest::Method::POST,
        "customers",
        &f(&[("email", &email), ("metadata[user]", &who.to_string())]),
        Some(format!("customer-{who}")),
    )
    .await?;
    let id = c["id"]
        .as_str()
        .ok_or_else(|| anyhow::anyhow!("a customer without an id"))?
        .to_owned();
    // Two tabs at once: the first one in stays.
    let (kept,): (String,) = sqlx::query_as("insert into private.subscriptions (user_id, customer) values ($1, $2) on conflict (user_id) do update set customer = coalesce(private.subscriptions.customer, excluded.customer) returning customer").bind(who).bind(&id).fetch_one(&app.db).await?;
    Ok(kept)
}

#[derive(Deserialize)]
pub struct Buy {
    plan: String,
    every: String,
}

pub fn home(c: &Config) -> &str {
    c.dev_origin.as_deref().unwrap_or(&c.public_url)
}

/// Sends someone to Stripe to pay. Those who already subscribe go to the portal instead, or they would pay twice.
pub async fn checkout(State(app): Ctx, member: Member, Body(b): Body<Buy>) -> Reply<Json<Value>> {
    let plan = app
        .config
        .plans
        .get(&b.plan)
        .filter(|p| p.month > 0)
        .ok_or_else(|| problem(400, "no_plan", "There is no such plan."))?;
    let every = if b.every == "year" { "year" } else { "month" };
    let now = allowance(&app, member.id).await?;
    if ["active", "trialing", "past_due", "unpaid"].contains(&now.status.as_str()) {
        return portal(State(app), member).await;
    }
    let prices = stripe(
        &app.http,
        &app.config,
        reqwest::Method::GET,
        "prices",
        &f(&[
            ("lookup_keys[]", &lookup(&plan.id, every)),
            ("active", "true"),
        ]),
        None,
    )
    .await?;
    let price = prices["data"][0]["id"].as_str().ok_or_else(|| {
        tracing::error!(
            "Stripe has no price called {}. Run scripts/stripe.sh.",
            lookup(&plan.id, every)
        );
        problem(503, "not_set_up", "This plan isn’t on sale yet.")
    })?;
    let home = home(&app.config);
    let mut form = f(&[
        ("mode", "subscription"),
        ("customer", &customer(&app, member.id).await?),
        ("line_items[0][price]", price),
        ("line_items[0][quantity]", "1"),
        ("client_reference_id", &member.id.to_string()),
        ("success_url", &format!("{home}/app/plan?paid=1")),
        ("cancel_url", &format!("{home}/app/plan")),
        ("integration_identifier", LABEL),
        ("allow_promotion_codes", "true"),
    ]);
    if app.config.legal.is_some() {
        form.push((
            "custom_text[submit][message]".into(),
            format!("By subscribing you agree to the [terms]({home}/terms). It renews by itself until you stop it. For 14 days you can withdraw and get everything back."),
        ));
    }
    if app.config.stripe_tax {
        form.extend(f(&[
            ("automatic_tax[enabled]", "true"),
            ("customer_update[address]", "auto"),
            ("tax_id_collection[enabled]", "true"),
            ("customer_update[name]", "auto"),
        ]));
    }
    let s = stripe(
        &app.http,
        &app.config,
        reqwest::Method::POST,
        "checkout/sessions",
        &form,
        None,
    )
    .await?;
    Ok(Json(json!({ "url": s["url"] })))
}

/// Changing plan, card or address, receipts, and leaving: all on Stripe’s own page.
pub async fn portal(State(app): Ctx, member: Member) -> Reply<Json<Value>> {
    let c = customer(&app, member.id).await?;
    let s = stripe(
        &app.http,
        &app.config,
        reqwest::Method::POST,
        "billing_portal/sessions",
        &f(&[
            ("customer", &c),
            ("return_url", &format!("{}/app/plan", home(&app.config))),
        ]),
        None,
    )
    .await?;
    Ok(Json(json!({ "url": s["url"] })))
}

/// Ends a subscription at once, for someone closing their account.
pub async fn end_now(app: &App, who: Uuid) -> Reply<()> {
    let row: Option<(Option<String>, String)> =
        sqlx::query_as("select subscription, status from private.subscriptions where user_id = $1")
            .bind(who)
            .fetch_optional(&app.db)
            .await?;
    if let Some((Some(id), status)) = row
        && !["canceled", "incomplete_expired", "none"].contains(&status.as_str())
    {
        stripe(
            &app.http,
            &app.config,
            reqwest::Method::DELETE,
            &format!("subscriptions/{id}"),
            &[],
            None,
        )
        .await?;
    }
    Ok(())
}

#[derive(Deserialize)]
pub struct Withdrawal {
    name: String,
}

/// Takes a plan back in the days after buying it, without a reason. The plan ends now. The money goes back by hand, in
/// Stripe, because our key can’t move any.
pub async fn withdraw(
    State(app): Ctx,
    member: Member,
    Body(w): Body<Withdrawal>,
) -> Reply<Json<Value>> {
    let name = w.name.trim();
    if name.is_empty() || name.chars().count() > 200 || name.contains(char::is_control) {
        return Err(problem(400, "bad_name", "Write your name."));
    }
    let bought: Option<(String, String, String, String)> = sqlx::query_as(
        "select s.customer, s.subscription, s.plan, u.email from private.subscriptions s join private.users u on u.id = s.user_id
         where s.user_id = $1 and s.status = any($2) and s.bought_at > now() - interval '14 days'",
    )
    .bind(member.id)
    .bind(RUNNING)
    .fetch_optional(&app.db)
    .await?;
    let Some((customer, subscription, plan, email)) = bought else {
        return Err(problem(
            409,
            "too_late",
            "There is no plan to withdraw from. That is possible for 14 days after buying one.",
        ));
    };
    let plan = app.config.plans.get(&plan).map_or(plan, |p| p.name.clone());
    // Written down first. What someone has said counts, also when Stripe can’t be reached.
    let (at,): (OffsetDateTime,) = sqlx::query_as(
        "insert into private.withdrawals (subscription, user_id, name, email, plan) values ($1, $2, $3, $4, $5)
         on conflict (subscription) do update set name = excluded.name returning at",
    )
    .bind(&subscription)
    .bind(member.id)
    .bind(name)
    .bind(&email)
    .bind(&plan)
    .fetch_one(&app.db)
    .await?;
    let ended = async {
        end_now(&app, member.id).await?;
        sync(&app, &subscription).await
    }
    .await;
    if let Err(p) = &ended {
        tracing::error!(
            "{subscription} was withdrawn from but still runs: {}",
            p.message
        );
    }
    let when = when(at);
    let ours = app
        .config
        .legal
        .iter()
        .map(|l| &l.email)
        .chain(&app.config.admins)
        .next();
    mail::post(
        &app,
        email.clone(),
        format!("You have withdrawn from {plan}"),
        format!(
            "We have received this from you:\n\n    I withdraw from my contract for the Suddenly plan {plan}.\n\n    Name: {name}\n    Email: {email}\n    Subscription: {subscription}\n    Sent: {when}\n\nThe plan has ended. Everything you paid for it comes back to you within 14 days, the way you paid. Your comics and your page stay.\n{}",
            ours.map(|o| format!("\nQuestions? Write to {o}.\n"))
                .unwrap_or_default()
        ),
    );
    if let Some(ours) = ours {
        mail::post(
            &app,
            ours.clone(),
            format!("Refund {name}: withdrawn from {plan}"),
            format!(
                "{name} ({email}) withdrew from {plan} on {when}.\n\nGive back everything paid for {subscription} within 14 days:\n\n    https://dashboard.stripe.com/customers/{customer}\n{}",
                if ended.is_ok() {
                    ""
                } else {
                    "\nThe subscription could not be ended, so cancel it there as well.\n"
                }
            ),
        );
    }
    Ok(Json(
        json!({ "at": at.format(&time::format_description::well_known::Rfc3339).map_err(anyhow::Error::from)?, "email": email }),
    ))
}

// MARK: Hearing from Stripe

/// Checks that an event was signed by Stripe in the last five minutes.
fn is_signed(secret: &str, header: &str, body: &[u8], now: i64) -> bool {
    let mut at = None;
    let mut signatures = Vec::new();
    for part in header.split(',') {
        match part.trim().split_once('=') {
            Some(("t", v)) => at = v.parse::<i64>().ok(),
            Some(("v1", v)) => signatures.extend(hex::decode(v)),
            _ => {}
        }
    }
    let Some(at) = at.filter(|t| (now - t).abs() <= 300) else {
        return false;
    };
    let mut signed = format!("{at}.").into_bytes();
    signed.extend_from_slice(body);
    let want = sign(secret, &signed);
    signatures
        .iter()
        .any(|s| bool::from(subtle::ConstantTimeEq::ct_eq(s.as_slice(), want.as_slice())))
}

pub async fn webhook(State(app): Ctx, headers: HeaderMap, body: Bytes) -> Reply<Json<Value>> {
    let secret = app
        .config
        .stripe_webhook_secret
        .as_deref()
        .ok_or_else(|| problem(503, "not_set_up", "STRIPE_WEBHOOK_SECRET is missing."))?;
    let header = headers
        .get("stripe-signature")
        .and_then(|v| v.to_str().ok())
        .unwrap_or_default();
    if !is_signed(
        secret,
        header,
        &body,
        OffsetDateTime::now_utc().unix_timestamp(),
    ) {
        return Err(problem(
            400,
            "bad_signature",
            "That didn’t come from Stripe.",
        ));
    }
    let event: Value = serde_json::from_slice(&body)?;
    let id = event["id"].as_str().unwrap_or_default();
    if sqlx::query("select 1 from private.stripe_events where id = $1")
        .bind(id)
        .fetch_optional(&app.db)
        .await?
        .is_some()
    {
        return Ok(Json(json!({ "seen": true })));
    }
    handle(&app, &event).await?;
    // Written down last: if anything above failed, Stripe tries again.
    sqlx::query("insert into private.stripe_events (id) values ($1) on conflict do nothing")
        .bind(id)
        .execute(&app.db)
        .await?;
    Ok(Json(json!({ "ok": true })))
}

async fn handle(app: &Arc<App>, event: &Value) -> Reply<()> {
    let kind = event["type"].as_str().unwrap_or_default();
    let o = &event["data"]["object"];
    let id = |v: &Value| v.as_str().or_else(|| v["id"].as_str()).map(str::to_owned);
    match kind {
        "checkout.session.completed"
        | "checkout.session.async_payment_succeeded"
        | "checkout.session.async_payment_failed" => {
            if let Some(s) = id(&o["subscription"]) {
                sync(app, &s).await?;
                confirm(app, &s).await?;
            }
        }
        k if k.starts_with("customer.subscription.") => {
            if let Some(s) = id(&o["id"]) {
                sync(app, &s).await?;
            }
        }
        "invoice.paid" | "invoice.payment_failed" => {
            // Newer versions of the API moved this one level down.
            if let Some(s) = id(&o["parent"]["subscription_details"]["subscription"])
                .or_else(|| id(&o["subscription"]))
            {
                sync(app, &s).await?;
            }
        }
        "charge.dispute.created" | "radar.early_fraud_warning.created" => {
            freeze(app, o, true).await?
        }
        "charge.dispute.closed" if o["status"] == "won" => freeze(app, o, false).await?,
        // The money is back with them. Whether the plan goes on is a decision for a person, in Stripe.
        "charge.refunded" => tracing::info!("refunded: {}", o["id"]),
        _ => {}
    }
    Ok(())
}

/// What was agreed, in a letter that people can keep. The law wants that, and it is good to have.
async fn confirm(app: &Arc<App>, subscription: &str) -> Reply<()> {
    let Some(legal) = &app.config.legal else {
        return Ok(());
    };
    let bought: Option<(String, String, Option<OffsetDateTime>, String)> = sqlx::query_as(
        "update private.subscriptions s set confirmed = s.subscription from private.users u
         where u.id = s.user_id and s.subscription = $1 and s.status = 'active' and s.confirmed is distinct from s.subscription
         returning s.plan, s.every, s.bought_at, u.email",
    )
    .bind(subscription)
    .fetch_optional(&app.db)
    .await?;
    let Some((plan, every, Some(at), email)) = bought else {
        return Ok(());
    };
    let Some(plan) = app.config.plans.get(&plan) else {
        return Ok(());
    };
    let price = if every == "year" {
        plan.year
    } else {
        plan.month
    };
    let (home, until) = (home(&app.config), at + UNDO);
    mail::post(
        app,
        email,
        format!("Your Suddenly plan: {}", plan.name),
        format!(
            "Thank you. {name} is on.\n\n    Plan: Suddenly {name}, {pictures} pictures and {scripts} scripts every month\n    Price: {price} {currency} every {every}, less any discount you had\n    Bought: {bought}\n    Subscription: {subscription}\n\nIt renews every {every} until you stop it, which you can do at any time:\n\n    {home}/app/plan\n\nUntil {until} you can withdraw from this contract without giving a reason, and get back everything you paid. Press \"Withdraw from contract\" at the same address, or write to {ours}.\n\nThe terms: {home}/terms\n\n{seller}, {address}\n",
            name = plan.name,
            pictures = plan.pictures,
            scripts = plan.scripts,
            currency = app.config.plans.currency.to_uppercase(),
            bought = when(at),
            until = when(until),
            ours = legal.email,
            seller = legal.name,
            address = legal.address,
        ),
    );
    Ok(())
}

fn when(t: OffsetDateTime) -> String {
    let (day, month, year) = (t.day(), t.month(), t.year());
    format!(
        "{day} {month} {year} at {:02}:{:02} UTC",
        t.hour(),
        t.minute()
    )
}

/// A dispute names a charge, and the charge names the customer.
async fn freeze(app: &App, o: &Value, frozen: bool) -> Reply<()> {
    let Some(charge) = o["charge"].as_str() else {
        return Ok(());
    };
    let c = stripe(
        &app.http,
        &app.config,
        reqwest::Method::GET,
        &format!("charges/{charge}"),
        &[],
        None,
    )
    .await?;
    if let Some(customer) = c["customer"].as_str() {
        tracing::warn!(
            "drawing {} for {customer}",
            if frozen { "paused" } else { "back on" }
        );
        sqlx::query(
            "update private.subscriptions set frozen = $2, updated_at = now() where customer = $1",
        )
        .bind(customer)
        .bind(frozen)
        .execute(&app.db)
        .await?;
    }
    Ok(())
}

/// Copies how a subscription stands.
async fn sync(app: &App, subscription: &str) -> Reply<()> {
    let s = stripe(
        &app.http,
        &app.config,
        reqwest::Method::GET,
        &format!("subscriptions/{subscription}"),
        &f(&[("expand[]", "items.data.price")]),
        None,
    )
    .await?;
    let item = &s["items"]["data"][0];
    let at = |v: &Value| {
        v.as_i64()
            .and_then(|t| OffsetDateTime::from_unix_timestamp(t).ok())
    };
    let starts = at(&item["current_period_start"]).or_else(|| at(&s["current_period_start"]));
    let ends = at(&item["current_period_end"]).or_else(|| at(&s["current_period_end"]));
    let key = item["price"]["lookup_key"].as_str().unwrap_or_default();
    // After a price change the name belongs to the new price, but people go on paying the old one: then the product tells.
    let made = item["price"]["product"].as_str().unwrap_or_default();
    let Some(plan) = app.config.plans.plans.iter().find(|p| {
        product(&p.id) == made || ["month", "year"].iter().any(|e| lookup(&p.id, e) == key)
    }) else {
        tracing::error!(
            "subscription {subscription} is for a price we don’t know: {key:?} of {made:?}"
        );
        return Ok(());
    };
    let customer = s["customer"]
        .as_str()
        .or_else(|| s["customer"]["id"].as_str())
        .unwrap_or_default();
    // An old subscription ending must not undo a newer one that is running.
    let r = sqlx::query(
        "update private.subscriptions set subscription = $2, plan = $3, every = $4, status = $5, starts_at = $6, ends_at = $7, ending = $8, bought_at = $9, updated_at = now()
         where customer = $1 and (subscription is null or subscription = $2 or status not in ('active', 'trialing', 'past_due'))",
    )
    .bind(customer)
    .bind(subscription)
    .bind(&plan.id)
    .bind(item["price"]["recurring"]["interval"].as_str())
    .bind(s["status"].as_str().unwrap_or("none"))
    .bind(starts)
    .bind(ends)
    .bind(s["cancel_at_period_end"].as_bool().unwrap_or(false) || s["cancel_at"].is_i64())
    .bind(at(&s["start_date"]))
    .execute(&app.db)
    .await?;
    if r.rows_affected() == 0 {
        tracing::warn!(
            "subscription {subscription} belongs to nobody we know, or to someone with a newer one"
        );
    }
    Ok(())
}

// MARK: Setting Stripe up

/// Makes a product for each plan and prices for a month and a year. Safe to run again after changing plans.toml:
/// a changed price replaces the old one for new subscribers, and people who already pay go on paying what they did.
pub async fn set_up(c: &Config) -> anyhow::Result<()> {
    let http = reqwest::Client::new();
    let plain = |p: Problem| anyhow::anyhow!("{}", p.message);
    for plan in c.plans.plans.iter().filter(|p| p.month > 0) {
        let product = product(&plan.id);
        let form = f(&[
            ("name", &format!("Suddenly {}", plan.name)),
            ("description", &plan.words),
        ]);
        let known = stripe(
            &http,
            c,
            reqwest::Method::GET,
            "products",
            &f(&[("ids[]", &product)]),
            None,
        )
        .await
        .map_err(plain)?;
        if known["data"].as_array().is_some_and(|a| !a.is_empty()) {
            stripe(
                &http,
                c,
                reqwest::Method::POST,
                &format!("products/{product}"),
                &form,
                None,
            )
            .await
            .map_err(plain)?;
        } else {
            stripe(
                &http,
                c,
                reqwest::Method::POST,
                "products",
                &[form, f(&[("id", &product)])].concat(),
                None,
            )
            .await
            .map_err(plain)?;
        }
        for (every, amount) in [("month", plan.month), ("year", plan.year)] {
            let (key, cents) = (lookup(&plan.id, every), (amount * 100).to_string());
            let old = stripe(
                &http,
                c,
                reqwest::Method::GET,
                "prices",
                &f(&[("lookup_keys[]", &key), ("active", "true")]),
                None,
            )
            .await
            .map_err(plain)?;
            if old["data"][0]["unit_amount"] == amount * 100
                && old["data"][0]["currency"] == c.plans.currency.as_str()
            {
                println!("{key}: already right");
                continue;
            }
            let form = f(&[
                ("product", &product),
                ("currency", &c.plans.currency),
                ("unit_amount", &cents),
                ("recurring[interval]", every),
                ("lookup_key", &key),
                ("transfer_lookup_key", "true"),
            ]);
            stripe(&http, c, reqwest::Method::POST, "prices", &form, None)
                .await
                .map_err(plain)?;
            println!("{key}: {amount} {} a {every}", c.plans.currency);
        }
    }
    println!(
        "\nNow add a webhook in Stripe for {}/api/stripe/webhook with these events:\n  {}\nand put its signing secret in STRIPE_WEBHOOK_SECRET.",
        c.public_url,
        EVENTS.join("\n  ")
    );
    println!(
        "In the customer portal’s settings, let people switch between these products and cancel."
    );
    Ok(())
}

pub const EVENTS: &[&str] = &[
    "checkout.session.completed",
    "checkout.session.async_payment_succeeded",
    "checkout.session.async_payment_failed",
    "customer.subscription.created",
    "customer.subscription.updated",
    "customer.subscription.deleted",
    "invoice.paid",
    "invoice.payment_failed",
    "charge.refunded",
    "charge.dispute.created",
    "charge.dispute.closed",
    "radar.early_fraud_warning.created",
];

/// For tests and the stand-in: signs an event the way Stripe does.
pub fn signature(secret: &str, body: &[u8], at: i64) -> String {
    let mut signed = format!("{at}.").into_bytes();
    signed.extend_from_slice(body);
    format!("t={at},v1={}", hex::encode(sign(secret, &signed)))
}

pub fn parse_form(body: &str) -> HashMap<String, String> {
    reqwest::Url::parse(&format!("http://x/?{body}"))
        .map(|u| {
            u.query_pairs()
                .map(|(a, b)| (a.into_owned(), b.into_owned()))
                .collect()
        })
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;
    use time::macros::datetime;

    #[test]
    fn months_end_where_months_end() {
        let start = datetime!(2026-01-31 10:00 UTC);
        assert_eq!(
            month_around(start, datetime!(2026-02-10 0:00 UTC)),
            (start, datetime!(2026-02-28 10:00 UTC))
        );
        assert_eq!(
            month_around(start, datetime!(2026-02-28 11:00 UTC)),
            (
                datetime!(2026-02-28 10:00 UTC),
                datetime!(2026-03-31 10:00 UTC)
            )
        );
        assert_eq!(
            month_around(start, start),
            (start, datetime!(2026-02-28 10:00 UTC))
        );
        let year = datetime!(2026-12-15 8:00 UTC);
        assert_eq!(
            month_around(year, datetime!(2027-06-14 0:00 UTC)),
            (
                datetime!(2027-05-15 8:00 UTC),
                datetime!(2027-06-15 8:00 UTC)
            )
        );
    }

    #[test]
    fn only_stripe_can_sign() {
        let (secret, body, at) = ("whsec_x", b"{\"id\":\"evt_1\"}", 1_800_000_000);
        let good = signature(secret, body, at);
        assert!(is_signed(secret, &good, body, at + 10));
        assert!(is_signed(secret, &format!("{good},v1=00"), body, at));
        assert!(!is_signed(secret, &good, body, at + 301), "too old");
        assert!(
            !is_signed(secret, &good, b"{\"id\":\"evt_2\"}", at),
            "another body"
        );
        assert!(!is_signed("other", &good, body, at));
        assert!(!is_signed(secret, "", body, at));
        assert!(!is_signed(secret, "t=1800000000", body, at));
    }
}
