//! The picture that shows up when someone shares a link.

use std::sync::LazyLock;

use axum::{
    http::header,
    response::{IntoResponse, Response},
};
use base64::{Engine, engine::general_purpose::STANDARD};
use resvg::{tiny_skia, usvg};
use serde_json::Value;

use crate::{App, Reply, auth::sha, files, pages::escape};

static FONTS: LazyLock<usvg::FontdbResolver> = LazyLock::new(|| {
    usvg::FontdbResolver::new(|| {
        let mut db = usvg::fontdb::Database::new();
        db.load_font_data(include_bytes!("../assets/SuddenlyBoom.ttf").to_vec());
        db.load_font_data(include_bytes!("../assets/SuddenlyLetters-Bold.ttf").to_vec());
        // Titles in scripts our own fonts don’t have.
        db.load_system_fonts();
        db
    })
});

pub struct Card {
    pub title: String,
    pub by: String,
    pub covers: Vec<Cover>,
    pub colors: Value,
}

pub struct Cover {
    image: String,
    aspect: f64,
}

/// The page a book’s cover is made from.
pub fn cover(c: &Value) -> Cover {
    Cover {
        image: c["image"].as_str().unwrap_or_default().into(),
        aspect: (c["w"].as_f64().unwrap_or(2.0) / c["h"].as_f64().unwrap_or(3.0)).clamp(0.3, 3.4),
    }
}

/// Only plain hex colors go into the drawing.
fn color(v: &Value, key: &str, usual: &str) -> String {
    v[key]
        .as_str()
        .filter(|c| {
            c.len() == 7 && c.starts_with('#') && c[1..].bytes().all(|b| b.is_ascii_hexdigit())
        })
        .unwrap_or(usual)
        .into()
}

fn light(hex: &str) -> f64 {
    let n = u32::from_str_radix(&hex[1..], 16).unwrap_or(0);
    (0.2126 * ((n >> 16) & 255) as f64
        + 0.7152 * ((n >> 8) & 255) as f64
        + 0.0722 * (n & 255) as f64)
        / 255.0
}

/// Breaks a title into at most three lines and finds a size at which they fit.
fn set_title(title: &str, room: f64) -> (Vec<String>, f64) {
    let words: Vec<&str> = title.split_whitespace().collect();
    let widest = |lines: &[String]| {
        lines
            .iter()
            .map(|l| l.chars().count())
            .max()
            .unwrap_or(1)
            .max(1) as f64
    };
    let mut best = (vec![title.chars().take(60).collect::<String>()], 0.0);
    for n in 1..=3usize {
        let target = (title.chars().count() as f64 / n as f64).ceil() as usize;
        let mut lines: Vec<String> = vec![String::new()];
        for w in &words {
            let last = lines.last_mut().unwrap();
            if last.is_empty() {
                last.push_str(w);
            } else if last.chars().count() + w.chars().count() < target + 3 || lines.len() == n {
                let last = lines.last_mut().unwrap();
                last.push(' ');
                last.push_str(w);
            } else {
                lines.push(w.to_string());
            }
        }
        let size = (room / (widest(&lines) * 0.56))
            .min(300.0 / lines.len() as f64)
            .min(132.0);
        if size > best.1 {
            best = (lines, size);
        }
    }
    best
}

