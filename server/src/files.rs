//! Pictures: checked, stripped of anything hidden in them, kept in three sizes, and shown to those who may see them.

use std::io::Cursor;

use axum::{
    Json,
    body::{Body, Bytes},
    extract::{Path, Query, State},
    http::{HeaderMap, HeaderName, StatusCode, header},
    response::{IntoResponse, Response},
};
use futures_util::{StreamExt, TryStreamExt, future::try_join_all, stream};
use image::{
    DynamicImage, GenericImageView, ImageDecoder, ImageReader, Limits, imageops::FilterType,
};
use rand::RngExt;
use serde::Deserialize;
use serde_json::{Value, json};
use uuid::Uuid;

use crate::{
    App, Ctx, Reply,
    auth::{Member, sha, who},
    billing,
    problem::{missing, problem},
};

pub const LARGEST: usize = 24 << 20;
const ID: usize = 22;
const CROSS_ORIGIN: HeaderName = HeaderName::from_static("cross-origin-resource-policy");
/// Small for shelves, medium for a page on screen, large for looking closely.
const SIZES: [(&str, u32); 3] = [("s", 480), ("m", 1200), ("l", 3000)];

fn new_id() -> String {
    let mut dice = rand::rng();
    (0..ID)
        .map(|_| {
            b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
                [dice.random_range(0..62)] as char
        })
        .collect()
}

pub fn is_id(s: &str) -> bool {
    s.len() == ID && s.bytes().all(|c| c.is_ascii_alphanumeric())
}

pub async fn storage(app: &App, who: Uuid) -> Reply<i64> {
    let (n,): (i64,) = sqlx::query_as(
        "select coalesce(sum(bytes), 0)::bigint from private.files where owner = $1",
    )
    .bind(who)
    .fetch_one(&app.db)
    .await?;
    Ok(n)
}

