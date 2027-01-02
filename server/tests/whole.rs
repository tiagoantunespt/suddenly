//! The whole server, against its own throwaway Postgres, PostgREST and stand-ins.
//! `docker compose run --rm test` brings all it needs. Outside Docker it wants Postgres 18 and PostgREST installed.

use std::{
    io::Cursor,
    net::SocketAddr,
    path::{Path, PathBuf},
    process::{Child, Command, Stdio},
    sync::Arc,
    time::Duration,
};

use reqwest::{Client, Method, StatusCode};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use suddenly_server::{
    App, auth,
    billing::signature,
    config::{Config, R2},
    files,
    legal::Legal,
    migrate, web,
};

const SECRET: &str = "whsec_test";

fn port() -> u16 {
    // Each only once: a port is free again until its program listens, so another test could get the same one.
    static GIVEN: std::sync::Mutex<std::collections::BTreeSet<u16>> =
        std::sync::Mutex::new(std::collections::BTreeSet::new());
    loop {
        let p = std::net::TcpListener::bind("127.0.0.1:0")
            .unwrap()
            .local_addr()
            .unwrap()
            .port();
        if GIVEN.lock().unwrap().insert(p) {
            return p;
        }
    }
}

fn postgres_bin() -> PathBuf {
    let brew = Command::new("brew")
        .args(["--prefix", "postgresql@18"])
        .output()
        .ok()
        .map(|o| PathBuf::from(String::from_utf8_lossy(&o.stdout).trim()).join("bin"));
    brew.filter(|p| p.join("postgres").exists())
        .unwrap_or_default()
}

struct Town {
    children: Vec<Child>,
    folder: PathBuf,
    base: String,
    standins: String,
    owner: String,
    app: Arc<App>,
}

impl Drop for Town {
    fn drop(&mut self) {
        // Postgres was started first, so it stops last, and it tidies up after itself when asked politely.
        // The others would ignore an interrupt when a script runs the tests in the background.
        for (i, c) in self.children.iter_mut().enumerate().rev() {
            let _ = if i == 0 {
                Command::new("kill")
                    .args(["-INT", &c.id().to_string()])
                    .status()
                    .map(|_| ())
            } else {
                c.kill()
            };
            let _ = c.wait();
        }
        let _ = std::fs::remove_dir_all(&self.folder);
    }
}

async fn town() -> Town {
    town_with(None).await
}

/// Something that speaks S3 like R2 does, checks signatures, and keeps what it gets in a folder.
async fn bucket(folder: &Path) -> R2 {
    std::fs::create_dir_all(folder.join("comics")).unwrap();
    let mut s3 = s3s::service::S3ServiceBuilder::new(s3s_fs::FileSystem::new(folder).unwrap());
    s3.set_auth(s3s::auth::SimpleAuth::from_single("the-key", "the-secret"));
    let (s3, socket) = (
        s3.build(),
        tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap(),
    );
    let endpoint = format!("http://{}", socket.local_addr().unwrap());
    tokio::spawn(async move {
        while let Ok((wire, _)) = socket.accept().await {
            tokio::spawn(
                hyper_util::server::conn::auto::Builder::new(hyper_util::rt::TokioExecutor::new())
                    .serve_connection(hyper_util::rt::TokioIo::new(wire), s3.clone())
                    .into_owned(),
            );
        }
    });
    R2 {
        endpoint,
        bucket: "comics".into(),
        key_id: "the-key".into(),
        secret: "the-secret".into(),
    }
}

async fn town_with(r2: Option<R2>) -> Town {
    let folder = std::env::temp_dir().join(format!("suddenly-test-{:x}", rand::random::<u64>()));
    let (bin, pg, rest, stand, me) = (postgres_bin(), port(), port(), port(), port());
    let data = folder.join("pg");
    std::fs::create_dir_all(&folder).unwrap();
    let made = Command::new(bin.join("initdb"))
        .args([
            "-U",
            "postgres",
            "--auth=trust",
            "--no-sync",
            "-E",
            "UTF8",
            "--locale=C",
            "-D",
        ])
        .arg(&data)
        .stdout(Stdio::null())
        .status()
        .expect("Postgres is installed");
    assert!(made.success());
    let quiet = |c: &mut Command| {
        c.stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .unwrap()
    };
    let mut children = vec![quiet(
        Command::new(bin.join("postgres"))
            .arg("-D")
            .arg(&data)
            .args([
                "-p",
                &pg.to_string(),
                "-c",
                "listen_addresses=127.0.0.1",
                "-c",
                "unix_socket_directories=",
                "-c",
                "fsync=off",
            ]),
    )];
    let url = |who: &str, db: &str| format!("postgres://{who}@127.0.0.1:{pg}/{db}");
    let mut db = None;
    for _ in 0..100 {
        db = sqlx::PgPool::connect(&url("postgres", "postgres"))
            .await
            .ok();
        if db.is_some() {
            break;
        }
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
    let db = db.expect("Postgres starts");
    for s in [
        "create role member nologin",
        "create role authenticator login noinherit",
        "grant member to authenticator",
        "create role suddenly_server login",
        "create database suddenly",
    ] {
        sqlx::query(s).execute(&db).await.unwrap();
    }
    let owner = url("postgres", "suddenly");
    migrate(&owner).await.unwrap();
    let jwt = "a secret of at least thirty-two characters";
    children.push(quiet(
        Command::new("postgrest")
            .env("PGRST_DB_URI", url("authenticator", "suddenly"))
            .env("PGRST_DB_SCHEMAS", "api")
            .env("PGRST_JWT_SECRET", jwt)
            .env("PGRST_SERVER_HOST", "127.0.0.1")
            .env("PGRST_SERVER_PORT", rest.to_string()),
    ));
    children.push(quiet(
        Command::new(env!("CARGO_BIN_EXE_standins"))
            .env("STANDINS_PORT", stand.to_string())
            .env("STANDINS_PACE", "0.05")
            .env("STRIPE_WEBHOOK_SECRET", SECRET)
            .env(
                "WEBHOOK_URL",
                format!("http://127.0.0.1:{me}/api/stripe/webhook"),
            ),
    ));
    let web_folder = folder.join("web");
    std::fs::create_dir_all(&web_folder).unwrap();
    std::fs::write(web_folder.join("page.html"), "<html><head><!--head--></head><body><div id=root><!--plain--></div><!--data--></body></html>").unwrap();
    std::fs::write(web_folder.join("index.html"), "<html>the web app</html>").unwrap();
    let site_folder = folder.join("site");
    std::fs::create_dir_all(&site_folder).unwrap();
    std::fs::write(
        site_folder.join("terms.html"),
        "<html>Terms of [[name]], [[address]]</html>",
    )
    .unwrap();
    // The blog: a page that lists the articles, one article, and the pictures in it.
    for at in ["blog", "blog/a-guide", "blog/pictures"] {
        std::fs::create_dir_all(site_folder.join(at)).unwrap();
        if at != "blog/pictures" {
            let page = format!("<html>{at}<p data-legal hidden>Terms</p></html>");
            std::fs::write(site_folder.join(at).join("index.html"), page).unwrap();
        }
    }
    let (base, standins) = (
        format!("http://127.0.0.1:{me}"),
        format!("http://127.0.0.1:{stand}"),
    );
    let config = Config {
        public_url: base.clone(),
        listen: ([127, 0, 0, 1], me).into(),
        database_url: url("suddenly_server", "suddenly"),
        connections: 8,
        postgrest_url: format!("http://127.0.0.1:{rest}"),
        jwt_secret: jwt.into(),
        data: folder.join("data"),
        r2,
        web: web_folder,
        site: site_folder,
        dev: true,
        dev_origin: None,
        trust_proxy: true,
        smtp_url: None,
        mail_from: "Suddenly <a@example.com>".into(),
        admins: vec!["boss@example.com".into()],
        legal: Some(Legal {
            name: "Ink & Sons".into(),
            address: "1 Sea Wall".into(),
            number: "500000000".into(),
            email: "hello@example.com".into(),
            host: "A cupboard in Portugal".into(),
        }),
        google: Some(("suddenly".into(), "k".into())),
        google_url: format!("http://localhost:{stand}/google"),
        openrouter_key: Some("k".into()),
        openrouter_url: format!("{standins}/api/v1"),
        stripe_key: Some("k".into()),
        stripe_url: standins.clone(),
        stripe_webhook_secret: Some(SECRET.into()),
        stripe_tax: false,
        plans: toml::from_str(include_str!("../plans.toml")).unwrap(),
    };
    let app = App::new(config).await.unwrap();
    let socket = tokio::net::TcpListener::bind(("127.0.0.1", me))
        .await
        .unwrap();
    let serving = web::router(app.clone()).into_make_service_with_connect_info::<SocketAddr>();
    tokio::spawn(async move { axum::serve(socket, serving).await });
    for address in [
        format!("http://127.0.0.1:{rest}/"),
        format!("{standins}/v1/prices"),
    ] {
        for _ in 0..100 {
            if reqwest::get(&address).await.is_ok() {
                break;
            }
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
    }
    Town {
        children,
        folder,
        base,
        standins,
        owner,
        app,
    }
}

/// Someone in a browser, or a Mac with a token.
struct Person<'a> {
    town: &'a Town,
    http: Client,
    cookie: Option<String>,
    token: Option<String>,
}

impl Town {
    fn stranger(&self) -> Person<'_> {
        Person {
            town: self,
            http: Client::builder()
                .redirect(reqwest::redirect::Policy::none())
                .build()
                .unwrap(),
            cookie: None,
            token: None,
        }
    }

    async fn member(&self, handle: &str) -> Person<'_> {
        let mut p = self.stranger();
        p.sign_in(&format!("{handle}@example.com")).await;
        let (s, v) = p
            .post(
                "/api/me/claim",
                json!({ "handle": handle, "name": handle.to_uppercase() }),
            )
            .await;
        assert_eq!(s, 200, "{v}");
        p
    }

    async fn sql(&self, q: &str) {
        let db = sqlx::PgPool::connect(&self.owner).await.unwrap();
        sqlx::raw_sql(q).execute(&db).await.unwrap();
    }
}

