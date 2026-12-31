//! Publishing. A Mac first says what a book is made of, then sends the pictures we don’t have yet, then publishes it.
//! Readers go on seeing the old edition until the new one is complete.

use std::collections::{HashMap, HashSet};

use axum::{
    Json,
    extract::{Path, State},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use uuid::Uuid;

use crate::{
    Ctx, Reply,
    auth::Member,
    billing,
    config::Plan,
    files,
    problem::{Body, missing, problem},
};

/// What a book is made of. Everything about where things are is in fractions of the page, from the top left.
/// Pictures are named by their SHA-256 on the way in, and by our own names once stored.
#[derive(Serialize, Deserialize)]
pub struct Manifest {
    /// The book this is a new edition of.
    pub book: Option<Uuid>,
    pub title: String,
    #[serde(default)]
    pub right_to_left: bool,
    pub pages: Vec<Page>,
}

#[derive(Serialize, Deserialize)]
pub struct Page {
    pub w: f64,
    pub h: f64,
    /// The finished page.
    pub image: String,
    /// The same page without its lettering, so a reader can bring the balloons in one by one.
    pub art: Option<String>,
    #[serde(default)]
    pub panels: Vec<Panel>,
    #[serde(default)]
    pub letters: Vec<Letter>,
}

#[derive(Serialize, Deserialize)]
pub struct Panel {
    pub points: Vec<[f64; 2]>,
    /// What to show when reading panel by panel. Takes in balloons that hang over the border.
    #[serde(rename = "box")]
    pub frame: [f64; 4],
    #[serde(default)]
    pub words: String,
}

#[derive(Serialize, Deserialize)]
pub struct Letter {
    pub image: String,
    #[serde(rename = "box")]
    pub frame: [f64; 4],
    pub panel: Option<usize>,
    pub kind: String,
    #[serde(default)]
    pub text: String,
}

const KINDS: &[&str] = &[
    "speech", "thought", "shout", "whisper", "electric", "caption", "effect", "sticker",
];

impl Manifest {
    fn check(&self) -> Reply<()> {
        let bad = |why: &str| Err(problem(400, "bad_book", why));
        let title = self.title.trim().chars().count();
        if title == 0 || title > 120 {
            return bad("Give the comic a title of up to 120 letters.");
        }
        if self.pages.is_empty() || self.pages.len() > 200 {
            return bad("A book can have between 1 and 200 pages.");
        }
        let hash = |h: &str| h.len() == 64 && h.bytes().all(|c| c.is_ascii_hexdigit());
        let near = |v: &[f64]| v.iter().all(|x| x.is_finite() && (-1.0..=2.0).contains(x));
        for p in &self.pages {
            let sound = p.w.is_finite()
                && p.h.is_finite()
                && p.w >= 1.0
                && p.h >= 1.0
                && p.w / p.h < 20.0
                && p.h / p.w < 20.0
                && hash(&p.image)
                && p.art.as_deref().is_none_or(hash)
                && p.panels.len() <= 60
                && p.letters.len() <= 120
                && p.panels.iter().all(|x| {
                    near(&x.frame)
                        && (3..=24).contains(&x.points.len())
                        && x.points.iter().all(|q| near(q))
                        && x.words.len() <= 4000
                })
                && p.letters.iter().all(|x| {
                    near(&x.frame)
                        && hash(&x.image)
                        && KINDS.contains(&x.kind.as_str())
                        && x.text.len() <= 2000
                        && x.panel.is_none_or(|i| i < p.panels.len())
                });
            if !sound {
                return bad(
                    "Something in this book doesn’t add up. Update Suddenly and try again.",
                );
            }
        }
        Ok(())
    }

    fn pictures(&mut self) -> impl Iterator<Item = &mut String> {
        self.pages.iter_mut().flat_map(|p| {
            std::iter::once(&mut p.image)
                .chain(p.art.as_mut())
                .chain(p.letters.iter_mut().map(|l| &mut l.image))
        })
    }
}

pub async fn begin(
    State(app): Ctx,
    member: Member,
    Body(mut m): Body<Manifest>,
) -> Reply<Json<Value>> {
    m.check()?;
    if sqlx::query("select 1 from api.profiles where id = $1")
        .bind(member.id)
        .fetch_optional(&app.db)
        .await?
        .is_none()
    {
        return Err(problem(
            409,
            "no_page",
            "Finish setting up your page in the browser first.",
        ));
    }
    // A book deleted on the web can still be published again from the Mac. It becomes a new one.
    if let Some(book) = m.book
        && sqlx::query("select 1 from api.books where id = $1 and owner = $2")
            .bind(book)
            .bind(member.id)
            .fetch_optional(&app.db)
            .await?
            .is_none()
    {
        m.book = None;
    }
    let wanted: HashSet<String> = m.pictures().map(|p| p.to_lowercase()).collect();
    let here = known(&app, member.id, &wanted).await?;
    let mut gone: Vec<&String> = wanted.iter().filter(|h| !here.contains_key(*h)).collect();
    gone.sort();
    let id = Uuid::now_v7();
    sqlx::query("delete from private.editions where owner = $1 and expires_at < now()")
        .bind(member.id)
        .execute(&app.db)
        .await?;
    sqlx::query("insert into private.editions (id, owner, manifest, expires_at) values ($1, $2, $3, now() + interval '6 hours')").bind(id).bind(member.id).bind(serde_json::to_value(&m)?).execute(&app.db).await?;
    Ok(Json(json!({ "id": id, "missing": gone })))
}

async fn known(
    app: &crate::App,
    who: Uuid,
    hashes: &HashSet<String>,
) -> Reply<HashMap<String, String>> {
    let raw: Vec<Vec<u8>> = hashes.iter().filter_map(|h| hex::decode(h).ok()).collect();
    let rows: Vec<(Vec<u8>, String)> =
        sqlx::query_as("select hash, id from private.files where owner = $1 and hash = any($2)")
            .bind(who)
            .bind(raw)
            .fetch_all(&app.db)
            .await?;
    Ok(rows
        .into_iter()
        .map(|(h, id)| (hex::encode(h), id))
        .collect())
}

#[derive(Deserialize)]
pub struct Publish {
    /// Only for a new book. After that it is up to the web app.
    visibility: Option<String>,
}

/// Who can read a book. Anything but these is a mistake.
const READERS: [&str; 3] = ["public", "link", "private"];

/// One at a time for each person, so two books called the same thing don’t fight over an address, and nobody slips past their plan.
async fn alone(t: &mut sqlx::PgConnection, who: Uuid) -> Reply<()> {
    sqlx::query("select pg_advisory_xact_lock(hashtextextended($1::text, 1))")
        .bind(who)
        .execute(t)
        .await?;
    Ok(())
}

/// How many of someone’s books others can read.
pub async fn shared(db: impl sqlx::PgExecutor<'_>, who: Uuid) -> Reply<i64> {
    Ok(sqlx::query_as::<_, (i64,)>(
        "select count(*) from api.books where owner = $1 and visibility <> 'private'",
    )
    .bind(who)
    .fetch_one(db)
    .await?
    .0)
}

/// Books that are out already stay out, also when a plan ends. Only one more is refused.
async fn room(t: &mut sqlx::PgConnection, who: Uuid, plan: &Plan) -> Reply<()> {
    match plan.published {
        Some(most) if shared(t, who).await? >= most => Err(problem(
            402,
            "too_many",
            format!(
                "On {}, others can read {most} of your comics. Keep this one private, make another one private, or move to a bigger plan.",
                plan.name
            ),
        )),
        _ => Ok(()),
    }
}

#[derive(Deserialize)]
pub struct Readers {
    visibility: String,
}

pub async fn open_to(
    State(app): Ctx,
    member: Member,
    Path(id): Path<Uuid>,
    Body(b): Body<Readers>,
) -> Reply<Json<Value>> {
    if !READERS.contains(&b.visibility.as_str()) {
        return Err(problem(
            400,
            "garbled",
            "A book can be public, open by link or private.",
        ));
    }
    let plan = billing::allowance(&app, member.id).await?.plan;
    let mut t = app.db.begin().await?;
    alone(&mut t, member.id).await?;
    let (before,): (String,) =
        sqlx::query_as("select visibility from api.books where id = $1 and owner = $2")
            .bind(id)
            .bind(member.id)
            .fetch_optional(&mut *t)
            .await?
            .ok_or_else(|| missing("That book"))?;
    if before == "private" && b.visibility != "private" {
        room(&mut t, member.id, &plan).await?;
    }
    sqlx::query("update api.books set visibility = $2 where id = $1")
        .bind(id)
        .bind(&b.visibility)
        .execute(&mut *t)
        .await?;
    t.commit().await?;
    Ok(Json(json!({ "visibility": b.visibility })))
}

pub async fn publish(
    State(app): Ctx,
    member: Member,
    Path(edition): Path<Uuid>,
    Body(b): Body<Publish>,
) -> Reply<Json<Value>> {
    let row: Option<(Value,)> = sqlx::query_as(
        "select manifest from private.editions where id = $1 and owner = $2 and expires_at > now()",
    )
    .bind(edition)
    .bind(member.id)
    .fetch_optional(&app.db)
    .await?;
    let mut m: Manifest = serde_json::from_value(row.ok_or_else(|| missing("That book"))?.0)?;
    let wanted: HashSet<String> = m.pictures().map(|p| p.to_lowercase()).collect();
    let here = known(&app, member.id, &wanted).await?;
    for p in m.pictures() {
        *p = here.get(&p.to_lowercase()).cloned().ok_or_else(|| {
            problem(
                409,
                "incomplete",
                "Some pictures haven’t arrived yet. Try again.",
            )
        })?;
    }
    let pages = serde_json::to_value(&m.pages)?;
    let title = m.title.trim();
    let visibility = b
        .visibility
        .as_deref()
        .filter(|v| READERS.contains(v))
        .unwrap_or("public");
    let plan = billing::allowance(&app, member.id).await?.plan;

    let mut t = app.db.begin().await?;
    alone(&mut t, member.id).await?;
    let old: Option<Uuid> = match m.book {
        // A title changed on the Mac wins. One changed on the web stays, until the Mac’s changes too.
        Some(id) => sqlx::query_as::<_, (Uuid,)>("update api.books set pages = $3, right_to_left = $4, edition = edition + 1, published_at = now(), title = case when source_title <> $5 then $5 else title end, source_title = $5 where id = $1 and owner = $2 returning id")
            .bind(id)
            .bind(member.id)
            .bind(&pages)
            .bind(m.right_to_left)
            .bind(title)
            .fetch_optional(&mut *t)
            .await?
            .map(|r| r.0),
        None => None,
    };
    let id = match old {
        Some(id) => id,
        None => {
            if visibility != "private" {
                room(&mut t, member.id, &plan).await?;
            }
            let taken: Vec<(String,)> =
                sqlx::query_as("select slug from api.books where owner = $1")
                    .bind(member.id)
                    .fetch_all(&mut *t)
                    .await?;
            let slug = free_slug(title, &taken.into_iter().map(|r| r.0).collect());
            let id = Uuid::now_v7();
            sqlx::query("update api.books set position = position + 1 where owner = $1")
                .bind(member.id)
                .execute(&mut *t)
                .await?;
            sqlx::query("insert into api.books (id, owner, slug, title, source_title, visibility, key, pages, right_to_left) values ($1, $2, $3, $4, $4, $5, $6, $7, $8)")
                .bind(id)
                .bind(member.id)
                .bind(slug)
                .bind(title)
                .bind(visibility)
                .bind(hex::encode(rand::random::<[u8; 8]>()))
                .bind(&pages)
                .bind(m.right_to_left)
                .execute(&mut *t)
                .await?;
            id
        }
    };
    sqlx::query("delete from private.editions where id = $1")
        .bind(edition)
        .execute(&mut *t)
        .await?;
    t.commit().await?;
    files::sweep(&app, member.id).await?;

    let (handle, slug, edition, visibility, key): (String, String, i32, String, String) =
        sqlx::query_as("select p.handle, b.slug, b.edition, b.visibility, b.key from api.books b join api.profiles p on p.id = b.owner where b.id = $1").bind(id).fetch_one(&app.db).await?;
    let base = &app.config.public_url;
    let key = if visibility == "link" {
        format!("?k={key}")
    } else {
        String::new()
    };
    Ok(Json(
        json!({ "id": id, "new": old.is_none(), "edition": edition, "visibility": visibility, "url": format!("{base}/@{handle}/{slug}{key}"), "edit": format!("{}/app/books/{id}", app.config.dev_origin.as_deref().unwrap_or(base)) }),
    ))
}

pub async fn delete(State(app): Ctx, member: Member, Path(id): Path<Uuid>) -> Reply<Json<Value>> {
    if sqlx::query("delete from api.books where id = $1 and owner = $2")
        .bind(id)
        .bind(member.id)
        .execute(&app.db)
        .await?
        .rows_affected()
        == 0
    {
        return Err(missing("That book"));
    }
    sqlx::query("delete from private.visits where owner = $1 and book = $2")
        .bind(member.id)
        .bind(id)
        .execute(&app.db)
        .await?;
    files::sweep(&app, member.id).await?;
    Ok(Json(json!({ "gone": true })))
}

/// A title as it can stand in an address. Accents are dropped from the letters that carry them.
pub fn slug(title: &str) -> String {
    let mut out = String::new();
    for c in title.to_lowercase().chars() {
        let plain = match c {
            'à'..='å' | 'ā' | 'ă' | 'ą' => "a",
            'æ' => "ae",
            'ç' | 'ć' | 'č' => "c",
            'è'..='ë' | 'ē' | 'ę' | 'ě' => "e",
            'ì'..='ï' | 'ī' | 'ı' => "i",
            'ñ' | 'ń' => "n",
            'ò'..='ö' | 'ø' | 'ō' => "o",
            'œ' => "oe",
            'ù'..='ü' | 'ū' | 'ů' => "u",
            'ý' | 'ÿ' => "y",
            'š' | 'ś' => "s",
            'ž' | 'ź' | 'ż' => "z",
            'ł' => "l",
            'ß' => "ss",
            '\'' | '’' => continue,
            c if c.is_ascii_alphanumeric() => {
                out.push(c);
                continue;
            }
            _ => {
                if !out.is_empty() && !out.ends_with('-') {
                    out.push('-');
                }
                continue;
            }
        };
        out.push_str(plain);
    }
    let cut: String = out.chars().take(60).collect();
    let cut = cut.trim_matches('-');
    // Titles in other alphabets have nothing to show here.
    if cut.is_empty() {
        "comic".into()
    } else {
        cut.into()
    }
}

fn free_slug(title: &str, taken: &HashSet<String>) -> String {
    let base = slug(title);
    (1..)
        .map(|n| {
            if n == 1 {
                base.clone()
            } else {
                format!("{base}-{n}")
            }
        })
        .find(|s| !taken.contains(s))
        .expect("numbers don’t run out")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn titles_become_addresses() {
        for (title, want) in [
            ("The Keeper", "the-keeper"),
            ("  Día 3: ¡Acción! ", "dia-3-accion"),
            ("Don’t look", "dont-look"),
            ("漫画", "comic"),
            ("A—B", "a-b"),
            ("Straße nach Œuf", "strasse-nach-oeuf"),
        ] {
            assert_eq!(slug(title), want);
        }
        assert!(slug(&"long ".repeat(40)).len() <= 60);
        assert_eq!(
            free_slug(
                "The Keeper",
                &HashSet::from(["the-keeper".into(), "the-keeper-2".into()])
            ),
            "the-keeper-3"
        );
    }

    fn page() -> Page {
        Page {
            w: 477.0,
            h: 738.0,
            image: "a".repeat(64),
            art: None,
            panels: vec![Panel {
                points: vec![[0.0, 0.0], [1.0, 0.0], [1.0, 1.0]],
                frame: [0.0, 0.0, 1.0, 1.0],
                words: String::new(),
            }],
            letters: vec![],
        }
    }

    #[test]
    fn refuses_books_that_make_no_sense() {
        let book = |pages| Manifest {
            book: None,
            title: "T".into(),
            right_to_left: false,
            pages,
        };
        assert!(book(vec![page()]).check().is_ok());
        assert!(book(vec![]).check().is_err());
        assert!(
            book(vec![Page {
                w: f64::NAN,
                ..page()
            }])
            .check()
            .is_err()
        );
        assert!(
            book(vec![Page {
                image: "../../etc/passwd".into(),
                ..page()
            }])
            .check()
            .is_err()
        );
        assert!(
            book(vec![Page {
                letters: vec![Letter {
                    image: "b".repeat(64),
                    frame: [0.0; 4],
                    panel: Some(1),
                    kind: "speech".into(),
                    text: String::new()
                }],
                ..page()
            }])
            .check()
            .is_err()
        );
        assert!(
            Manifest {
                title: "  ".into(),
                ..book(vec![page()])
            }
            .check()
            .is_err()
        );
    }
}
