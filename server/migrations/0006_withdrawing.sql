-- When someone bought the plan they have. In the two weeks after, they can take it back.
alter table private.subscriptions add bought_at timestamptz;
-- The subscription we have confirmed by mail, so nobody hears it twice.
alter table private.subscriptions add confirmed text;

-- What people sent us when they did. Kept like a receipt, also when the account is gone.
create table private.withdrawals (
  subscription text primary key,
  user_id uuid references private.users on delete set null,
  name text not null,
  email text not null,
  plan text not null,
  at timestamptz not null default now()
);
create index withdrawals_user_id_idx on private.withdrawals (user_id);
grant select, insert, update, delete on private.withdrawals to suddenly_server;

-- Reports are deleted once they are old.
grant delete on private.reports to suddenly_server;
