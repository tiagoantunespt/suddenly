-- Two more ways in besides the code by email: a password and Google. Every account still has an address
-- somebody has proved is theirs, so the code always works, also for choosing a new password.

alter table private.users add column password_hash text;

-- Google's own number for a person. Their address there can change, the number can't.
create table private.google (
  subject text primary key check (char_length(subject) between 1 and 255),
  user_id uuid not null unique references private.users on delete cascade,
  email text not null,
  created_at timestamptz not null default now()
);
grant select, insert, update, delete on private.google to suddenly_server;