async fn draw(app: &App, c: &Card) -> Reply<Vec<u8>> {
    let (back, accent) = (
        color(&c.colors, "back", "#ffd62e"),
        color(&c.colors, "accent", "#ee3524"),
    );
    let ink = if light(&back) > 0.45 {
        "#14121a"
    } else {
        "#ffffff"
    };
    let mut covers = String::new();
    let n = c.covers.len();
    for (i, cover) in c.covers.iter().enumerate().rev() {
        let Ok(data) = files::read(app, &cover.image, "m").await else {
            continue;
        };
        let h = (470.0f64).min(520.0 / cover.aspect);
        let w = h * cover.aspect;
        let turn = if n == 1 { 4.0 } else { [-3.0, 6.0, 13.0][i] };
        let (x, y) = (
            if n == 1 {
                1150.0 - w - 40.0
            } else {
                760.0 + i as f64 * 70.0 - (w - 300.0) / 2.0
            },
            315.0 - h / 2.0 + i as f64 * 8.0,
        );
        covers += &format!(
            r##"<g transform="rotate({turn} {cx} {cy})"><rect x="{sx}" y="{sy}" width="{w}" height="{h}" fill="#14121a"/><image x="{x}" y="{y}" width="{w}" height="{h}" preserveAspectRatio="none" href="data:image/webp;base64,{data}"/><rect x="{x}" y="{y}" width="{w}" height="{h}" fill="none" stroke="#14121a" stroke-width="6"/></g>"##,
            cx = x + w / 2.0,
            cy = y + h / 2.0,
            sx = x + 14.0,
            sy = y + 14.0,
            data = STANDARD.encode(data),
        );
    }
    let (lines, size) = set_title(&c.title, if n == 0 { 1040.0 } else { 620.0 });
    let top = 300.0 - (lines.len() as f64 - 1.0) * size * 0.46;
    let title = lines.iter().enumerate().fold(String::new(), |out, (i, l)| {
        let (y, l) = (top + i as f64 * size * 0.94, escape(l));
        out + &format!(r##"<text x="{x6}" y="{y6}" fill="#14121a" font-size="{size}">{l}</text><text x="72" y="{y}" fill="#ffffff" stroke="#14121a" stroke-width="{sw}" stroke-linejoin="round" paint-order="stroke" font-size="{size}">{l}</text>"##, x6 = 78.0 + size * 0.03, y6 = y + 6.0 + size * 0.03, sw = size * 0.13)
    });
    let by_y = top + (lines.len() as f64 - 1.0) * size * 0.94 + 74.0;
    let by = escape(&c.by.chars().take(44).collect::<String>());
    let by_w = c.by.chars().count().min(44) as f64 * 18.5 + 48.0;
    // Dots that grow towards the corner, the way printed skies do.
    let mut dots = String::new();
    for row in 0..30 {
        for col in 0..52 {
            let (x, y) = (
                col as f64 * 24.0 + if row % 2 == 0 { 0.0 } else { 12.0 },
                630.0 - row as f64 * 12.0,
            );
            let r = 9.0 * (1.0 - row as f64 / 22.0 - (col as f64 / 52.0) * 0.35);
            if r > 0.8 {
                dots += &format!("<circle cx=\"{x}\" cy=\"{y}\" r=\"{r:.1}\"/>");
            }
        }
    }
    let svg = format!(
        r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1200 630"><rect width="1200" height="630" fill="{back}"/><g fill="{accent}" opacity="0.5">{dots}</g>{covers}<g font-family="Suddenly Boom">{title}</g><g transform="rotate(-1.5 72 {by_y})"><rect x="78" y="{ry2}" width="{by_w}" height="52" fill="#14121a"/><rect x="72" y="{ry}" width="{by_w}" height="52" fill="#ffffff" stroke="#14121a" stroke-width="4"/><text x="96" y="{by_y}" font-family="Suddenly Letters" font-weight="700" font-size="28" fill="#14121a">{by}</text></g><rect x="7" y="7" width="1186" height="616" fill="none" stroke="{ink}" stroke-width="6"/></svg>"##,
        ry = by_y - 36.0,
        ry2 = by_y - 30.0,
    );
    let png = tokio::task::spawn_blocking(move || -> anyhow::Result<Vec<u8>> {
        let options = usvg::Options {
            font_family: "Suddenly Letters".into(),
            ..Default::default()
        };
        let tree = usvg::Tree::from_str(
            &svg,
            &options,
            &usvg::Resolvers {
                font: &*FONTS,
                ..Default::default()
            },
        )?;
        let mut sheet =
            tiny_skia::Pixmap::new(1200, 630).ok_or_else(|| anyhow::anyhow!("no room to draw"))?;
        resvg::render(&tree, tiny_skia::Transform::identity(), &mut sheet.as_mut());
        Ok(sheet.encode_png()?)
    })
    .await??;
    Ok(png)
}

pub async fn answer(app: &App, c: Card) -> Reply<Response> {
    let name = hex::encode(sha(format!(
        "2|{}|{}|{}|{}",
        c.title,
        c.by,
        c.colors,
        c.covers
            .iter()
            .map(|c| c.image.as_str())
            .collect::<Vec<_>>()
            .join(",")
    )));
    let path = app.config.data.join("cards").join(format!("{name}.png"));
    let png = match tokio::fs::read(&path).await {
        Ok(p) => p,
        Err(_) => {
            let _place = app.darkroom.acquire().await.map_err(anyhow::Error::from)?;
            let p = draw(app, &c).await?;
            tokio::fs::write(&path, &p).await?;
            p
        }
    };
    // Like the pictures on it, not for caches on the way.
    Ok((
        [
            (header::CONTENT_TYPE, "image/png"),
            (header::CACHE_CONTROL, "private, max-age=3600"),
        ],
        png,
    )
        .into_response())
}

/// Cards show covers, so they don't stay around long after a book is hidden or deleted. They are drawn again when needed.
pub async fn forget_old(app: &App) -> Reply<()> {
    let mut all = tokio::fs::read_dir(app.config.data.join("cards")).await?;
    while let Some(card) = all.next_entry().await? {
        if card
            .metadata()
            .await?
            .modified()?
            .elapsed()
            .is_ok_and(|age| age.as_secs() > 7 * 86400)
        {
            tokio::fs::remove_file(card.path()).await?;
        }
    }
    Ok(())
}

#[test]
fn titles_fit() {
    assert_eq!(set_title("The Keeper", 620.0).0, ["The", "Keeper"]);
    let (lines, size) = set_title("The Cat Who Would Not Go To The Moon", 620.0);
    assert!(lines.len() <= 3 && size > 40.0, "{lines:?} {size}");
    assert_eq!(set_title("", 620.0).0.len(), 1);
}
