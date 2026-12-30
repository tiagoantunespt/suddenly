-- Who may see a picture follows from where it is used, so it changes the moment a book or a page does.

-- Every picture named anywhere in a book or a page. Their names are 22 letters and numbers.
create function private.pictures(v jsonb) returns text[]
language sql immutable parallel safe
set search_path = ''
return array(select distinct p #>> '{}' from jsonb_path_query(v, 'strict $.** ? (@ like_regex "^[A-Za-z0-9]{22}$")') as p);

revoke all on function private.pictures(jsonb) from public;
-- People need it too: changing a book brings its index up to date.
grant execute on function private.pictures(jsonb) to member, suddenly_server;

create index books_pictures_idx on api.books using gin (private.pictures(pages || look));

-- Pictures whose files still have to be deleted. They are out of reach at once, but R2 may be away just then,
-- and what people delete has to be gone in the end.
create table private.leaving (
  id text primary key,
  since timestamptz not null default now()
);
grant select, insert, delete on private.leaving to suddenly_server;

create function private.leave() returns trigger
language plpgsql
set search_path = ''
as $$ begin insert into private.leaving (id) values (old.id) on conflict do nothing; return null; end $$;

-- Also when a whole account goes.
create trigger files_leave after delete on private.files for each row execute function private.leave();
