-- Two schemas. `api` is what PostgREST serves, to signed-in people, about themselves only.
-- `private` is for the server alone: addresses, sessions, money.
--
-- Three roles:
--   suddenly_server  the Rust server
--   authenticator    PostgREST's login, which can do nothing until it becomes…
--   member           …someone signed in, seeing their own rows through row-level security
--
-- The roles are made by scripts/web.sh here, or by hand on a managed database (see server/README.md).

create schema private;
create schema api;
revoke all on schema public from public;

-- Who is asking, from the token PostgREST has already checked.
create function private.me() returns uuid
language sql stable
set search_path = ''
as $$ select nullif(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub', '')::uuid $$;

-- MARK: People

create table private.users (
  id uuid primary key,
  email text not null check (email = lower(email) and char_length(email) <= 254),
  created_at timestamptz not null default now()
);
create unique index users_email_idx on private.users (email);

-- A code sent by email. One at a time for each address.
create table private.codes (
  email text primary key,
  code_hash bytea not null,
  tries smallint not null default 0,
  expires_at timestamptz not null
);

create table private.sessions (
  id uuid primary key,
  user_id uuid not null references private.users on delete cascade,
  token_hash bytea not null unique,
  kind text not null check (kind in ('web', 'mac')),
  name text not null default '',
  created_at timestamptz not null default now(),
  seen_at timestamptz not null default now(),
  expires_at timestamptz not null
);
create index sessions_user_id_idx on private.sessions (user_id);

-- A Mac that has asked to be connected and is waiting for its owner to say yes in the browser.
create table private.pairings (
  user_code text primary key,
  device_hash bytea not null unique,
  name text not null,
  user_id uuid references private.users on delete cascade,
  expires_at timestamptz not null
);
create index pairings_user_id_idx on private.pairings (user_id);

create table api.profiles (
  id uuid primary key references private.users on delete cascade,
  handle text not null unique check (handle ~ '^[a-z0-9][a-z0-9-]{1,28}[a-z0-9]$' and handle !~ '--'),
  name text not null check (char_length(btrim(name)) between 1 and 60),
  created_at timestamptz not null default now()
);

-- MARK: Pictures

create table private.files (
  -- Random, because it is the whole of what protects a picture from a book that isn't public.
  id text primary key,
  owner uuid not null references private.users on delete cascade,
  hash bytea not null,
  width int not null,
  height int not null,
  bytes bigint not null,
  created_at timestamptz not null default now(),
  unique (owner, hash)
);

-- MARK: Books

create table api.books (
  id uuid primary key,
  owner uuid not null references api.profiles on delete cascade,
  slug text not null check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(slug) <= 80),
  title text not null check (char_length(btrim(title)) between 1 and 120),
  -- What it was last called on the Mac.
  source_title text not null default '',
  tagline text not null default '' check (char_length(tagline) <= 160),
  blurb text not null default '' check (char_length(blurb) <= 2000),
  credits text not null default '' check (char_length(credits) <= 300),
  visibility text not null default 'public' check (visibility in ('public', 'link', 'private')),
  -- Goes in the address of a book shared by link.
  key text not null,
  -- Cover, binding, paper, stickers: how it looks as an object.
  look jsonb not null default '{}' check (jsonb_typeof(look) = 'object' and octet_length(look::text) < 20000),
  -- What the reader needs. See `Manifest` in src/books.rs.
  pages jsonb not null check (jsonb_typeof(pages) = 'array'),
  page_count int generated always as (jsonb_array_length(pages)) stored,
  right_to_left boolean not null default false,
  position int not null default 0,
  edition int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  published_at timestamptz not null default now(),
  unique (owner, slug)
);

-- A book on its way up from a Mac. Nobody sees it until every picture has arrived.
create table private.editions (
  id uuid primary key,
  owner uuid not null references private.users on delete cascade,
  manifest jsonb not null,
  expires_at timestamptz not null
);
create index editions_owner_idx on private.editions (owner);

-- MARK: Personal pages

create table api.sites (
  owner uuid primary key references api.profiles on delete cascade,
  -- What its owner is working on, and what visitors see.
  draft jsonb not null default '{}' check (jsonb_typeof(draft) = 'object' and octet_length(draft::text) < 200000),
  live jsonb not null default '{}' check (jsonb_typeof(live) = 'object'),
  open boolean not null default true,
  updated_at timestamptz not null default now(),
  published_at timestamptz not null default now()
);

create table private.visits (
  owner uuid not null references private.users on delete cascade,
  -- The nil uuid stands for the personal page itself.
  book uuid not null,
  day date not null,
  readers int not null default 0,
  finished int not null default 0,
  primary key (owner, book, day)
);

create table private.reports (
  id uuid primary key,
  address text not null,
  reason text not null,
  words text not null,
  created_at timestamptz not null default now()
);

-- MARK: Money

create table private.subscriptions (
  user_id uuid primary key references private.users on delete cascade,
  customer text unique,
  subscription text unique,
  plan text not null default 'pencils',
  -- month or year
  every text,
  status text not null default 'none',
  starts_at timestamptz,
  ends_at timestamptz,
  -- Paid up, but not renewing.
  ending boolean not null default false,
  -- A disputed payment. No more drawing until it is settled.
  frozen boolean not null default false,
  updated_at timestamptz not null default now()
);

