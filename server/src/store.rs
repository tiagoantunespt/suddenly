//! Where pictures are kept: a private bucket at Cloudflare R2, or a folder on this computer.
//! Nobody reaches either except through this server, which checks who is asking first (see files.rs).

use std::{sync::Arc, time::Duration};

use anyhow::Context;
use bytes::Bytes;
use object_store::{
    ClientOptions, Error, GetResult, ObjectStore, ObjectStoreExt, RetryConfig,
    aws::AmazonS3Builder, local::LocalFileSystem, path::Path,
};

use crate::config::{Config, R2};

pub struct Store {
    place: Arc<dyn ObjectStore>,
    /// The bucket's name, if it is one.
    pub bucket: Option<String>,
}

fn at(id: &str, size: &str) -> Path {
    Path::from(format!("files/{}/{id}/{size}.webp", &id[..2]))
}

fn bucket(r: &R2) -> anyhow::Result<impl ObjectStore> {
    // Somebody is waiting for the picture, so it's better to give up early than to go on trying for minutes.
    let patience = RetryConfig {
        max_retries: 3,
        retry_timeout: Duration::from_secs(15),
        ..Default::default()
    };
    let client = ClientOptions::new()
        .with_allow_http(r.endpoint.starts_with("http://"))
        .with_connect_timeout(Duration::from_secs(5))
        .with_timeout(Duration::from_secs(60))
        .with_default_content_type("image/webp");
    Ok(AmazonS3Builder::new()
        .with_endpoint(&r.endpoint)
        .with_region("auto")
        .with_bucket_name(&r.bucket)
        .with_access_key_id(&r.key_id)
        .with_secret_access_key(&r.secret)
        .with_client_options(client)
        .with_retry(patience)
        // Deleting one at a time costs nothing at R2.
        .with_disable_bulk_delete(true)
        .build()?)
}

impl Store {
    pub fn new(config: &Config) -> anyhow::Result<Store> {
        if let Some(r) = &config.r2 {
            return Ok(Store {
                place: Arc::new(bucket(r).context("The R2_… settings don’t make sense")?),
                bucket: Some(r.bucket.clone()),
            });
        }
        std::fs::create_dir_all(config.data.join("files"))?;
        Ok(Store {
            place: Arc::new(LocalFileSystem::new_with_prefix(&config.data)?),
            bucket: None,
        })
    }

    /// Writes, reads and deletes something, so wrong settings show up now and not when somebody publishes.
    pub async fn check(&self) -> anyhow::Result<()> {
        let Some(name) = &self.bucket else {
            return Ok(());
        };
        let (at, said) = (
            Path::from(format!("check/{:x}", rand::random::<u64>())),
            "Is anybody there?",
        );
        let tried = async {
            self.place.put(&at, said.into()).await?;
            let heard = self.place.get(&at).await?.bytes().await?;
            self.place.delete(&at).await?;
            Ok::<_, Error>(heard == said)
        };
        match tried.await {
            Ok(true) => tracing::info!("Pictures are kept in the R2 bucket {name}"),
            Ok(false) => anyhow::bail!("The R2 bucket {name} gives back something else than was put in"),
            Err(e) => match refusal(&e) {
                Some(No::Nowhere) => return Err(e).with_context(|| format!("There is no R2 bucket {name} at R2_ENDPOINT. The address of a bucket in the EU has .eu. in it")),
                Some(No::NotYou) => return Err(e).with_context(|| format!("R2 refuses the key for the bucket {name}. The key needs Object Read & Write for that bucket, and the bucket has to exist")),
                // It may only be away for a moment, and everything but pictures works without it.
                None => tracing::error!("R2 can’t be reached, so there are no pictures for now: {e}"),
            },
        }
        Ok(())
    }

    pub async fn put(&self, id: &str, size: &str, data: Bytes) -> anyhow::Result<()> {
        self.place.put(&at(id, size), data.into()).await?;
        Ok(())
    }

    /// Nothing if it isn't there.
    pub async fn get(&self, id: &str, size: &str) -> anyhow::Result<Option<GetResult>> {
        found(self.place.get(&at(id, size)).await)
    }

    /// How big it is, if it's there.
    pub async fn weigh(&self, id: &str, size: &str) -> anyhow::Result<Option<u64>> {
        Ok(found(self.place.head(&at(id, size)).await)?.map(|m| m.size))
    }

    pub async fn remove(&self, id: &str, size: &str) -> anyhow::Result<()> {
        found(self.place.delete(&at(id, size)).await)?;
        Ok(())
    }
}

/// Whether R2 said no, and wouldn't say anything else a moment later.
enum No {
    /// There is no such bucket.
    Nowhere,
    NotYou,
}

fn refusal(e: &Error) -> Option<No> {
    match e {
        Error::NotFound { .. } => Some(No::Nowhere),
        Error::PermissionDenied { .. } | Error::Unauthenticated { .. } => Some(No::NotYou),
        // A key of the wrong length, for one. The library has no kind of its own for this, only words.
        e if e.to_string().contains("status code: 400") => Some(No::NotYou),
        _ => None,
    }
}

fn found<T>(r: Result<T, Error>) -> anyhow::Result<Option<T>> {
    match r {
        Ok(v) => Ok(Some(v)),
        Err(Error::NotFound { .. }) => Ok(None),
        Err(e) => Err(e.into()),
    }
}
