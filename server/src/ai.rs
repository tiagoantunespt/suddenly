//! Drawing and writing with our OpenRouter key, for people with pictures left.
//!
//! These routes look like OpenRouter’s own, so Suddenly on the Mac only has to be told another address.
//! What passes through is limited to what the app needs: our models, one picture at a time, no other settings.

use std::{
    collections::HashMap,
    sync::{Arc, Mutex},
    time::Duration,
};

use axum::{Json, extract::State};
use serde_json::{Value, json};
use uuid::Uuid;

use crate::{
    App, Ctx, Reply,
    auth::Member,
    billing::{self, Allowance},
    problem::{Body, Problem, problem},
};

/// How many pictures each person has on the go.
#[derive(Default)]
pub struct Drawing(Mutex<HashMap<Uuid, u32>>);

struct Turn<'a>(&'a Drawing, Uuid);

impl Drawing {
    fn turn(&self, who: Uuid, most: u32) -> Reply<Turn<'_>> {
        let mut all = self.0.lock().unwrap();
        let n = all.entry(who).or_default();
        if *n >= most {
            return Err(problem(
                429,
                "busy",
                "Several pictures are being drawn already.",
            ));
        }
        *n += 1;
        Ok(Turn(self, who))
    }
}

impl Drop for Turn<'_> {
    fn drop(&mut self) {
        let mut all = self.0.0.lock().unwrap();
        if let Some(n) = all.get_mut(&self.1) {
            *n -= 1;
            if *n == 0 {
                all.remove(&self.1);
            }
        }
    }
}

/// A use taken from someone’s allowance. Unless it is spent, it goes back.
struct Held {
    app: Arc<App>,
    id: Uuid,
    spent: bool,
}

impl Held {
    async fn take(app: &Arc<App>, who: Uuid, kind: &str, model: &str) -> Reply<Held> {
        let a = billing::allowance(app, who).await?;
        let most = if kind == "picture" {
            a.plan.pictures
        } else {
            a.plan.scripts
        };
        let id = Uuid::now_v7();
        let (ok,): (bool,) = sqlx::query_as("select private.hold($1, $2, $3, $4, $5, $6, $7)")
            .bind(who)
            .bind(kind)
            .bind(a.source())
            .bind(a.since)
            .bind(most)
            .bind(id)
            .bind(model)
            .fetch_one(&app.db)
            .await?;
        if ok {
            return Ok(Held {
                app: app.clone(),
                id,
                spent: false,
            });
        }
        failed(app, kind, "used_up").await;
        Err(used_up(&a, kind))
    }

    async fn spend(mut self, cost: Option<f64>) -> Reply<()> {
        sqlx::query("update private.uses set state = 'done', cost = $2::float8::numeric(12, 6) where id = $1").bind(self.id).bind(cost).execute(&self.app.db).await?;
        self.spent = true;
        Ok(())
    }
}

impl Drop for Held {
    fn drop(&mut self) {
        if !self.spent {
            let (app, id) = (self.app.clone(), self.id);
            tokio::spawn(async move {
                if let Err(e) = sqlx::query("delete from private.uses where id = $1")
                    .bind(id)
                    .execute(&app.db)
                    .await
                {
                    tracing::error!("a use wasn’t given back: {e}");
                }
            });
        }
    }
}

/// Counts what didn't work, for the admin page.
async fn failed(app: &App, kind: &str, code: &str) {
    if let Err(e) = sqlx::query("insert into private.ai_trouble (kind, code) values ($1, $2)")
        .bind(kind)
        .bind(code)
        .execute(&app.db)
        .await
    {
        tracing::error!("{e}");
    }
}

/// 402, which the Mac app already understands as "out of credit".
fn used_up(a: &Allowance, kind: &str) -> Problem {
    let what = if kind == "picture" {
        "pictures"
    } else {
        "scripts"
    };
    let words = match (a.frozen, a.is_paid()) {
        (true, _) => {
            "Drawing is paused because a payment was disputed. Write to us and we’ll sort it out."
                .to_owned()
        }
        (_, true) => format!(
            "You’ve used this month’s {what}. More arrive {}.",
            a.until.map_or("next month".into(), billing::day)
        ),
        _ if a.status == "past_due" => {
            "Your last payment didn’t go through. Update your card to go on drawing.".to_owned()
        }
        _ => format!("You’ve used the {what} that come with a free account. Pick a plan to go on."),
    };
    problem(402, "used_up", words)
}

/// After a crash, uses can be left held for good. Anything this old is over.
pub async fn give_back_forgotten(app: &App) -> Reply<()> {
    sqlx::query("delete from private.uses where state = 'held' and created_at < now() - interval '15 minutes'").execute(&app.db).await?;
    Ok(())
}

/// Cloudflare hangs up on people after 125 seconds without an answer. This way they hear from us first.
const PATIENCE: u64 = 110;

async fn ask(app: &App, path: &str, body: &Value, patience: u64) -> Reply<Value> {
    let answer = ask_once(app, path, body, patience).await;
    if let Err(p) = &answer {
        failed(
            app,
            if path == "images" {
                "picture"
            } else {
                "script"
            },
            p.code,
        )
        .await;
    }
    answer
}

