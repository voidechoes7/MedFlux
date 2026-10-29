-- Public-key records only. No biometric templates, private keys or passwords.
-- Client roles have no direct table privileges or RLS policy; only the Worker
-- service credential can use these tables after exact owner + live AAL2 checks.
create table public.qynx_owner_passkeys (
  credential_id text primary key check (credential_id ~ '^[A-Za-z0-9_-]{1,2048}$'),
  user_id uuid not null references auth.users(id) on delete cascade,
  public_key text not null check (length(public_key) between 20 and 8192),
  counter bigint not null default 0 check (counter between 0 and 4294967295),
  transports text[] not null default '{}' check (cardinality(transports)<=5),
  created_at timestamptz not null default now(),
  last_used_at timestamptz
);
create index qynx_owner_passkeys_user_idx on public.qynx_owner_passkeys(user_id);
alter table public.qynx_owner_passkeys enable row level security;
revoke all on public.qynx_owner_passkeys from public,anon,authenticated;
grant select,insert,update,delete on public.qynx_owner_passkeys to service_role;
create table public.qynx_passkey_challenges (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  session_id uuid not null references auth.sessions(id) on delete cascade,
  kind text not null check (kind in ('register','authenticate')),
  challenge text not null check (challenge ~ '^[A-Za-z0-9_-]{32,256}$'),
  expires_at timestamptz not null,
  unique (user_id,session_id)
);
alter table public.qynx_passkey_challenges enable row level security;
revoke all on public.qynx_passkey_challenges from public,anon,authenticated;
grant select,insert,delete on public.qynx_passkey_challenges to service_role;
