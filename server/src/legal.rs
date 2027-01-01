//! The terms and the privacy policy. The words are in `site/`; who stands behind them is up to whoever runs the server.

use std::sync::Arc;

use anyhow::bail;
use axum::{
    Router,
    response::{Html, Redirect},
    routing::get,
};

use crate::{App, config::text, pages::escape, problem::problem};

/// Who people make their contract with, as the law wants it shown.
#[derive(Clone)]
pub struct Legal {
    pub name: String,
    pub address: String,
    /// The number of the company, which is its tax number too.
    pub number: String,
    /// Read by a person.
    pub email: String,
    /// Whose computer the server runs on, and in which country.
    pub host: String,
}

impl Legal {
    pub fn from_env() -> anyhow::Result<Option<Legal>> {
        let all =
            ["NAME", "ADDRESS", "NUMBER", "EMAIL", "HOST"].map(|k| text(&format!("LEGAL_{k}")));
        Ok(match all {
            [
                Some(name),
                Some(address),
                Some(number),
                Some(email),
                Some(host),
            ] => Some(Legal {
                name,
                address,
                number,
                email,
                host,
            }),
            [None, None, None, None, None] => None,
            _ => bail!(
                "LEGAL_NAME, LEGAL_ADDRESS, LEGAL_NUMBER, LEGAL_EMAIL and LEGAL_HOST go together: all five or none."
            ),
        })
    }

    /// Puts the details into a page that has gaps for them.
    fn fill(&self, page: &str, site: &str) -> String {
        [
            ("[[name]]", self.name.as_str()),
            ("[[address]]", &self.address),
            ("[[number]]", &self.number),
            ("[[email]]", &self.email),
            ("[[host]]", &self.host),
            ("[[site]]", site),
        ]
        .iter()
        .fold(page.to_owned(), |page, (gap, words)| {
            page.replace(gap, &escape(words))
        })
        // Links to these pages stay hidden where there are none.
        .replace("data-legal hidden", "data-legal")
    }
}

pub fn pages(app: &App) -> Router<Arc<App>> {
    let site = app.config.public_url.split("//").last().unwrap_or_default();
    let page = |file: &str| {
        let legal = app.config.legal.as_ref()?;
        let text = std::fs::read_to_string(app.config.site.join(file)).ok()?;
        Some(Html(legal.fill(&text, site)))
    };
    let mut all = Router::new();
    for name in ["terms", "privacy"] {
        let (address, file) = (format!("/{name}"), format!("/{name}.html"));
        all = match page(&file[1..]) {
            Some(text) => all
                .route(&address, get(async move || text.clone()))
                .route(&file, get(async move || Redirect::permanent(&address))),
            // Otherwise the file itself would be handed out, gaps and all.
            None => all.route(
                &file,
                get(async || problem(404, "missing", "There is nothing at this address.")),
            ),
        };
    }
    // Everywhere else on the site it's only the links to these two that have to show.
    let mut linked = vec![String::new(), "blog/".into()];
    let articles = std::fs::read_dir(app.config.site.join("blog"));
    linked.extend(
        articles
            .into_iter()
            .flatten()
            .flatten()
            .filter_map(|a| Some(format!("blog/{}/", a.file_name().to_str()?))),
    );
    for at in linked {
        if let Some(text) = page(&format!("{at}index.html")) {
            all = all.route(&format!("/{at}"), get(async move || text.clone()));
        }
    }
    all
}

#[test]
fn details_go_where_the_gaps_are() {
    let legal = Legal {
        name: "Ink & Sons <Ltd>".into(),
        address: "1 Sea Wall, Lisbon".into(),
        number: "500000000".into(),
        email: "hello@example.com".into(),
        host: "A cupboard in Portugal".into(),
    };
    let page = r#"<p data-legal hidden>[[name]], [[address]], [[number]]</p><a href="mailto:[[email]]">[[site]]</a>"#;
    assert_eq!(
        legal.fill(page, "comics.example.com"),
        r#"<p data-legal>Ink &amp; Sons &lt;Ltd&gt;, 1 Sea Wall, Lisbon, 500000000</p><a href="mailto:hello@example.com">comics.example.com</a>"#
    );
}