impl Person<'_> {
    /// To Google and back, being whoever they like there. Gives back where they end up.
    async fn google(&mut self, start: &str, email: &str, foreign: bool) -> String {
        let r = self.ask(Method::GET, start).send().await.unwrap();
        assert_eq!(r.status(), 303);
        let to = r.headers()["location"]
            .to_str()
            .unwrap()
            .replace("/google/auth?", "/google/choose?")
            .replace("localhost", "127.0.0.1");
        let trip = r.headers()["set-cookie"]
            .to_str()
            .unwrap()
            .split(';')
            .next()
            .unwrap()
            .to_owned();
        assert!(trip.starts_with("suddenly_trip=ey"), "{trip}");
        let r = self
            .http
            .get(format!(
                "{to}&email={}{}",
                email.replace('@', "%40"),
                if foreign { "&foreign=1" } else { "" }
            ))
            .send()
            .await
            .unwrap();
        let back = r.headers()["location"].to_str().unwrap().to_owned();
        assert_eq!(
            self.http.get(&back).send().await.unwrap().headers()["location"]
                .to_str()
                .unwrap(),
            format!("{}/signin?oops=google", self.town.base),
            "useless in another browser"
        );
        let go = |cookies: String| self.http.get(&back).header("Cookie", cookies).send();
        let r = go([self.cookie.clone(), Some(trip.clone())]
            .into_iter()
            .flatten()
            .collect::<Vec<_>>()
            .join("; "))
        .await
        .unwrap();
        let session = r
            .headers()
            .get_all("set-cookie")
            .iter()
            .filter_map(|c| c.to_str().ok())
            .find(|c| c.starts_with("suddenly="))
            .map(|c| c.split(';').next().unwrap().to_owned());
        assert!(
            r.headers()
                .get_all("set-cookie")
                .iter()
                .any(|c| c.to_str().unwrap().starts_with("suddenly_trip=;"))
        );
        let end = r.headers()["location"]
            .to_str()
            .unwrap()
            .strip_prefix(&self.town.base)
            .unwrap()
            .to_owned();
        if session.is_some() {
            assert!(
                go(trip).await.unwrap().headers()["location"]
                    .to_str()
                    .unwrap()
                    .contains("oops=google"),
                "a code works once"
            );
            self.cookie = session;
        }
        end
    }

    async fn with_password(&mut self, email: &str, password: &str) -> StatusCode {
        let r = self
            .http
            .post(format!("{}/api/auth/password", self.town.base))
            .json(&json!({ "email": email, "password": password }))
            .send()
            .await
            .unwrap();
        if r.status() == 200 {
            self.cookie = Some(
                r.headers()["set-cookie"]
                    .to_str()
                    .unwrap()
                    .split(';')
                    .next()
                    .unwrap()
                    .to_owned(),
            );
        }
        r.status()
    }

    async fn sign_in(&mut self, email: &str) {
        let (_, v) = self
            .post("/api/auth/start", json!({ "email": email }))
            .await;
        let r = self
            .http
            .post(format!("{}/api/auth/finish", self.town.base))
            .json(&json!({ "email": email, "code": v["code"] }))
            .send()
            .await
            .unwrap();
        assert_eq!(r.status(), 200);
        let c = r.headers()["set-cookie"].to_str().unwrap().to_owned();
        assert!(c.contains("HttpOnly") && c.contains("SameSite=Lax"), "{c}");
        self.cookie = Some(c.split(';').next().unwrap().to_owned());
    }

    fn ask(&self, m: Method, path: &str) -> reqwest::RequestBuilder {
        let mut r = self
            .http
            .request(m, format!("{}{path}", self.town.base))
            .header("Origin", &self.town.base);
        if let Some(c) = &self.cookie {
            r = r.header("Cookie", c);
        }
        if let Some(t) = &self.token {
            r = r.bearer_auth(t);
        }
        r
    }

    async fn send(&self, r: reqwest::RequestBuilder) -> (StatusCode, Value) {
        let a = r.send().await.unwrap();
        let s = a.status();
        let t = a.text().await.unwrap();
        (s, serde_json::from_str(&t).unwrap_or(Value::String(t)))
    }
    async fn get(&self, path: &str) -> (StatusCode, Value) {
        self.send(self.ask(Method::GET, path)).await
    }
    async fn post(&self, path: &str, body: Value) -> (StatusCode, Value) {
        self.send(self.ask(Method::POST, path).json(&body)).await
    }
    async fn patch(&self, path: &str, body: Value) -> (StatusCode, Value) {
        self.send(
            self.ask(Method::PATCH, path)
                .header("Prefer", "return=representation")
                .json(&body),
        )
        .await
    }
    async fn delete(&self, path: &str) -> (StatusCode, Value) {
        self.send(self.ask(Method::DELETE, path)).await
    }

    async fn open_to(&self, book: &str, visibility: &str) {
        let (s, v) = self
            .post(
                &format!("/api/books/{book}/visibility"),
                json!({ "visibility": visibility }),
            )
            .await;
        assert_eq!(s, 200, "{v}");
    }

    async fn publish(
        &self,
        book: Option<&Value>,
        title: &str,
        pictures: &[Vec<u8>],
        visibility: &str,
    ) -> Value {
        let (s, v) = self.try_publish(book, title, pictures, visibility).await;
        assert_eq!(s, 200, "{v}");
        v
    }
    async fn try_publish(
        &self,
        book: Option<&Value>,
        title: &str,
        pictures: &[Vec<u8>],
        visibility: &str,
    ) -> (StatusCode, Value) {
        let pages: Vec<Value> = pictures.iter().map(|p| json!({ "w": 477, "h": 738, "image": hash(p), "panels": [{ "points": [[0.1, 0.1], [0.9, 0.1], [0.9, 0.9]], "box": [0.1, 0.1, 0.8, 0.8], "words": "Hello" }], "letters": [{ "image": hash(p), "box": [0.1, 0.1, 0.2, 0.1], "panel": 0, "kind": "speech", "text": "WARN a <cat>!" }] })).collect();
        let (s, e) = self
            .post(
                "/api/editions",
                json!({ "book": book, "title": title, "pages": pages }),
            )
            .await;
        assert_eq!(s, 200, "{e}");
        for h in e["missing"].as_array().unwrap() {
            let p = pictures
                .iter()
                .find(|p| hash(p) == h.as_str().unwrap())
                .unwrap();
            let (s, v) = self
                .send(
                    self.ask(Method::PUT, &format!("/api/files/{}", h.as_str().unwrap()))
                        .body(p.clone()),
                )
                .await;
            assert_eq!(s, 200, "{v}");
        }
        self.post(
            &format!("/api/editions/{}/publish", e["id"].as_str().unwrap()),
            json!({ "visibility": visibility }),
        )
        .await
    }
}

async fn p_ok(r: reqwest::RequestBuilder) {
    let a = r.send().await.unwrap();
    assert!(a.status().is_success(), "{}", a.status());
}

fn hash(p: &[u8]) -> String {
    hex::encode(Sha256::digest(p))
}

fn picture(shade: u8) -> Vec<u8> {
    let mut out = Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(image::RgbImage::from_pixel(
        300,
        460,
        image::Rgb([shade, 53, 36]),
    ))
    .write_to(&mut out, image::ImageFormat::Png)
    .unwrap();
    out.into_inner()
}

