# Suddenly's web side: the landing page, the web app and the Rust server in one image. See compose.yaml.

FROM node:22-trixie-slim AS pages
WORKDIR /src
COPY web/package.json web/package-lock.json web/
COPY site/package.json site/package-lock.json site/
RUN --mount=type=cache,target=/root/.npm (cd web && npm ci --no-fund --no-audit) && (cd site && npm ci --no-fund --no-audit)
COPY server/plans.toml server/
COPY scripts/Info.plist scripts/
COPY web web
COPY site site
ARG SITE_URL=
# The app itself can only be built on a Mac. The page links to site/public/Suddenly.zip or, when it's kept elsewhere, to DOWNLOAD_URL.
ARG DOWNLOAD_URL=
RUN (cd web && npm run build) && (cd site && WITHOUT_DOWNLOAD=1 SITE_URL="$SITE_URL" DOWNLOAD_URL="$DOWNLOAD_URL" npm run build)

FROM rust:1.92-slim-trixie AS tools

# The libraries alone, built around an empty server. They're only built again when Cargo.toml or Cargo.lock changes.
# The empty server is cleaned away, or Cargo could take it for the real one when the real files are older.
FROM tools AS libraries
WORKDIR /src/server
COPY server/Cargo.toml server/Cargo.lock ./
RUN --mount=type=cache,target=/usr/local/cargo/registry \
  mkdir -p src/bin && touch src/lib.rs && echo 'fn main() {}' | tee src/main.rs > src/bin/standins.rs \
  && cargo build --release --locked && cargo clean --release --locked -p suddenly-server && rm -r src

FROM libraries AS rust
COPY server/plans.toml ./
COPY server/assets assets
COPY server/migrations migrations
COPY server/src src
RUN --mount=type=cache,target=/usr/local/cargo/registry \
  cargo build --release --locked && mkdir /out && cp target/release/suddenly-server target/release/standins /out/ && rm -r target

FROM postgrest/postgrest:v18.0 AS postgrest

# docker compose run --rm test
FROM postgres:18-trixie AS test
RUN apt-get update && apt-get install -y --no-install-recommends gcc libc6-dev ca-certificates && rm -rf /var/lib/apt/lists/*
COPY --from=tools /usr/local/cargo /usr/local/cargo
COPY --from=tools /usr/local/rustup /usr/local/rustup
COPY --from=postgrest /bin/postgrest /usr/local/bin/postgrest
ENV PATH=/usr/lib/postgresql/18/bin:/usr/local/cargo/bin:$PATH RUSTUP_HOME=/usr/local/rustup CARGO_HOME=/tests/cargo CARGO_TARGET_DIR=/tests/target
RUN mkdir -p /tests && chown postgres /tests
WORKDIR /src/server
COPY site/public/photos /src/site/public/photos
COPY server ./
# Postgres refuses to run as root.
USER postgres
ENTRYPOINT []
CMD ["cargo", "test", "--locked"]

FROM debian:trixie-slim AS server
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates fonts-noto-core fonts-noto-cjk && rm -rf /var/lib/apt/lists/* \
  && useradd --uid 10001 --no-create-home suddenly && install -d -o suddenly /data
WORKDIR /app
COPY --from=rust /out/ /usr/local/bin/
COPY server/plans.toml ./
COPY --chmod=755 server/docker/start.sh /usr/local/bin/start
COPY --from=pages /src/web/dist web
COPY --from=pages /src/site/dist site
ENV LISTEN=0.0.0.0:5400 WEB=/app/web SITE=/app/site DATA=/data
USER suddenly
VOLUME /data
EXPOSE 5400
ENTRYPOINT ["start"]