async fn ask_once(app: &App, path: &str, body: &Value, patience: u64) -> Reply<Value> {
    let Some(key) = &app.config.openrouter_key else {
        return Err(problem(
            503,
            "not_set_up",
            "This server has no AI set up yet (OPENROUTER_API_KEY).",
        ));
    };
    let answer = app
        .http
        .post(format!("{}/{path}", app.config.openrouter_url))
        .bearer_auth(key)
        .header("X-Title", "Suddenly")
        .timeout(Duration::from_secs(patience))
        .json(body)
        .send()
        .await
        .map_err(|e| {
            tracing::error!("openrouter: {}", e.without_url());
            problem(
                502,
                "ai_away",
                "The model can’t be reached right now. Try again in a moment.",
            )
        })?;
    let status = answer.status().as_u16();
    let root: Value = answer.json().await.map_err(|_| {
        problem(
            502,
            "ai_garbled",
            "The model sent back something we couldn’t read. Try again.",
        )
    })?;
    if (200..300).contains(&status) && root.get("error").is_none() {
        return Ok(root);
    }
    let text = root["error"]["message"]
        .as_str()
        .unwrap_or_default()
        .chars()
        .take(300)
        .collect::<String>();
    tracing::warn!("openrouter answered {status}: {text}");
    Err(match status {
        // Our own credit or key is not the person’s problem, and none of their business.
        401 | 402 => problem(
            503,
            "ai_away",
            "Drawing is resting. We’ve been told, so try again later.",
        ),
        400 | 403 | 422 => problem(
            422,
            "refused",
            if text.is_empty() {
                "The model declined that request.".into()
            } else {
                text
            },
        ),
        429 | 503 | 529 => problem(429, "busy", "The model is busy. Try again in a moment."),
        _ => problem(
            502,
            "ai_away",
            "The model had trouble. Try again in a moment.",
        ),
    })
}

fn too_long() -> Problem {
    problem(
        413,
        "too_big",
        "That’s more than the model can take at once.",
    )
}

/// Has OpenRouter use only those who don’t train on what they get. The privacy policy promises it.
const NO_TRAINING: &str = "deny";

pub async fn chat(State(app): Ctx, member: Member, Body(b): Body<Value>) -> Reply<Json<Value>> {
    let mut messages = Vec::new();
    let mut length = 0;
    for m in b["messages"].as_array().into_iter().flatten().take(8) {
        let (role, text) = (
            m["role"].as_str().unwrap_or("user"),
            m["content"].as_str().unwrap_or_default(),
        );
        length += text.len();
        messages.push(
            json!({ "role": if role == "system" { "system" } else { "user" }, "content": text }),
        );
    }
    if messages.is_empty() || length > 60_000 {
        return Err(too_long());
    }
    let model = &app.config.plans.text_model;
    let mut body = json!({ "model": model, "messages": messages, "max_tokens": 8000, "provider": { "data_collection": NO_TRAINING } });
    if b["response_format"]["type"] == "json_schema"
        && b["response_format"].to_string().len() < 20_000
    {
        body["response_format"] = b["response_format"].clone();
        body["provider"]["require_parameters"] = true.into();
    }
    let held = Held::take(&app, member.id, "script", model).await?;
    let answer = ask(&app, "chat/completions", &body, PATIENCE).await?;
    held.spend(answer["usage"]["cost"].as_f64()).await?;
    Ok(Json(
        json!({ "model": model, "choices": answer["choices"] }),
    ))
}

const RATIOS: &[&str] = &[
    "9:16", "2:3", "3:4", "4:5", "1:1", "5:4", "4:3", "3:2", "16:9", "21:9",
];

pub async fn images(State(app): Ctx, member: Member, Body(b): Body<Value>) -> Reply<Json<Value>> {
    let prompt = b["prompt"].as_str().unwrap_or_default().trim();
    if prompt.is_empty() || prompt.len() > 8_000 {
        return Err(too_long());
    }
    let ratio = b["aspect_ratio"]
        .as_str()
        .filter(|r| RATIOS.contains(r))
        .unwrap_or("1:1");
    let model = &app.config.plans.image_model;
    let mut body = json!({ "model": model, "prompt": prompt, "aspect_ratio": ratio, "n": 1, "provider": { "data_collection": NO_TRAINING } });
    // Only pictures sent along with the request. An address would have the model fetch it for someone.
    let references: Vec<Value> = b["input_references"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|r| {
            r["image_url"]["url"]
                .as_str()
                .filter(|u| u.starts_with("data:image/") && u.len() < 4_000_000)
        })
        .take(4)
        .map(|u| json!({ "type": "image_url", "image_url": { "url": u } }))
        .collect();
    if !references.is_empty() {
        body["input_references"] = references.into();
    }
    let _turn = app.drawing.turn(member.id, 4)?;
    let held = Held::take(&app, member.id, "picture", model).await?;
    let answer = ask(&app, "images", &body, PATIENCE).await?;
    let picture = answer["data"][0]["b64_json"]
        .as_str()
        .ok_or_else(|| problem(502, "ai_garbled", "The model sent no picture. Try again."))?;
    let out = json!({ "model": model, "data": [{ "b64_json": picture }] });
    held.spend(answer["usage"]["cost"].as_f64()).await?;
    Ok(Json(out))
}