#[tokio::test(flavor = "multi_thread")]
async fn signing_in_and_keeping_others_out() {
    let t = town().await;
    let cat = t.member("the-cat").await;
    let rat = t.member("a-rat").await;

    // Codes: five tries, once, and only the right one.
    let s = t.stranger();
    let (_, sent) = s
        .post("/api/auth/start", json!({ "email": "Guess@Example.com" }))
        .await;
    let code = sent["code"].as_str().unwrap().to_owned();
    let wrong = if code == "000000" { "000001" } else { "000000" };
    for _ in 0..5 {
        assert_eq!(
            s.post(
                "/api/auth/finish",
                json!({ "email": "guess@example.com", "code": wrong })
            )
            .await
            .0,
            400
        );
    }
    assert_eq!(
        s.post(
            "/api/auth/finish",
            json!({ "email": "guess@example.com", "code": code })
        )
        .await
        .0,
        400,
        "no sixth try"
    );
    assert_eq!(
        s.post("/api/auth/start", json!({ "email": "not an address" }))
            .await
            .0,
        400
    );
    assert_eq!(
        s.post("/api/auth/start", json!([1])).await.1["error"]["code"],
        "garbled"
    );
    assert_eq!(s.get("/api/me").await.0, 401);
    assert_eq!(s.get("/rest/books").await.0, 401);

    // Addresses.
    assert_eq!(
        rat.post("/api/me/claim", json!({ "handle": "the-cat", "name": "R" }))
            .await
            .0,
        409
    );
    assert_eq!(
        rat.post("/api/me/claim", json!({ "handle": "support", "name": "R" }))
            .await
            .0,
        409
    );
    assert_eq!(rat.get("/api/me/free/the-cat").await.1["free"], false);
    assert_eq!(rat.get("/api/me/free/the-dog").await.1["free"], true);

    // Another site can’t act for someone signed in here.
    let r = cat
        .http
        .post(format!("{}/api/me/claim", t.base))
        .header("Cookie", cat.cookie.as_ref().unwrap())
        .header("Origin", "https://elsewhere.example")
        .json(&json!({ "handle": "thief", "name": "T" }))
        .send()
        .await
        .unwrap();
    assert_eq!(r.status(), 403);
    let r = cat
        .http
        .post(format!("{}/api/me/claim", t.base))
        .header("Cookie", cat.cookie.as_ref().unwrap())
        .json(&json!({ "handle": "thief", "name": "T" }))
        .send()
        .await
        .unwrap();
    assert_eq!(
        r.status(),
        403,
        "nor one that doesn’t say where it comes from"
    );

    // The database only shows people their own things, and only lets them change what is theirs to change.
    let book = cat.publish(None, "Mine", &[picture(1)], "private").await;
    let id = book["id"].as_str().unwrap();
    assert_eq!(
        cat.get("/rest/books?select=title").await.1,
        json!([{ "title": "Mine" }])
    );
    assert_eq!(rat.get("/rest/books").await.1, json!([]));
    assert_eq!(
        rat.patch(
            &format!("/rest/books?id=eq.{id}"),
            json!({ "title": "Rats" })
        )
        .await
        .1,
        json!([])
    );
    assert_eq!(rat.delete(&format!("/api/books/{id}")).await.0, 404);
    let (s, v) = cat
        .patch(
            &format!("/rest/books?id=eq.{id}&select=title"),
            json!({ "title": "Still mine" }),
        )
        .await;
    assert_eq!((s.as_u16(), v), (200, json!([{ "title": "Still mine" }])));
    for change in [
        json!({ "pages": [] }),
        json!({ "owner": id }),
        json!({ "key": "x" }),
        json!({ "edition": 9 }),
        json!({ "visibility": "public" }),
    ] {
        assert_eq!(
            cat.patch(&format!("/rest/books?id=eq.{id}"), change.clone())
                .await
                .0,
            403,
            "{change}"
        );
    }
    assert_eq!(
        rat.post(
            &format!("/api/books/{id}/visibility"),
            json!({ "visibility": "public" })
        )
        .await
        .0,
        404
    );
    assert_eq!(
        cat.post(
            &format!("/api/books/{id}/visibility"),
            json!({ "visibility": "everyone" })
        )
        .await
        .0,
        400
    );
    assert_eq!(
        cat.post("/rest/books", json!({ "title": "x" })).await.0,
        403
    );
    assert_eq!(
        cat.patch("/rest/profiles?id=not.is.null", json!({ "handle": "new" }))
            .await
            .0,
        403,
        "addresses go through the server"
    );
    assert_eq!(cat.get("/rest/users").await.0, 404);
    assert_eq!(cat.get("/rest/rpc/hold").await.0, 404);
    assert_eq!(
        reqwest::get(format!("{}/books", t.app.config.postgrest_url))
            .await
            .unwrap()
            .status(),
        401
    );

    // Signing out ends it for good.
    let old = cat.cookie.clone();
    cat.post("/api/auth/out", json!({})).await;
    assert_eq!(
        Person {
            cookie: old,
            ..t.stranger()
        }
        .get("/api/me")
        .await
        .0,
        401
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn what_a_plan_lets_others_read() {
    let t = town().await;
    let (cat, rat) = (t.member("the-cat").await, t.member("a-rat").await);
    let sharing = async || cat.get("/api/me").await.1["sharing"].clone();
    let one = cat.publish(None, "One", &[picture(1)], "public").await;
    let two = cat.publish(None, "Two", &[picture(1)], "link").await;
    let hidden = cat.publish(None, "Hidden", &[picture(1)], "private").await;
    let id = |b: &Value| b["id"].as_str().unwrap().to_owned();
    assert_eq!(
        sharing().await,
        json!({ "used": 2, "most": 2 }),
        "private ones don’t count"
    );

    // A third is refused, however it is tried, and nothing half-done stays behind.
    for how in ["public", "link"] {
        let (s, v) = cat.try_publish(None, "Three", &[picture(1)], how).await;
        assert_eq!(
            (s.as_u16(), v["error"]["code"].as_str()),
            (402, Some("too_many")),
            "{v}"
        );
        assert_eq!(
            cat.post(
                &format!("/api/books/{}/visibility", id(&hidden)),
                json!({ "visibility": how })
            )
            .await
            .0,
            402
        );
    }
    assert_eq!(
        cat.get("/rest/books?select=title")
            .await
            .1
            .as_array()
            .unwrap()
            .len(),
        3
    );
    rat.publish(None, "Loot", &[picture(1)], "public").await;

    // What is out can get new editions, and change between public and link.
    assert_eq!(
        cat.publish(Some(&one["id"]), "One", &[picture(2)], "public")
            .await["edition"],
        2
    );
    cat.open_to(&id(&one), "link").await;
    cat.open_to(&id(&one), "public").await;
    // Making room.
    cat.open_to(&id(&two), "private").await;
    // Two at the same time don’t both get the last place.
    let race = async |b: &Value| {
        cat.post(
            &format!("/api/books/{}/visibility", id(b)),
            json!({ "visibility": "public" }),
        )
        .await
    };
    let (a, b) = tokio::join!(race(&two), race(&hidden));
    let mut both = [a.0.as_u16(), b.0.as_u16()];
    both.sort();
    assert_eq!(both, [200, 402]);

    // With a plan there is no limit. When it ends everything stays out, but nothing is added.
    t.sql("insert into private.subscriptions (user_id, plan, every, status, starts_at, ends_at) select id, 'inks', 'month', 'active', now(), now() + interval '1 month' from api.profiles where handle = 'the-cat'").await;
    assert_eq!(sharing().await, json!({ "used": 2, "most": null }));
    let four = cat.publish(None, "Four", &[picture(1)], "public").await;
    t.sql("update private.subscriptions set status = 'canceled'")
        .await;
    assert_eq!(sharing().await, json!({ "used": 3, "most": 2 }));
    assert_eq!(
        cat.publish(Some(&four["id"]), "Four", &[picture(3)], "public")
            .await["edition"],
        2
    );
    assert_eq!(
        cat.try_publish(None, "Five", &[picture(1)], "public")
            .await
            .0,
        402
    );
    assert_eq!(
        t.stranger().get("/api/public/pages/the-cat").await.1["books"]
            .as_array()
            .unwrap()
            .len(),
        3
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn passwords() {
    let t = town().await;
    let (cat, first, second, third) = (
        "cat@example.com",
        "fish lamp tuesday robot",
        "quiet stairs seven kettles",
        "gulls over the harbour wall",
    );
    let s = t.stranger();
    let send = async |body: Value| s.post("/api/auth/start", body).await;

    // A new account with a password. The code proves the address.
    assert_eq!(
        send(json!({ "email": cat, "password": "password123" }))
            .await
            .1["error"]["code"],
        "weak"
    );
    let (_, v) = send(json!({ "email": cat, "password": first })).await;
    assert_eq!(
        s.post(
            "/api/auth/password",
            json!({ "email": cat, "password": first })
        )
        .await
        .0,
        400,
        "not before the code"
    );
    assert_eq!(
        s.post(
            "/api/auth/finish",
            json!({ "email": cat, "code": v["code"], "password": "password123" })
        )
        .await
        .1["error"]["code"],
        "weak"
    );
    assert_eq!(
        s.post(
            "/api/auth/finish",
            json!({ "email": cat, "code": v["code"], "password": first })
        )
        .await
        .0,
        200
    );
    let (mut a, mut b) = (t.stranger(), t.stranger());
    assert_eq!(a.with_password(" Cat@Example.com", first).await, 200);
    assert_eq!(a.get("/api/me").await.1["password"], true);

    // Wrong passwords and unknown people get the same answer.
    let (wrong, nobody) = (
        s.post(
            "/api/auth/password",
            json!({ "email": cat, "password": second }),
        )
        .await,
        s.post(
            "/api/auth/password",
            json!({ "email": "nobody@example.com", "password": second }),
        )
        .await,
    );
    assert_eq!((wrong.0.as_u16(), &wrong), (400, &nobody));

    // Changing it needs the old one or a code, and signs out the others.
    assert_eq!(b.with_password(cat, first).await, 200);
    assert_eq!(
        a.post("/api/me/password", json!({ "password": second }))
            .await
            .1["error"]["code"],
        "proof"
    );
    assert_eq!(
        a.post(
            "/api/me/password",
            json!({ "password": second, "current": third })
        )
        .await
        .1["error"]["code"],
        "wrong_password"
    );
    assert_eq!(
        a.post(
            "/api/me/password",
            json!({ "password": second, "code": "000000" })
        )
        .await
        .1["error"]["code"],
        "wrong_code"
    );
    assert_eq!(
        a.post(
            "/api/me/password",
            json!({ "password": second, "current": first })
        )
        .await
        .0,
        200
    );
    assert_eq!(
        (
            a.get("/api/me").await.0.as_u16(),
            b.get("/api/me").await.0.as_u16()
        ),
        (200, 401)
    );
    assert_eq!(b.with_password(cat, first).await, 400);
    assert_eq!(b.with_password(cat, second).await, 200);

    // A forgotten one: a code, a new password, and everybody else is out.
    let (_, v) = send(json!({ "email": cat, "password": third })).await;
    assert_eq!(
        s.post(
            "/api/auth/finish",
            json!({ "email": cat, "code": v["code"], "password": third })
        )
        .await
        .0,
        200
    );
    assert_eq!(
        (
            a.get("/api/me").await.0.as_u16(),
            b.get("/api/me").await.0.as_u16()
        ),
        (401, 401)
    );
    assert_eq!(b.with_password(cat, third).await, 200);

    // Someone who starts with another person's address leaves no password behind for them.
    let (_, v) = send(json!({ "email": "owner@example.com", "password": first })).await;
    assert_eq!(
        s.post(
            "/api/auth/finish",
            json!({ "email": "owner@example.com", "code": v["code"] })
        )
        .await
        .0,
        200
    );
    assert_eq!(a.with_password("owner@example.com", first).await, 400);

    // Without one so far, a code sets the first, and nobody is signed out.
    let (mut c, d) = (t.member("dog").await, t.member("bird").await);
    let other = Person {
        cookie: c.cookie.clone(),
        ..t.stranger()
    };
    c.cookie = None;
    c.sign_in("dog@example.com").await;
    assert_eq!(
        c.post(
            "/api/me/password",
            json!({ "password": first, "current": "" })
        )
        .await
        .1["error"]["code"],
        "wrong_password"
    );
    let (_, v) = send(json!({ "email": "dog@example.com" })).await;
    assert_eq!(
        d.post(
            "/api/me/password",
            json!({ "password": first, "code": v["code"] })
        )
        .await
        .0,
        400,
        "somebody else's code"
    );
    assert_eq!(
        c.post(
            "/api/me/password",
            json!({ "password": first, "code": v["code"] })
        )
        .await
        .0,
        200
    );
    assert_eq!(other.get("/api/me").await.0, 200);

    // Guessing ends after ten tries, even with the right one. The code still works.
    for _ in 0..10 {
        a.with_password("bird@example.com", second).await;
    }
    assert_eq!(a.with_password("bird@example.com", second).await, 429);
    a.sign_in("bird@example.com").await;
}

#[tokio::test(flavor = "multi_thread")]
async fn google() {
    let t = town().await;
    assert_eq!(t.stranger().get("/api/auth/ways").await.1["google"], true);

    // Somebody new, and the same person again after their address changed at Google's side of things.
    let mut fox = t.stranger();
    assert_eq!(
        fox.google(
            "/api/auth/google?then=/connect%3Fcode%3DABCD",
            "fox@gmail.com",
            false
        )
        .await,
        "/connect?code=ABCD"
    );
    let me = fox.get("/api/me").await.1;
    assert_eq!(
        (&me["email"], &me["google"], &me["password"]),
        (
            &json!("fox@gmail.com"),
            &json!("fox@gmail.com"),
            &json!(false)
        )
    );
    let mut again = t.stranger();
    assert_eq!(
        again
            .google(
                "/api/auth/google?then=https://evil.example",
                "fox@gmail.com",
                false
            )
            .await,
        "/app"
    );
    assert_eq!(again.get("/api/me").await.1["id"], me["id"]);

    // The address of an account that is here already: the same account, if Google can vouch for it.
    let cat = t.member("cat").await;
    let mut g = t.stranger();
    assert_eq!(
        g.google("/api/auth/google", "cat@example.com", true).await,
        "/signin?oops=google-vouch"
    );
    assert!(g.cookie.is_none());
    assert_eq!(
        g.google("/api/auth/google", "stranger@example.com", true)
            .await,
        "/signin?oops=google-vouch"
    );
    assert_eq!(
        g.google("/api/auth/google", "cat@example.com", false).await,
        "/app"
    );
    assert_eq!(
        g.get("/api/me").await.1["id"],
        cat.get("/api/me").await.1["id"]
    );

    // Connecting from the settings works with any address, but not with somebody else's Google.
    let mut dog = t.member("dog").await;
    assert_eq!(
        dog.google(
            "/api/auth/google?connect=1&then=/app/settings",
            "fox@gmail.com",
            false
        )
        .await,
        "/app/settings?oops=google-taken"
    );
    assert_eq!(
        dog.google(
            "/api/auth/google?connect=1&then=/app/settings",
            "dog@work.example",
            true
        )
        .await,
        "/app/settings"
    );
    let me = dog.get("/api/me").await.1;
    assert_eq!(
        (&me["email"], &me["google"]),
        (&json!("dog@example.com"), &json!("dog@work.example"))
    );
    let mut g = t.stranger();
    assert_eq!(
        g.google("/api/auth/google", "dog@work.example", true).await,
        "/app"
    );
    assert_eq!(g.get("/api/me").await.1["id"], me["id"]);
    assert_eq!(dog.delete("/api/me/google").await.0, 200);
    assert_eq!(dog.get("/api/me").await.1["google"], Value::Null);
    let r = t
        .stranger()
        .ask(Method::GET, "/api/auth/google?connect=1")
        .send()
        .await
        .unwrap();
    assert!(
        r.headers()["location"]
            .to_str()
            .unwrap()
            .ends_with("/signin"),
        "only when signed in"
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn the_admin_page() {
    const MAC: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Version/26.0 Safari/605.1.15";
    const PHONE: &str = "Mozilla/5.0 (iPhone; CPU iPhone OS 19_0 like Mac OS X) CriOS/140.0 Mobile/15E148 Safari/604.1";
    let t = town().await;
    let (cat, boss) = (t.member("the-cat").await, t.member("boss").await);

    // Only for the boss, and only in a browser. Nobody else learns that it is there.
    let nothing = t.stranger().get("/api/nothing-at-all").await;
    for path in [
        "/api/admin/overview",
        "/api/admin/live",
        "/api/admin/pages",
        "/api/admin/people/the-cat",
    ] {
        assert_eq!(t.stranger().get(path).await, nothing);
        assert_eq!(cat.get(path).await, nothing);
        assert_eq!(boss.get(path).await.0, 200);
    }
    assert_eq!(
        (
            &cat.get("/api/me").await.1["admin"],
            &boss.get("/api/me").await.1["admin"]
        ),
        (&json!(false), &json!(true))
    );
    t.sql("insert into private.sessions (id, user_id, token_hash, kind, expires_at) select gen_random_uuid(), id, sha256('sdl_boss'), 'mac', now() + interval '1 day' from private.users where email = 'boss@example.com'").await;
    let mac = Person {
        token: Some("sdl_boss".into()),
        ..t.stranger()
    };
    assert_eq!(mac.get("/api/me").await.0, 200);
    assert_eq!(mac.get("/api/admin/overview").await, nothing);

    // People come by.
    cat.publish(None, "Lamp", &[picture(1)], "public").await;
    cat.publish(None, "Secret plan", &[picture(2)], "private")
        .await;
    let look = async |p: &Person<'_>, ip: &str, agent: &str, did: &str, path: &str, from: &str| {
        let r = p
            .ask(Method::POST, "/api/public/pulse")
            .header("X-Forwarded-For", ip)
            .header("User-Agent", agent);
        assert_eq!(p.send(r.json(&json!({ "did": did, "path": path, "from": from, "zone": if ip == "3.3.3.3" { "Asia/Calcutta" } else { "Europe/Lisbon" } }))).await.0, 204);
    };
    let s = t.stranger();
    look(
        &s,
        "1.1.1.1",
        MAC,
        "open",
        "/",
        "https://www.google.com/search?q=comics",
    )
    .await;
    look(&s, "1.1.1.1", MAC, "still", "/", "").await;
    look(&s, "1.1.1.1", MAC, "open", "/blog/", &t.base).await;
    look(&s, "1.1.1.1", MAC, "open", "/blog/a-guide/", &t.base).await;
    // On another page than the one Google sent them to.
    look(&s, "1.1.1.1", MAC, "download", "/blog/a-guide/", "").await;
    look(&s, "1.1.1.1", MAC, "open", "/@the-cat/lamp", &t.base).await;
    look(&s, "2.2.2.2", PHONE, "open", "/@the-cat", "").await;
    look(
        &s,
        "3.3.3.3",
        PHONE,
        "open",
        "/@the-cat/secret-plan",
        "newsletter",
    )
    .await;
    // None of these count: a robot, nowhere, the boss, and the cat looking at itself.
    look(&s, "4.4.4.4", "Googlebot/2.1", "open", "/", "").await;
    look(&s, "5.5.5.5", MAC, "open", "/@nobody", "").await;
    for path in [
        "/blog/my-own",
        "/blog/..",
        "/blog/pictures",
        "/blog/a-guide/x",
    ] {
        look(&s, "5.5.5.5", MAC, "open", path, "").await;
    }
    look(&boss, "6.6.6.6", MAC, "open", "/", "").await;
    look(&cat, "7.7.7.7", MAC, "open", "/@the-cat", "").await;

    let v = boss.get("/api/admin/overview?days=7").await.1;
    let now = |m: &str| v["metrics"][m]["now"].as_f64().unwrap();
    assert_eq!(
        [
            "visitors",
            "views",
            "downloads",
            "accounts",
            "active",
            "comics",
            "cost"
        ]
        .map(now),
        [3.0, 6.0, 1.0, 2.0, 2.0, 2.0, 0.0]
    );
    assert_eq!(
        (
            v["metrics"]["views"]["each"].as_array().unwrap().len(),
            &v["metrics"]["views"]["each"][6]
        ),
        (7, &json!(6.0))
    );
    let names = |k: &str| {
        v[k].as_array()
            .unwrap()
            .iter()
            .map(|r| {
                (
                    r["name"].as_str().unwrap_or("-").to_owned(),
                    r["n"].as_i64().unwrap(),
                )
            })
            .collect::<Vec<_>>()
    };
    assert_eq!(
        names("sources"),
        [
            ("google.com".into(), 1),
            ("direct".into(), 1),
            ("newsletter".into(), 1)
        ],
        "with as many visitors, whoever brought a download comes first"
    );
    let downloads: Vec<_> = v["sources"]
        .as_array()
        .unwrap()
        .iter()
        .map(|s| s["downloads"].as_i64().unwrap())
        .collect();
    assert_eq!(downloads, [1, 0, 0], "it was Google who sent them");
    assert_eq!(names("systems"), [("iPhone".into(), 2), ("Mac".into(), 1)]);
    assert_eq!(
        names("places"),
        [("Europe/Lisbon".into(), 2), ("Asia/Kolkata".into(), 1)],
        "Chrome still calls it Calcutta"
    );
    let mut pages = names("pages");
    pages.sort();
    assert_eq!(
        pages,
        [
            ("".into(), 1),
            ("-".into(), 1),
            ("-".into(), 1),
            ("Lamp".into(), 1),
            ("THE-CAT".into(), 1),
            ("a guide".into(), 1)
        ]
    );
    let blog: Vec<_> = v["pages"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|p| p["area"] == "blog")
        .map(|p| p["address"].as_str().unwrap())
        .collect();
    assert_eq!(blog, ["/blog/", "/blog/a-guide/"]);
    assert!(
        !v.to_string().contains("Secret"),
        "what isn't public has no name here"
    );
    assert!(
        !v.to_string().contains("@example.com"),
        "and nobody an address"
    );
    assert_eq!(
        (
            &v["newcomers"]["joined"],
            &v["newcomers"]["comic"],
            &v["weeks"][0]["people"]
        ),
        (&json!(2), &json!(1), &json!(2))
    );

    // By person and by page, with the readers their owners see too.
    let visit = async |ip: &str, finished: bool| {
        let r = s
            .ask(Method::POST, "/api/public/visit")
            .header("X-Forwarded-For", ip)
            .header("User-Agent", MAC);
        p_ok(r.json(&json!({ "handle": "the-cat", "slug": "lamp", "finished": finished }))).await;
    };
    visit("1.1.1.1", false).await;
    visit("1.1.1.1", true).await;
    visit("8.8.8.8", false).await;
    let v = boss.get("/api/admin/pages?days=7").await.1;
    assert_eq!(
        v,
        json!({ "of": 1, "rows": [{ "name": "THE-CAT", "handle": "the-cat", "visitors": 3, "views": 3, "readers": 2, "finished": 1, "comics": 1, "of": 1 }] })
    );
    let v = boss
        .get("/api/admin/pages?days=7&by=page&sort=readers")
        .await
        .1;
    let list: Vec<_> = v["rows"]
        .as_array()
        .unwrap()
        .iter()
        .map(|r| {
            (
                r["name"].as_str().unwrap(),
                r["address"].as_str().unwrap(),
                r["views"].as_i64().unwrap(),
                r["readers"].as_i64(),
            )
        })
        .collect();
    assert_eq!(
        list,
        [
            ("Lamp", "/@the-cat/lamp", 1, Some(2)),
            ("THE-CAT", "/@the-cat", 1, None)
        ],
        "what isn't public isn't listed"
    );
    let find = async |by: &str, q: &str| {
        boss.get(&format!("/api/admin/pages?by={by}&q={q}")).await.1["of"]
            .as_i64()
            .unwrap()
    };
    assert_eq!(
        (
            find("person", "BOS").await,
            find("person", "%25").await,
            find("page", "lam").await,
            find("page", "secret").await
        ),
        (1, 0, 1, 0),
        "also those nobody visited"
    );
    let v = boss.get("/api/admin/people/The-Cat?days=1").await.1;
    let now = |m: &str| v["metrics"][m]["now"].as_f64().unwrap();
    assert_eq!(
        (
            ["visitors", "views", "readers", "finished"].map(now),
            v["pages"].as_array().unwrap().len(),
            &v["who"]["comics"],
            &v["who"]["public"]
        ),
        ([3.0, 3.0, 2.0, 1.0], 3, &json!(2), &json!(1))
    );
    assert!(
        !v.to_string().contains("ecret") && !v.to_string().contains("@example.com"),
        "{v}"
    );
    let (status, v) = boss.get("/api/admin/people/nobody").await;
    assert_eq!(
        (status.as_u16(), &v["error"]["code"]),
        (404, &json!("nobody")),
        "not the answer for people who may not look"
    );

    let v = boss.get("/api/admin/live").await.1;
    let here = v["here"].as_array().unwrap();
    assert_eq!(
        (
            here.len(),
            here.iter().filter(|g| g["you"] == true).count(),
            &v["minutes"][29]
        ),
        (5, 1, &json!(6)),
        "{v}"
    );
    assert!(!v.to_string().contains("Secret"));
    assert_eq!(
        v["news"]
            .as_array()
            .unwrap()
            .iter()
            .filter(|n| n["what"] == "download" && n["about"] == "Europe/Lisbon")
            .count(),
        1
    );
    look(&s, "1.1.1.1", MAC, "left", "/", "").await;
    look(&s, "2.2.2.2", PHONE, "left", "/@the-cat", "").await;
    assert_eq!(
        boss.get("/api/admin/live").await.1["here"]
            .as_array()
            .unwrap()
            .len(),
        4,
        "one had moved on already"
    );

    // What was spent on drawing stays in the sum when someone goes, and so do the visits, without a name.
    let draw = json!({ "prompt": "A cat by the lamp" });
    assert_eq!(cat.post("/ai/v1/images", draw.clone()).await.0, 200);
    cat.http
        .post(format!("{}/trouble/1", t.standins))
        .send()
        .await
        .unwrap();
    assert_eq!(cat.post("/ai/v1/images", draw).await.0, 502);
    let pay = cat
        .post(
            "/api/billing/checkout",
            json!({ "plan": "inks", "every": "year" }),
        )
        .await
        .1["url"]
        .as_str()
        .unwrap()
        .replace("localhost", "127.0.0.1");
    cat.http.post(&pay).send().await.unwrap();
    let v = boss.get("/api/admin/overview?days=1").await.1;
    assert_eq!(
        (
            &v["money"]["people"],
            &v["money"]["month"],
            &v["ai"]["artists"][0]["handle"],
            &v["ai"]["models"][0]["free"],
            &v["ai"]["trouble"][0]["n"]
        ),
        (
            &json!(1),
            &json!(10.0),
            &json!("the-cat"),
            &json!(1),
            &json!(1)
        )
    );
    assert_eq!(cat.delete("/api/me").await.0, 200);
    let v = boss.get("/api/admin/overview?days=90").await.1;
    assert_eq!(
        (
            v["metrics"]["cost"]["now"].as_f64(),
            v["metrics"]["views"]["now"].as_f64(),
            &v["ai"]["artists"][0]["handle"],
            &v["money"]["people"]
        ),
        (Some(0.039), Some(6.0), &Value::Null, &json!(0))
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn a_mac_connects_and_publishes() {
    let t = town().await;
    let cat = t.member("the-cat").await;

    // The Mac asks, the browser says yes.
    let mut mac = t.stranger();
    let (_, p) = mac
        .post("/api/device", json!({ "name": "The Cat’s Mac" }))
        .await;
    let (short, long) = (p["user_code"].as_str().unwrap(), p["device_code"].clone());
    assert!(p["url"].as_str().unwrap().ends_with(short));
    assert_eq!(
        mac.post("/api/device/token", json!({ "device_code": long }))
            .await
            .1["waiting"],
        true
    );
    assert_eq!(
        cat.get(&format!("/api/device/{}", short.to_lowercase()))
            .await
            .1["name"],
        "The Cat’s Mac"
    );
    assert_eq!(
        t.stranger()
            .post(&format!("/api/device/{short}/approve"), json!({}))
            .await
            .0,
        401
    );
    assert_eq!(
        cat.post(&format!("/api/device/{short}/approve"), json!({}))
            .await
            .0,
        200
    );
    let (_, got) = mac
        .post("/api/device/token", json!({ "device_code": long }))
        .await;
    mac.token = got["token"].as_str().map(str::to_owned);
    assert_eq!(
        mac.post("/api/device/token", json!({ "device_code": long }))
            .await
            .0,
        410,
        "once"
    );
    assert_eq!(mac.get("/api/me").await.1["profile"]["handle"], "the-cat");

    // A first edition, then a second with one page changed: only that page travels.
    let (one, two, three) = (picture(10), picture(20), picture(30));
    let b = mac
        .publish(None, "The Keeper", &[one.clone(), two.clone()], "public")
        .await;
    assert_eq!(
        (b["new"].clone(), b["edition"].clone()),
        (true.into(), 1.into())
    );
    assert!(b["url"].as_str().unwrap().ends_with("/@the-cat/the-keeper"));
    let (_, e) = mac.post("/api/editions", json!({ "book": b["id"], "title": "The Keeper", "pages": [{ "w": 1, "h": 1, "image": hash(&one) }, { "w": 1, "h": 1, "image": hash(&three) }] })).await;
    assert_eq!(e["missing"], json!([hash(&three)]));
    let early = mac
        .post(
            &format!("/api/editions/{}/publish", e["id"].as_str().unwrap()),
            json!({}),
        )
        .await;
    assert_eq!(
        (early.0.as_u16(), early.1["error"]["code"].clone()),
        (409, "incomplete".into())
    );
    let bad = mac
        .send(
            mac.ask(Method::PUT, &format!("/api/files/{}", hash(&three)))
                .body(one.clone()),
        )
        .await;
    assert_eq!(bad.1["error"]["code"], "damaged");

    let page = t
        .stranger()
        .get("/api/public/books/the-cat/the-keeper")
        .await
        .1;
    assert_eq!(
        page["book"]["pages"].as_array().unwrap().len(),
        2,
        "readers still have the first edition"
    );
    let picture_id = page["book"]["pages"][1]["image"]
        .as_str()
        .unwrap()
        .to_owned();
    for size in ["s", "m", "l"] {
        let r = reqwest::get(format!("{}/files/{picture_id}/{size}.webp", t.base))
            .await
            .unwrap();
        assert_eq!(
            (
                r.status().as_u16(),
                r.headers()["content-type"].to_str().unwrap()
            ),
            (200, "image/webp")
        );
    }
    for bad in [
        "/files/..%2F..%2Fetc%2Fpasswd/s.webp",
        "/files/aaaaaaaaaaaaaaaaaaaaaa/s.webp",
        "/files/%2e%2e%2f%2e%2e%2f%2e%2e%2fetcetc/s.webp",
    ] {
        assert_eq!(
            reqwest::get(format!("{}{bad}", t.base))
                .await
                .unwrap()
                .status(),
            404,
            "{bad}"
        );
    }

    // A title changed on the web stays until the Mac’s own title changes.
    cat.patch(
        &format!("/rest/books?id=eq.{}", b["id"].as_str().unwrap()),
        json!({ "title": "Web title" }),
    )
    .await;
    let again = mac
        .publish(
            Some(&b["id"]),
            "The Keeper",
            &[one.clone(), three.clone()],
            "private",
        )
        .await;
    assert_eq!(
        (
            again["edition"].clone(),
            again["new"].clone(),
            again["visibility"].clone()
        ),
        (2.into(), false.into(), "public".into()),
        "publishing again doesn’t hide it"
    );
    assert_eq!(
        t.stranger()
            .get("/api/public/books/the-cat/the-keeper")
            .await
            .1["book"]["title"],
        "Web title"
    );
    mac.publish(
        Some(&b["id"]),
        "The Keeper Returns",
        std::slice::from_ref(&one),
        "public",
    )
    .await;
    assert_eq!(
        t.stranger()
            .get("/api/public/books/the-cat/the-keeper")
            .await
            .1["book"]["title"],
        "The Keeper Returns"
    );

    // Same title, another address. A deleted book comes back as a new one.
    let c = mac
        .publish(None, "The Keeper", std::slice::from_ref(&one), "public")
        .await;
    assert!(c["url"].as_str().unwrap().ends_with("/the-keeper-2"), "{c}");
    assert_eq!(
        cat.delete(&format!("/api/books/{}", c["id"].as_str().unwrap()))
            .await
            .0,
        200
    );
    assert_eq!(
        mac.publish(
            Some(&c["id"]),
            "The Keeper",
            std::slice::from_ref(&one),
            "public"
        )
        .await["new"],
        true
    );

    // Pictures nothing uses are removed after a day.
    t.sql("update private.files set created_at = now() - interval '2 days'")
        .await;
    mac.publish(
        Some(&b["id"]),
        "The Keeper Returns",
        std::slice::from_ref(&one),
        "public",
    )
    .await;
    assert_eq!(
        reqwest::get(format!("{}/files/{picture_id}/s.webp", t.base))
            .await
            .unwrap()
            .status(),
        404
    );

    // Disconnecting a Mac on the web stops it at once.
    let macs = cat.get("/rest/devices?kind=eq.mac").await.1;
    cat.delete(&format!(
        "/api/sessions/{}",
        macs[0]["id"].as_str().unwrap()
    ))
    .await;
    assert_eq!(mac.get("/api/me").await.0, 401);
}

/// Everything about pictures that has to be the same on a disk and in a bucket.
async fn pictures_stay_with_their_readers(t: &Town, kept: &dyn Fn(&str) -> bool) {
    let (cat, rat, world) = (
        t.member("the-cat").await,
        t.member("a-rat").await,
        t.stranger(),
    );
    let look = async |p: &Person<'_>, at: &str| {
        let r = p.ask(Method::GET, at).send().await.unwrap();
        let (s, h) = (r.status().as_u16(), r.headers().clone());
        let b = r.bytes().await.unwrap();
        assert!(
            s != 200 || (h["content-type"] == "image/webp" && image::load_from_memory(&b).is_ok()),
            "{at}"
        );
        (s, h)
    };
    let book = async |shade: u8, title: &str, how: &str| {
        let b = cat.publish(None, title, &[picture(shade)], how).await;
        let id = b["id"].as_str().unwrap().to_owned();
        let row = cat
            .get(&format!("/rest/books?id=eq.{id}&select=pages,key"))
            .await
            .1;
        (
            id,
            row[0]["pages"][0]["image"].as_str().unwrap().to_owned(),
            row[0]["key"].as_str().unwrap().to_owned(),
        )
    };
    let (open, open_pic, _) = book(1, "Open", "public").await;
    let (_, link_pic, link_key) = book(2, "For friends", "link").await;
    let (shut, shut_pic, shut_key) = book(3, "Secret", "private").await;
    let at = |id: &str, k: &str| format!("/files/{id}/m.webp{k}");

    // Public: anybody, but no cache on the way may keep it.
    let (s, h) = look(&world, &at(&open_pic, "")).await;
    assert_eq!(
        (s, &h["cache-control"], &h["cross-origin-resource-policy"]),
        (
            200,
            &"private, max-age=3600".parse().unwrap(),
            &"cross-origin".parse().unwrap()
        )
    );
    let tag = h["etag"].clone();
    let again = async |id: &str, p: &Person<'_>| {
        p.ask(Method::GET, &at(id, ""))
            .header("If-None-Match", &tag)
            .send()
            .await
            .unwrap()
            .status()
            .as_u16()
    };
    assert_eq!(again(&open_pic, &world).await, 304);

    // By link: with the key of that book, or as its owner.
    for (k, want) in [
        (String::new(), 404),
        (format!("?k={link_key}"), 200),
        (format!("?k={link_key}0"), 404),
        ("?k=".into(), 404),
        (format!("?k={shut_key}"), 404),
    ] {
        assert_eq!(look(&world, &at(&link_pic, &k)).await.0, want, "{k}");
    }
    assert_eq!(
        (
            look(&cat, &at(&link_pic, "")).await.0,
            look(&rat, &at(&link_pic, "")).await.0
        ),
        (200, 404)
    );

    // Private: the owner. The key doesn’t help, and neither do other people’s sessions.
    let (s, h) = look(&cat, &at(&shut_pic, "")).await;
    assert_eq!(
        (s, &h["cache-control"], &h["cross-origin-resource-policy"]),
        (
            200,
            &"private, no-cache".parse().unwrap(),
            &"same-origin".parse().unwrap()
        )
    );
    for (p, k) in [
        (&world, String::new()),
        (&world, format!("?k={shut_key}")),
        (&rat, String::new()),
    ] {
        let r = p.ask(Method::GET, &at(&shut_pic, &k)).send().await.unwrap();
        assert_eq!(r.headers()["cache-control"], "no-store");
        assert_eq!(
            (r.status().as_u16(), r.json::<Value>().await.unwrap()),
            (
                404,
                world.get("/files/aaaaaaaaaaaaaaaaaaaaaa/m.webp").await.1
            ),
            "like one that doesn’t exist"
        );
    }

    // Naming somebody else’s picture opens nothing.
    let b = rat.publish(None, "Loot", &[picture(9)], "public").await;
    assert_eq!(
        rat.patch(
            &format!("/rest/books?id=eq.{}", b["id"].as_str().unwrap()),
            json!({ "look": { "sticker": shut_pic } })
        )
        .await
        .0,
        200
    );
    assert_eq!(
        rat.patch(
            "/rest/sites?owner=not.is.null",
            json!({ "draft": { "header": { "picture": shut_pic } } })
        )
        .await
        .0,
        200
    );
    rat.post("/rest/rpc/publish_site", json!({})).await;
    assert_eq!(
        (
            look(&world, &at(&shut_pic, "")).await.0,
            look(&rat, &at(&shut_pic, "")).await.0
        ),
        (404, 404)
    );

    // Hiding a book hides its pictures at once, also from those who have them already.
    cat.open_to(&open, "private").await;
    assert_eq!(
        (
            look(&world, &at(&open_pic, "")).await.0,
            again(&open_pic, &world).await,
            again(&open_pic, &cat).await
        ),
        (404, 404, 304)
    );
    cat.open_to(&shut, "public").await;
    assert_eq!(look(&world, &at(&shut_pic, "")).await.0, 200);

    // A picture for a page: seen once the page shows it, and only while the page is open.
    let r = cat
        .send(cat.ask(Method::POST, "/api/files").body(picture(5)))
        .await
        .1;
    let face = r["id"].as_str().unwrap().to_owned();
    cat.patch(
        "/rest/sites?owner=not.is.null",
        json!({ "draft": { "header": { "picture": face } } }),
    )
    .await;
    assert_eq!(
        (
            look(&world, &at(&face, "")).await.0,
            look(&cat, &at(&face, "")).await.0
        ),
        (404, 200),
        "still a draft"
    );
    cat.post("/rest/rpc/publish_site", json!({})).await;
    assert_eq!(look(&world, &at(&face, "")).await.0, 200);
    cat.patch("/rest/sites?owner=not.is.null", json!({ "open": false }))
        .await;
    assert_eq!(look(&world, &at(&face, "")).await.0, 404);

    // Deleted means deleted, one by one and with the whole account.
    let shelf = [&open_pic, &link_pic, &shut_pic, &face];
    assert!(shelf.iter().all(|id| kept(id)));
    t.sql("update private.files set created_at = now() - interval '2 days'")
        .await;
    cat.delete(&format!("/api/books/{shut}")).await;
    assert_eq!(look(&cat, &at(&shut_pic, "")).await.0, 404);
    files::clear_out(&t.app).await.unwrap();
    assert!(!kept(&shut_pic) && kept(&open_pic) && kept(&link_pic) && kept(&face));
    assert_eq!(cat.delete("/api/me").await.0, 200);
    files::clear_out(&t.app).await.unwrap();
    assert!(!shelf.iter().any(|id| kept(id)));
}

#[tokio::test(flavor = "multi_thread")]
async fn pictures_on_this_disk() {
    let t = town().await;
    pictures_stay_with_their_readers(&t, &|id| {
        t.folder
            .join("data/files")
            .join(&id[..2])
            .join(id)
            .join("l.webp")
            .exists()
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn pictures_in_a_bucket() {
    let far = std::env::temp_dir().join(format!("suddenly-bucket-{:x}", rand::random::<u64>()));
    let r2 = bucket(&far).await;
    let t = town_with(Some(r2.clone())).await;
    t.app.store.check().await.unwrap();
    pictures_stay_with_their_readers(&t, &|id| {
        far.join("comics/files")
            .join(&id[..2])
            .join(id)
            .join("l.webp")
            .exists()
    })
    .await;
    assert!(!t.folder.join("data/files").exists(), "nothing stays here");
    assert!(
        !far.join("comics/check")
            .read_dir()
            .is_ok_and(|mut d| d.next().is_some()),
        "it cleans up after itself"
    );

    // Wrong settings are noticed when the server starts.
    let wrong = |r2| {
        App::new(Config {
            r2: Some(r2),
            ..t.app.config.clone()
        })
    };
    let e = wrong(R2 {
        secret: "guessed".into(),
        ..r2.clone()
    })
    .await
    .unwrap()
    .store
    .check()
    .await
    .unwrap_err();
    assert!(e.to_string().contains("refuses the key"), "{e:?}");
    // Being away is not a reason to stop.
    wrong(R2 {
        endpoint: format!("http://127.0.0.1:{}", port()),
        ..r2
    })
    .await
    .unwrap()
    .store
    .check()
    .await
    .unwrap();
    let _ = std::fs::remove_dir_all(far);
}

#[tokio::test(flavor = "multi_thread")]
async fn moving_to_a_bucket() {
    let far = std::env::temp_dir().join(format!("suddenly-bucket-{:x}", rand::random::<u64>()));
    let r2 = bucket(&far).await;
    let t = town().await;
    let cat = t.member("the-cat").await;
    cat.publish(None, "Old", &[picture(1), picture(2)], "public")
        .await;
    let ids: Vec<String> = cat.get("/rest/books?select=pages").await.1[0]["pages"]
        .as_array()
        .unwrap()
        .iter()
        .map(|p| p["image"].as_str().unwrap().to_owned())
        .collect();
    let here = |id: &str, folder: &str| {
        t.folder
            .join("data")
            .join(folder)
            .join(&id[..2])
            .join(id)
            .join("m.webp")
    };
    let there = |id: &str| {
        far.join("comics/files")
            .join(&id[..2])
            .join(id)
            .join("m.webp")
    };
    let before: Vec<_> = ids
        .iter()
        .map(|id| std::fs::read(here(id, "files")).unwrap())
        .collect();

    // One is there already, as if the last try had been cut short.
    std::fs::create_dir_all(there(&ids[0]).parent().unwrap()).unwrap();
    std::fs::write(there(&ids[0]), &before[0]).unwrap();
    let config = Config {
        r2: Some(r2),
        ..t.app.config.clone()
    };
    let app = App::new(config).await.unwrap();
    files::move_in(&app).await.unwrap();
    for (id, was) in ids.iter().zip(&before) {
        assert_eq!(&std::fs::read(there(id)).unwrap(), was);
        assert_eq!(files::read(&app, id, "m").await.unwrap(), was);
        assert!(here(id, "files-moved").exists() && !here(id, "files").exists());
    }
    files::move_in(&app).await.unwrap();
    assert!(
        files::move_in(&t.app)
            .await
            .unwrap_err()
            .to_string()
            .contains("settings are gone"),
        "and not back by accident"
    );

    // What is deleted now goes from the old folder too.
    cat.delete("/api/me").await;
    files::clear_out(&app).await.unwrap();
    assert!(
        !ids.iter()
            .any(|id| there(id).exists() || here(id, "files-moved").exists())
    );
    let _ = std::fs::remove_dir_all(far);
}

#[tokio::test(flavor = "multi_thread")]
async fn what_the_world_sees() {
    let t = town().await;

    // Who is behind it all.
    let page = async |path: &str| {
        let r = reqwest::get(format!("{}{path}", t.base)).await.unwrap();
        (
            r.status().as_u16(),
            r.url().path().to_owned(),
            r.text().await.unwrap(),
        )
    };
    let terms = "<html>Terms of Ink &amp; Sons, 1 Sea Wall</html>".to_owned();
    assert_eq!(page("/terms").await, (200, "/terms".into(), terms.clone()));
    assert_eq!(page("/terms.html").await, (200, "/terms".into(), terms));
    assert_eq!(page("/privacy.html").await.0, 404, "not written");
    for at in ["blog", "blog/a-guide"] {
        let (path, shown) = (
            format!("/{at}/"),
            format!("<html>{at}<p data-legal>Terms</p></html>"),
        );
        assert_eq!(page(&path).await, (200, path, shown));
    }
    // Codes nobody used don’t keep an address.
    t.sql("insert into private.codes (email, code_hash, expires_at) values ('gone@example.com', '', now() - interval '1 minute'), ('here@example.com', '', now() + interval '1 minute')").await;
    auth::forget_old(&t.app).await.unwrap();
    let left: Vec<(String,)> = sqlx::query_as(
        "select email from private.codes where email in ('gone@example.com', 'here@example.com')",
    )
    .fetch_all(&t.app.db)
    .await
    .unwrap();
    assert_eq!(left, [("here@example.com".to_owned(),)]);

    // Films come whole or in parts, also for those who ask for everything compressed, as Cloudflare does.
    std::fs::create_dir_all(t.folder.join("web/art")).unwrap();
    std::fs::write(t.folder.join("web/art/film.mp4"), [7u8; 5000]).unwrap();
    std::fs::write(
        t.folder.join("web/art/words.css"),
        "a { color: red }\n".repeat(300),
    )
    .unwrap();
    let ask = |file: &str| {
        Client::new()
            .get(format!("{}/app/art/{file}", t.base))
            .header("accept-encoding", "gzip, br")
    };
    let whole = ask("film.mp4").send().await.unwrap();
    assert_eq!(
        (
            whole.headers().get("content-encoding"),
            &whole.headers()["content-length"],
            &whole.headers()["accept-ranges"]
        ),
        (None, &"5000".parse().unwrap(), &"bytes".parse().unwrap())
    );
    let part = ask("film.mp4")
        .header("range", "bytes=0-99")
        .send()
        .await
        .unwrap();
    assert_eq!(
        (part.status().as_u16(), part.bytes().await.unwrap().len()),
        (206, 100)
    );
    assert!(
        ask("words.css")
            .send()
            .await
            .unwrap()
            .headers()
            .contains_key("content-encoding")
    );
    let cat = t.member("the-cat").await;
    let world = t.stranger();
    cat.publish(None, "Open", &[picture(1)], "public").await;
    let link = cat
        .publish(None, "For friends", &[picture(2)], "link")
        .await;
    let shut = cat.publish(None, "Secret", &[picture(3)], "private").await;
    let nasty = "</script><script>alert(1)</script>";
    cat.publish(None, nasty, &[picture(4)], "private").await;
    t.sql("update api.books set visibility = 'public' where title like '%script%'")
        .await; // one more than the free plan has room for

    // Only public books are listed. The others need the key, or to be the owner.
    let titles = |v: &Value| {
        v["books"]
            .as_array()
            .unwrap()
            .iter()
            .map(|b| b["title"].as_str().unwrap().to_owned())
            .collect::<Vec<_>>()
    };
    let page = world.get("/api/public/pages/the-cat").await.1;
    assert_eq!(titles(&page), [nasty, "Open"], "newest first");
    assert_eq!(
        (page["mine"].clone(), page["credit"].clone()),
        (false.into(), true.into())
    );
    let path = link["url"]
        .as_str()
        .unwrap()
        .strip_prefix(&t.base)
        .unwrap()
        .replace("/@", "/api/public/books/");
    assert_eq!(world.get(&path).await.0, 200);
    assert_eq!(world.get(path.split('?').next().unwrap()).await.0, 404);
    assert_eq!(world.get(&format!("{}0", path)).await.0, 404);
    let hidden = shut["url"]
        .as_str()
        .unwrap()
        .strip_prefix(&t.base)
        .unwrap()
        .replace("/@", "/api/public/books/");
    assert_eq!(world.get(&hidden).await.0, 404);
    assert_eq!(cat.get(&hidden).await.0, 200);

    // A draft is only for its owner, until it is published.
    assert_eq!(cat.patch("/rest/sites?owner=not.is.null", json!({ "draft": { "header": { "title": "Cat & Co" }, "colors": { "back": "#1c2b5e" } } })).await.0, 200);
    assert_eq!(
        world.get("/api/public/pages/the-cat?draft=1").await.1["site"],
        json!({})
    );
    assert_eq!(
        cat.get("/api/public/pages/the-cat?draft=1").await.1["site"]["header"]["title"],
        "Cat & Co"
    );
    assert_eq!(cat.post("/rest/rpc/publish_site", json!({})).await.0, 204);
    assert_eq!(
        world.get("/api/public/pages/the-cat").await.1["site"]["header"]["title"],
        "Cat & Co"
    );

    // As HTML: nothing a title says can break out.
    let html = |v: Value| v.as_str().unwrap().to_owned();
    let h = html(world.get("/@the-cat").await.1);
    assert!(h.contains("<title>Cat &amp; Co by THE-CAT</title>"), "{h}");
    assert!(!h.contains("<script>alert"), "{h}");
    assert_eq!(h.matches("</script>").count(), 1, "only our own");
    let r = world.ask(Method::GET, "/@the-cat").send().await.unwrap();
    assert!(
        r.headers()["content-security-policy"]
            .to_str()
            .unwrap()
            .contains("script-src 'self'; ")
            && r.headers()["content-security-policy"]
                .to_str()
                .unwrap()
                .contains("frame-ancestors 'self'")
    );
    let r = world
        .ask(Method::GET, "/@the-cat/open/embed")
        .send()
        .await
        .unwrap();
    assert!(
        r.headers()["content-security-policy"]
            .to_str()
            .unwrap()
            .contains("frame-ancestors *")
    );
    let book = html(world.get("/@the-cat/open").await.1);
    assert!(
        book.contains("WARN a &lt;cat&gt;!") && book.contains("/@the-cat/open/card.png"),
        "{book}"
    );
    let (s, lost) = world.get("/@nobody").await;
    assert!(s == 404 && html(lost).contains("Nothing here"));
    assert!(html(world.get("/@the-cat/feed.xml").await.1).contains("<title>Open</title>"));
    for card in ["/@the-cat/card.png", "/@the-cat/open/card.png"] {
        let r = world.ask(Method::GET, card).send().await.unwrap();
        assert_eq!(r.status(), 200);
        let p = image::load_from_memory(&r.bytes().await.unwrap()).unwrap();
        assert_eq!((p.width(), p.height()), (1200, 630));
    }

    // Readers count once, and the owner doesn’t.
    let visit =
        |finished: bool| json!({ "handle": "the-cat", "slug": "open", "finished": finished });
    for _ in 0..3 {
        world.post("/api/public/visit", visit(false)).await;
    }
    world.post("/api/public/visit", visit(true)).await;
    cat.post("/api/public/visit", visit(false)).await;
    world
        .send(
            world
                .ask(Method::POST, "/api/public/visit")
                .header("X-Forwarded-For", "9.9.9.9")
                .json(&visit(false)),
        )
        .await;
    assert_eq!(
        world
            .post(
                "/api/public/visit",
                json!({ "handle": "the-cat", "slug": "secretly-guessing" })
            )
            .await
            .0,
        404
    );
    assert_eq!(
        cat.get("/rest/numbers?select=readers,finished&book=not.is.null")
            .await
            .1,
        json!([{ "readers": 2, "finished": 1 }])
    );
    assert_eq!(
        world
            .post(
                "/api/public/report",
                json!({ "address": "/@the-cat", "reason": "other" })
            )
            .await
            .0,
        204
    );

    // Books in the order their owner wants.
    let ids: Vec<String> = cat
        .get("/rest/books?select=id&order=title")
        .await
        .1
        .as_array()
        .unwrap()
        .iter()
        .map(|b| b["id"].as_str().unwrap().to_owned())
        .collect();
    assert_eq!(
        cat.post("/rest/rpc/arrange", json!({ "books": ids }))
            .await
            .0,
        204
    );
    let now: Vec<Value> = cat
        .get("/rest/books?select=id&order=position")
        .await
        .1
        .as_array()
        .unwrap()
        .iter()
        .map(|b| b["id"].clone())
        .collect();
    assert_eq!(json!(now), json!(ids));

    // A page taken down is gone for everyone else. A comic with its own address still works.
    cat.patch("/rest/sites?owner=not.is.null", json!({ "open": false }))
        .await;
    assert_eq!(world.get("/api/public/pages/the-cat").await.0, 404);
    assert_eq!(cat.get("/api/public/pages/the-cat").await.0, 200);
    assert_eq!(world.get("/api/public/books/the-cat/open").await.0, 200);
}

#[tokio::test(flavor = "multi_thread")]
async fn drawing_and_paying() {
    let t = town().await;
    let cat = t.member("the-cat").await;
    let draw = json!({ "model": "someone/expensive", "prompt": "A cat by the lamp", "aspect_ratio": "4:3", "n": 9 });
    let used = async || {
        cat.get("/api/me").await.1["allowance"]["pictures_used"]
            .as_i64()
            .unwrap()
    };

    assert_eq!(
        t.stranger().post("/ai/v1/images", draw.clone()).await.0,
        401
    );
    let (s, v) = cat.post("/ai/v1/images", draw.clone()).await;
    assert_eq!(s, 200, "{v}");
    assert_eq!(
        v["model"], "google/gemini-nano-banana-2.1",
        "our model, whatever was asked for"
    );
    assert_eq!(used().await, 1);

    // What fails isn’t paid for.
    assert_eq!(
        cat.post("/ai/v1/images", json!({ "prompt": "refuse this" }))
            .await
            .0,
        422
    );
    cat.http
        .post(format!("{}/trouble/1", t.standins))
        .send()
        .await
        .unwrap();
    assert_eq!(cat.post("/ai/v1/images", draw.clone()).await.0, 502);
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(used().await, 1);

    // The free ones run out, and two requests at once can’t share the last.
    for _ in 0..4 {
        assert_eq!(cat.post("/ai/v1/images", draw.clone()).await.0, 200);
    }
    let (a, b) = tokio::join!(
        cat.post("/ai/v1/images", draw.clone()),
        cat.post("/ai/v1/images", draw.clone())
    );
    let mut both = [a.0.as_u16(), b.0.as_u16()];
    both.sort();
    assert_eq!(both, [200, 402]);
    let script = json!({ "messages": [{ "role": "user", "content": "Write a comic of 2 pages, with about 4 panels on each page." }] });
    let (s, v) = cat.post("/ai/v1/chat/completions", script.clone()).await;
    let comic: Value =
        serde_json::from_str(v["choices"][0]["message"]["content"].as_str().unwrap()).unwrap();
    assert_eq!(
        (s.as_u16(), comic["pages"].as_array().unwrap().len()),
        (200, 2)
    );

    // Paying.
    assert_eq!(
        cat.post(
            "/api/billing/checkout",
            json!({ "plan": "pencils", "every": "month" })
        )
        .await
        .0,
        400
    );
    let buy = async |every: &str| {
        cat.post(
            "/api/billing/checkout",
            json!({ "plan": "inks", "every": every }),
        )
        .await
        .1["url"]
            .as_str()
            .unwrap()
            .replace("localhost", "127.0.0.1")
    };
    let pay = buy("month").await;
    assert!(pay.contains("/pay/"), "{pay}");
    assert_eq!(cat.http.post(&pay).send().await.unwrap().status(), 303);
    let me = cat.get("/api/me").await.1;
    let a = &me["allowance"];
    assert_eq!(
        (
            a["plan"]["id"].clone(),
            a["status"].clone(),
            a["pictures_used"].clone(),
            a["plan"]["pictures"].clone()
        ),
        ("inks".into(), "active".into(), 0.into(), 150.into()),
        "{me}"
    );
    assert_eq!(cat.post("/ai/v1/images", draw.clone()).await.0, 200);
    assert_eq!(used().await, 1);
    assert_eq!(
        t.stranger().get("/api/public/pages/the-cat").await.1["credit"],
        false
    );

    // Nobody pays twice: the second time leads to their billing page.
    let portal = buy("year").await;
    assert!(portal.contains("/portal/"), "{portal}");
    let change = async |what: &str| {
        cat.http
            .post(&portal)
            .form(&[("do", what)])
            .send()
            .await
            .unwrap();
        cat.get("/api/me").await.1["allowance"].clone()
    };
    assert_eq!(change("leave").await["ending"], true);
    assert_eq!(change("stay").await["ending"], false);
    let up = change("price_suddenly_colors_year").await;
    assert_eq!(
        (up["plan"]["id"].clone(), up["every"].clone()),
        ("colors".into(), "year".into())
    );
    let late = change("fail").await;
    assert_eq!(
        (late["status"].clone(), late["plan"]["id"].clone()),
        ("past_due".into(), "pencils".into())
    );
    let (s, v) = cat.post("/ai/v1/images", draw.clone()).await;
    assert!(
        s == 402
            && v["error"]["message"]
                .as_str()
                .unwrap()
                .contains("Update your card"),
        "{v}"
    );
    assert_eq!(change("mend").await["plan"]["id"], "colors");
    // The price goes up for new people. Those who pay the old one can still leave.
    let dearer = [
        ("product", "suddenly_colors"),
        ("currency", "usd"),
        ("unit_amount", "99900"),
        ("recurring[interval]", "year"),
        ("lookup_key", "suddenly_colors_year"),
        ("transfer_lookup_key", "true"),
    ];
    p_ok(
        cat.http
            .post(format!("{}/v1/prices", t.standins))
            .bearer_auth("k")
            .form(&dearer),
    )
    .await;
    assert_eq!(change("leave").await["ending"], true);
    assert_eq!(change("stay").await["ending"], false);
    assert_eq!(change("dispute").await["frozen"], true);
    let (s, v) = cat.post("/ai/v1/images", draw.clone()).await;
    assert!(
        s == 402 && v["error"]["message"].as_str().unwrap().contains("disputed"),
        "{v}"
    );

    // Taking a plan back in the first two weeks.
    let dog = t.member("the-dog").await;
    let withdraw = async |name: &str| {
        dog.post("/api/billing/withdraw", json!({ "name": name }))
            .await
    };
    let buy_again = async || {
        let v = dog
            .post(
                "/api/billing/checkout",
                json!({ "plan": "inks", "every": "month" }),
            )
            .await
            .1;
        let pay = v["url"].as_str().unwrap().replace("localhost", "127.0.0.1");
        assert_eq!(dog.http.post(&pay).send().await.unwrap().status(), 303);
        dog.get("/api/me").await.1["allowance"].clone()
    };
    assert_eq!(withdraw("Dog").await.0, 409, "nothing bought yet");
    let a = buy_again().await;
    assert!(a["plan"]["id"] == "inks" && a["undo"].is_string(), "{a}");
    assert_eq!(withdraw(" ").await.0, 400);
    let (s, v) = withdraw("Dog").await;
    assert_eq!(
        (s.as_u16(), &v["email"]),
        (200, &json!("the-dog@example.com"))
    );
    let a = dog.get("/api/me").await.1["allowance"].clone();
    assert!(a["plan"]["id"] == "pencils" && a["undo"].is_null(), "{a}");
    assert_eq!(withdraw("Dog").await.0, 409, "once is enough");
    assert!(buy_again().await["undo"].is_string());
    t.sql("update private.subscriptions set bought_at = now() - interval '14 days' where user_id = (select id from api.profiles where handle = 'the-dog')").await;
    assert_eq!(withdraw("Dog").await.0, 409, "too late");
    let a = dog.get("/api/me").await.1["allowance"].clone();
    assert!(a["plan"]["id"] == "inks" && a["undo"].is_null(), "{a}");

    // What someone has said counts, also when Stripe has lost track.
    t.sql("update private.subscriptions set bought_at = now(), subscription = 'sub_lost' where user_id = (select id from api.profiles where handle = 'the-dog')").await;
    assert_eq!(withdraw("Dog").await.0, 200);
    let a = dog.get("/api/me").await.1["allowance"].clone();
    assert!(a["plan"]["id"] == "inks" && a["undo"].is_null(), "{a}");
    let (said,): (i64,) = sqlx::query_as("select count(*) from private.withdrawals")
        .fetch_one(&t.app.db)
        .await
        .unwrap();
    assert_eq!(said, 2);

    // Only Stripe can say someone has paid.
    let body = json!({ "id": "evt_1", "type": "customer.subscription.updated", "data": { "object": { "id": "sub_none" } } }).to_string();
    let knock = async |signature: String| {
        cat.http
            .post(format!("{}/api/stripe/webhook", t.base))
            .header("Stripe-Signature", signature)
            .body(body.clone())
            .send()
            .await
            .unwrap()
            .status()
            .as_u16()
    };
    let now = time::OffsetDateTime::now_utc().unix_timestamp();
    assert_eq!(
        knock(signature("whsec_guess", body.as_bytes(), now)).await,
        400
    );
    assert_eq!(knock(String::new()).await, 400);
    assert_eq!(
        knock(signature(SECRET, body.as_bytes(), now)).await,
        502,
        "one we can’t look up is tried again later"
    );

    // Closing the account ends the subscription and takes everything with it.
    cat.publish(None, "Last", &[picture(9)], "public").await;
    let pictures = t.folder.join("data/files");
    let count = || {
        std::fs::read_dir(&pictures)
            .unwrap()
            .flat_map(|d| std::fs::read_dir(d.unwrap().path()).unwrap())
            .count()
    };
    assert_eq!(count(), 1);
    assert_eq!(cat.delete("/api/me").await.0, 200);
    files::clear_out(&t.app).await.unwrap();
    assert_eq!(count(), 0);
    assert_eq!(cat.get("/api/me").await.0, 401);
    assert_eq!(t.stranger().get("/api/public/pages/the-cat").await.0, 404);
    let left = cat
        .http
        .get(&portal)
        .send()
        .await
        .unwrap()
        .text()
        .await
        .unwrap();
    assert!(left.contains("No subscription"), "{left}");
}