struct Developed {
    width: u32,
    height: u32,
    sizes: Vec<(&'static str, Vec<u8>)>,
}

/// Reads a picture and writes it again. Nothing of the original file is kept, so nothing can hide in it.
fn develop(data: &[u8]) -> Reply<Developed> {
    let unreadable = |_| {
        problem(
            415,
            "not_a_picture",
            "That file isn’t a picture we can read. Use JPEG, PNG or WebP.",
        )
    };
    let mut reader = ImageReader::new(Cursor::new(data)).with_guessed_format()?;
    let mut limits = Limits::default();
    limits.max_image_width = Some(8000);
    limits.max_image_height = Some(8000);
    limits.max_alloc = Some(400 << 20);
    reader.limits(limits);
    let mut decoder = reader.into_decoder().map_err(unreadable)?;
    let turn = decoder.orientation().map_err(unreadable)?;
    let mut picture = DynamicImage::from_decoder(decoder).map_err(unreadable)?;
    picture.apply_orientation(turn);
    let (w, h) = picture.dimensions();
    if w < 2 || h < 2 {
        return Err(problem(
            415,
            "not_a_picture",
            "That picture is too small to use.",
        ));
    }
    let clear = picture.color().has_alpha();
    let mut sizes = Vec::new();
    for (name, most) in SIZES {
        let longest = if name == "l" { w.max(h) } else { w };
        let k = (most as f64 / longest as f64).min(1.0);
        let sized = if k < 1.0 {
            picture.resize_exact(
                ((w as f64 * k).round() as u32).max(1),
                ((h as f64 * k).round() as u32).max(1),
                FilterType::Lanczos3,
            )
        } else {
            picture.clone()
        };
        let (sw, sh) = sized.dimensions();
        let quality = if name == "s" { 80.0 } else { 86.0 };
        let out = if clear {
            webp::Encoder::from_rgba(&sized.to_rgba8(), sw, sh).encode(quality)
        } else {
            webp::Encoder::from_rgb(&sized.to_rgb8(), sw, sh).encode(quality)
        };
        sizes.push((name, out.to_vec()));
    }
    Ok(Developed {
        width: w,
        height: h,
        sizes,
    })
}

/// Keeps a picture for someone. The same picture twice is kept once.
pub async fn keep(app: &App, who: Uuid, data: Bytes) -> Reply<String> {
    let hash = sha(&data);
    if let Some((id,)) = sqlx::query_as::<_, (String,)>(
        "select id from private.files where owner = $1 and hash = $2",
    )
    .bind(who)
    .bind(&hash)
    .fetch_optional(&app.db)
    .await?
    {
        return Ok(id);
    }
    let allowance = billing::allowance(app, who).await?;
    if storage(app, who).await? >= allowance.plan.storage_mb * 1_000_000 {
        return Err(problem(
            413,
            "full",
            "Your shelf is full. Remove a book you don’t need, or move to a bigger plan.",
        ));
    }
    let place = app.darkroom.acquire().await.map_err(anyhow::Error::from)?;
    let done = tokio::task::spawn_blocking(move || develop(&data)).await??;
    drop(place);
    let id = new_id();
    let bytes: usize = done.sizes.iter().map(|(_, d)| d.len()).sum();
    if let Err(e) = try_join_all(
        done.sizes
            .into_iter()
            .map(|(name, data)| app.store.put(&id, name, data.into())),
    )
    .await
    {
        discard(app, &id).await?;
        return Err(e.into());
    }
    let (kept,): (String,) = sqlx::query_as("insert into private.files (id, owner, hash, width, height, bytes) values ($1, $2, $3, $4, $5, $6) on conflict (owner, hash) do update set hash = excluded.hash returning id")
        .bind(&id)
        .bind(who)
        .bind(&hash)
        .bind(done.width as i32)
        .bind(done.height as i32)
        .bind(bytes as i64)
        .fetch_one(&app.db)
        .await?;
    if kept != id {
        discard(app, &id).await?;
    }
    Ok(kept)
}

/// `PUT /api/files/{hash}`: the hash says which picture of a book this is, and proves it arrived whole.
pub async fn put(
    State(app): Ctx,
    member: Member,
    Path(hash): Path<String>,
    data: Bytes,
) -> Reply<Json<Value>> {
    if hex::encode(sha(&data)) != hash.to_lowercase() {
        return Err(problem(
            400,
            "damaged",
            "The picture was damaged on the way. Try again.",
        ));
    }
    Ok(Json(json!({ "id": keep(&app, member.id, data).await? })))
}

/// `POST /api/files`: a picture for someone’s page.
pub async fn post(State(app): Ctx, member: Member, data: Bytes) -> Reply<Json<Value>> {
    let id = keep(&app, member.id, data).await?;
    let (w, h): (i32, i32) =
        sqlx::query_as("select width, height from private.files where id = $1")
            .bind(&id)
            .fetch_one(&app.db)
            .await?;
    Ok(Json(json!({ "id": id, "w": w, "h": h })))
}

// MARK: Who may see them
//
// A picture has no setting of its own. It can be seen where it is used: by everybody in a public book or on an open
// page, by those with the key in a book shared by link, and by its owner always. This is asked again every time, so
// hiding a book hides its pictures at once, also from those who kept their addresses.

enum Seen {
    ByEveryone,
    /// By whoever has the key, or by the owner.
    BySome,
}

#[derive(Deserialize)]
pub struct Key {
    k: Option<String>,
}

async fn may_see(app: &App, headers: &HeaderMap, id: &str, key: Option<&str>) -> Reply<Seen> {
    // Only what the picture's own owner does with it counts. Naming somebody else's picture in a book opens nothing.
    let row: Option<(Uuid, bool, Vec<String>)> = sqlx::query_as(
        "select f.owner,
            exists (select from api.books b where b.owner = f.owner and b.visibility = 'public' and private.pictures(b.pages || b.look) @> array[f.id])
                or exists (select from api.sites s where s.owner = f.owner and s.open and private.pictures(s.live) @> array[f.id]),
            array(select b.key from api.books b where $2 and b.owner = f.owner and b.visibility = 'link' and private.pictures(b.pages || b.look) @> array[f.id])
        from private.files f where f.id = $1",
    )
    .bind(id)
    .bind(key.is_some())
    .fetch_optional(&app.db)
    .await?;
    let (owner, everyone, keys) = row.ok_or_else(|| missing("That picture"))?;
    if everyone {
        return Ok(Seen::ByEveryone);
    }
    let fits = key.is_some_and(|k| {
        keys.iter()
            .any(|x| subtle::ConstantTimeEq::ct_eq(k.as_bytes(), x.as_bytes()).into())
    });
    if fits || who(app, headers).await?.is_some_and(|m| m.id == owner) {
        return Ok(Seen::BySome);
    }
    // The same answer as for a picture that doesn’t exist.
    Err(missing("That picture"))
}

/// For the server's own use. Whoever calls it has checked who is asking.
pub async fn read(app: &App, id: &str, size: &str) -> Reply<Bytes> {
    let there = if is_id(id) {
        app.store.get(id, size).await?
    } else {
        None
    };
    Ok(there
        .ok_or_else(|| missing("That picture"))?
        .bytes()
        .await
        .map_err(anyhow::Error::from)?)
}

/// `GET /files/{id}/{size}.webp`
pub async fn get(
    State(app): Ctx,
    headers: HeaderMap,
    Path((id, name)): Path<(String, String)>,
    Query(q): Query<Key>,
) -> Reply<Response> {
    let size = name
        .strip_suffix(".webp")
        .filter(|s| is_id(&id) && SIZES.iter().any(|(n, _)| n == s))
        .ok_or_else(|| missing("That picture"))?;
    let seen = may_see(&app, &headers, &id, q.k.as_deref()).await?;
    // A picture never changes, so its name will do.
    let tag = format!("\"{id}-{size}\"");
    // "private" keeps copies out of caches between here and the reader. They would go on answering after a book is hidden.
    // What only some may see is asked for again every time, and isn’t for other sites to show.
    let how = match seen {
        Seen::ByEveryone => [
            (header::CACHE_CONTROL, "private, max-age=3600"),
            (CROSS_ORIGIN, "cross-origin"),
        ],
        Seen::BySome => [
            (header::CACHE_CONTROL, "private, no-cache"),
            (CROSS_ORIGIN, "same-origin"),
        ],
    };
    if headers
        .get(header::IF_NONE_MATCH)
        .and_then(|v| v.to_str().ok())
        .is_some_and(|v| {
            v.split(',')
                .any(|t| t.trim().trim_start_matches("W/") == tag)
        })
    {
        return Ok((StatusCode::NOT_MODIFIED, how, [(header::ETAG, tag)]).into_response());
    }
    let there = app
        .store
        .get(&id, size)
        .await?
        .ok_or_else(|| missing("That picture"))?;
    let length = there.meta.size.to_string();
    Ok((
        how,
        [
            (header::ETAG, tag),
            (header::CONTENT_LENGTH, length),
            (header::CONTENT_TYPE, "image/webp".into()),
        ],
        Body::from_stream(there.into_stream()),
    )
        .into_response())
}

// MARK: Coming and going

/// Removes pictures nothing uses any more. Recent ones stay, since a page that needs them may not be saved yet.
pub async fn sweep(app: &App, who: Uuid) -> Reply<()> {
    sqlx::query(
        "delete from private.files f where owner = $1 and created_at < now() - interval '1 day'
            and not exists (select from api.books b where b.owner = f.owner and private.pictures(b.pages || b.look) @> array[f.id])
            and not exists (select from api.sites s where s.owner = f.owner and private.pictures(jsonb_build_array(s.draft, s.live)) @> array[f.id])",
    )
    .bind(who)
    .execute(&app.db)
    .await?;
    app.leaving.notify_one();
    Ok(())
}

/// For files that never became anybody's picture.
async fn discard(app: &App, id: &str) -> Reply<()> {
    sqlx::query("insert into private.leaving (id) values ($1) on conflict do nothing")
        .bind(id)
        .execute(&app.db)
        .await?;
    app.leaving.notify_one();
    Ok(())
}

/// Deletes the files of pictures that are gone from the database. What fails is tried again next time.
pub async fn clear_out(app: &App) -> Reply<()> {
    let ids: Vec<(String,)> = sqlx::query_as("select id from private.leaving order by since")
        .fetch_all(&app.db)
        .await?;
    let gone: Vec<String> = stream::iter(ids)
        .map(async |(id,)| {
            for (size, _) in SIZES {
                if let Err(e) = app.store.remove(&id, size).await {
                    tracing::warn!("The picture {id}/{size} couldn’t be deleted yet: {e}");
                    return None;
                }
            }
            for folder in ["files", MOVED] {
                let _ = tokio::fs::remove_dir_all(
                    app.config.data.join(folder).join(&id[..2]).join(&id),
                )
                .await;
            }
            Some(id)
        })
        .buffer_unordered(12)
        .filter_map(async |id| id)
        .collect()
        .await;
    sqlx::query("delete from private.leaving where id = any($1)")
        .bind(&gone)
        .execute(&app.db)
        .await?;
    Ok(())
}

/// Pictures that were on this disk before there was a bucket.
const MOVED: &str = "files-moved";

/// The first time there is a bucket, takes along the pictures that are on this disk. Stopped halfway, it goes on next time.
pub async fn move_in(app: &App) -> anyhow::Result<()> {
    let (old, moved) = (app.config.data.join("files"), app.config.data.join(MOVED));
    let Some(bucket) = &app.store.bucket else {
        anyhow::ensure!(
            !moved.exists(),
            "The pictures are in R2, but the R2_… settings are gone. Put them back. To go on without them, remove {}",
            moved.display()
        );
        return Ok(());
    };
    if !old.exists() {
        return Ok(());
    }
    let all: Vec<(String,)> = sqlx::query_as("select id from private.files order by created_at")
        .fetch_all(&app.db)
        .await?;
    let each = all
        .iter()
        .flat_map(|(id,)| SIZES.map(|(size, _)| (id, size)))
        .map(async |(id, size)| {
            let there = app.store.weigh(id, size).await?;
            let Ok(data) =
                tokio::fs::read(old.join(&id[..2]).join(id).join(format!("{size}.webp"))).await
            else {
                if there.is_none() {
                    tracing::warn!("The picture {id}/{size} is neither here nor in R2");
                }
                return Ok(0);
            };
            if there == Some(data.len() as u64) {
                return Ok(0);
            }
            app.store.put(id, size, data.into()).await?;
            anyhow::Ok(1)
        });
    let n: usize = stream::iter(each)
        .buffer_unordered(12)
        .try_fold(0, async |a, b| Ok(a + b))
        .await?;
    // Kept, in case something isn't right. What people delete from now on is deleted there as well.
    tokio::fs::rename(&old, &moved).await?;
    tracing::info!(
        "Moved {n} files to the R2 bucket {bucket}. The old ones are in {}, which can go once everything looks right",
        moved.display()
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn png(w: u32, h: u32) -> Vec<u8> {
        let mut out = Cursor::new(Vec::new());
        DynamicImage::ImageRgba8(image::RgbaImage::from_pixel(
            w,
            h,
            image::Rgba([238, 53, 36, 128]),
        ))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
        out.into_inner()
    }

    #[test]
    fn develops_three_sizes_and_keeps_transparency() {
        let d = develop(&png(1500, 3300)).unwrap();
        assert_eq!((d.width, d.height), (1500, 3300));
        let size = |i: usize| image::load_from_memory(&d.sizes[i].1).unwrap();
        assert_eq!(size(0).width(), 480);
        assert_eq!(size(1).width(), 1200);
        assert_eq!(size(2).height(), 3000);
        assert!(size(1).color().has_alpha());
    }

    #[test]
    fn refuses_what_is_not_a_picture() {
        assert_eq!(
            develop(b"<svg onload=alert(1)>").err().unwrap().code,
            "not_a_picture"
        );
        assert_eq!(
            develop(&png(20, 20)[..40]).err().unwrap().code,
            "not_a_picture"
        );
    }
}