-- One row for each picture or script. It is held while the model works and removed if it fails.
create table private.uses (
  id uuid primary key,
  user_id uuid not null references private.users on delete cascade,
  kind text not null check (kind in ('picture', 'script')),
  state text not null check (state in ('held', 'done')),
  -- trial: one of the few that come free with an account.
  source text not null check (source in ('trial', 'plan')),
  model text not null,
  cost numeric(12, 6),
  created_at timestamptz not null default now()
);
create index uses_user_id_idx on private.uses (user_id, kind, created_at);

create table private.stripe_events (
  id text primary key,
  created_at timestamptz not null default now()
);

-- Takes one use from the allowance, or says there is none left. Locked per person, so two requests
-- at the same moment can't both have the last one.
create function private.hold(who uuid, what text, from_where text, since timestamptz, allowed int, use_id uuid, with_model text) returns boolean
language plpgsql
set search_path = ''
as $$
begin
  perform pg_advisory_xact_lock(hashtextextended(who::text, 0));
  if (select count(*) from private.uses u where u.user_id = who and u.kind = what and u.source = from_where and u.created_at >= since) >= allowed then
    return false;
  end if;
  insert into private.uses (id, user_id, kind, state, source, model) values (use_id, who, what, 'held', from_where, with_model);
  return true;
end $$;

-- MARK: What people can read about themselves

create view api.devices with (security_barrier) as
  select id, kind, name, created_at, seen_at from private.sessions
  where user_id = (select private.me()) and expires_at > now();

create view api.uses with (security_barrier) as
  select id, kind, source, model, created_at from private.uses
  where user_id = (select private.me()) and state = 'done';

create view api.numbers with (security_barrier) as
  select nullif(book, '00000000-0000-0000-0000-000000000000') as book, day, readers, finished from private.visits
  where owner = (select private.me());

-- MARK: What they can change

create function private.touch() returns trigger
language plpgsql
set search_path = ''
as $$ begin new.updated_at = now(); return new; end $$;

create trigger books_touch before update on api.books for each row execute function private.touch();
create trigger sites_touch before update on api.sites for each row execute function private.touch();

alter table api.profiles enable row level security;
alter table api.books enable row level security;
alter table api.sites enable row level security;

create policy own_profile on api.profiles to member using (id = (select private.me())) with check (id = (select private.me()));
create policy own_books on api.books to member using (owner = (select private.me())) with check (owner = (select private.me()));
create policy own_site on api.sites to member using (owner = (select private.me())) with check (owner = (select private.me()));

create policy server on api.profiles to suddenly_server using (true) with check (true);
create policy server on api.books to suddenly_server using (true) with check (true);
create policy server on api.sites to suddenly_server using (true) with check (true);

-- Shows visitors what has been drafted.
create function api.publish_site() returns void
language sql
set search_path = ''
as $$ update api.sites set live = draft, published_at = now() where owner = (select private.me()) $$;

-- Goes back to what visitors see.
create function api.discard_draft() returns void
language sql
set search_path = ''
as $$ update api.sites set draft = live where owner = (select private.me()) $$;

-- Puts books in the given order.
create function api.arrange(books uuid[]) returns void
language sql
set search_path = ''
as $$
  update api.books b set position = o.at::int
  from unnest(books) with ordinality as o (id, at)
  where b.id = o.id and b.owner = (select private.me())
$$;

-- What a book shows on its front: the picture its owner chose, or the biggest panel of the first page. Asked for as a column
-- (select=title,cover), so a shelf doesn't have to load every page of every book.
create function api.cover(b api.books) returns jsonb
language sql stable
set search_path = ''
as $$
  with page as (
    select n, b.pages -> n as p from (
      select least(greatest(case when jsonb_typeof(b.look #> '{cover,page}') = 'number' then trunc((b.look #>> '{cover,page}')::numeric) else 0 end, 0), jsonb_array_length(b.pages) - 1)::int as n
    ) x
  ), panel as (
    select i - 1 as i, v from page, jsonb_array_elements(page.p -> 'panels') with ordinality as e(v, i)
    where case when jsonb_typeof(b.look #> '{cover,panel}') = 'number' then i - 1 = (b.look #>> '{cover,panel}')::numeric else true end
    order by (v -> 'box' ->> 2)::float * (v -> 'box' ->> 3)::float desc limit 1
  )
  select jsonb_build_object('w', p -> 'w', 'h', p -> 'h', 'image', p -> 'image', 'art', coalesce(nullif(p -> 'art', 'null'), p -> 'image'), 'page', n, 'panel', (select i from panel), 'points', (select v -> 'points' from panel)) from page
$$;

-- MARK: Grants

grant usage on schema api to member, suddenly_server;
grant usage on schema private to member, suddenly_server;
revoke all on all functions in schema private, api from public;

grant execute on function private.me(), api.cover(api.books) to member, suddenly_server;
grant execute on function api.publish_site(), api.discard_draft(), api.arrange(uuid[]) to member;

grant select on api.profiles, api.books, api.sites, api.devices, api.uses, api.numbers to member;
grant update (name) on api.profiles to member;
grant update (slug, title, tagline, blurb, credits, visibility, look, position) on api.books to member;
grant update (draft, live, open, published_at) on api.sites to member;

grant select, insert, update, delete on all tables in schema api, private to suddenly_server;
grant execute on function private.hold(uuid, text, text, timestamptz, int, uuid, text) to suddenly_server;
