-- What the admin page counts.

-- Somebody looked at something, or downloaded the app. Nothing here says who: `visitor` is a hash made with a secret
-- that changes every day and only ever lives in the server's memory, so nobody can be found again or followed from one
-- day to the next. When someone closes their account the row stays, but no longer says whose page it was.
create table private.views (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  kind text not null check (kind in ('view', 'download')),
  visitor bigint not null,
  area text not null check (area in ('landing', 'page', 'book', 'app')),
  -- Which screen of the web app.
  screen text,
  owner uuid references private.users on delete set null,
  book uuid references api.books on delete set null,
  -- The site they came from, 'direct' when nothing is known, or null when they were here already.
  source text,
  -- The time zone their clock is in, which is close enough to where they are.
  place text,
  system text not null,
  browser text not null
);
create index views_at_idx on private.views (at);
create index views_owner_idx on private.views (owner) where owner is not null;
create index views_book_idx on private.views (book) where book is not null;

-- The hours in which someone signed in used Suddenly, on the web or from their Mac.
create table private.active (
  user_id uuid not null references private.users on delete cascade,
  at timestamptz not null,
  primary key (user_id, at)
);
create index active_at_idx on private.active (at);
-- What can still be told about the time before this was counted.
insert into private.active (user_id, at)
  select user_id, date_trunc('hour', created_at) from private.sessions
  union select user_id, date_trunc('hour', seen_at) from private.sessions
  union select id, date_trunc('hour', created_at) from private.users
  union select owner, date_trunc('hour', created_at) from api.books
  union select user_id, date_trunc('hour', created_at) from private.uses;

-- Pictures and scripts that didn't come. `used_up` is someone reaching the end of their allowance.
create table private.ai_trouble (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  kind text not null check (kind in ('picture', 'script')),
  code text not null
);
create index ai_trouble_at_idx on private.ai_trouble (at);

-- Money spent on drawing stays spent when an account is closed.
alter table private.uses alter column user_id drop not null;
alter table private.uses drop constraint uses_user_id_fkey;
alter table private.uses add constraint uses_user_id_fkey foreign key (user_id) references private.users on delete set null;
create index uses_created_at_idx on private.uses (created_at);

grant select, insert, update, delete on private.views, private.active, private.ai_trouble to suddenly_server;
