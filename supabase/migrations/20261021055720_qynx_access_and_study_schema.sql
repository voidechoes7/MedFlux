-- QYNX development foundation. This schema contains no commercial question text,
-- images, answers, payment credentials, or R2 credentials.
-- API clients (anon/authenticated) have no direct table grants. The server alone
-- receives service_role access and must validate the user's JWT on every request.

create table public.qynx_accounts (
  user_id uuid primary key references auth.users(id) on delete restrict,
  order_code_hash bytea unique,
  order_code_expires_at timestamptz,
  created_at timestamptz not null default now(),
  constraint qynx_order_code_pair check
    ((order_code_hash is null) = (order_code_expires_at is null))
);

create table public.qynx_admins (
  user_id uuid primary key references auth.users(id) on delete restrict,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.qynx_trial_grants (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.qynx_accounts(user_id) on delete restrict,
  approved_by uuid not null references public.qynx_admins(user_id) on delete restrict,
  starts_at timestamptz not null,
  expires_at timestamptz not null,
  status text not null check (status in ('active', 'suspended', 'revoked')),
  created_at timestamptz not null default now(),
  constraint qynx_trial_exact_duration check (expires_at = starts_at + interval '24 hours'),
  unique (user_id, id)
);

create table public.qynx_paid_access (
  user_id uuid primary key references public.qynx_accounts(user_id) on delete restrict,
  plan_months smallint not null check (plan_months in (1, 3, 6)),
  starts_at timestamptz not null,
  expires_at timestamptz not null,
  status text not null check (status in ('active', 'suspended', 'revoked')),
  changed_by uuid not null references public.qynx_admins(user_id) on delete restrict,
  updated_at timestamptz not null default now(),
  constraint qynx_paid_dates check (expires_at > starts_at)
);

-- Immutable through the service_role grants below; payment_reference is an
-- operator's short opaque reference, never a card number or wallet key.
create table public.qynx_access_events (
  id bigint generated always as identity primary key,
  actor_id uuid not null references public.qynx_admins(user_id) on delete restrict,
  subject_id uuid not null references public.qynx_accounts(user_id) on delete restrict,
  action text not null check (action in
    ('approve_trial', 'grant', 'renew', 'suspend', 'resume', 'revoke', 'correct')),
  plan_months smallint check (plan_months in (1, 3, 6)),
  before_expires_at timestamptz,
  after_expires_at timestamptz,
  payment_reference text check (char_length(payment_reference) <= 100),
  occurred_at timestamptz not null default now()
);

-- Public category names/counts are served by the Worker; these tables remain
-- server-only so they cannot become a backdoor for enumerating the content.
create table public.qynx_catalog_subjects (
  id integer primary key,
  name text not null,
  question_count integer not null default 0 check (question_count >= 0)
);

create table public.qynx_catalog_systems (
  id integer primary key,
  name text not null,
  question_count integer not null default 0 check (question_count >= 0)
);

create table public.qynx_catalog_questions (
  id uuid primary key default gen_random_uuid(),
  subject_id integer not null references public.qynx_catalog_subjects(id),
  system_id integer not null references public.qynx_catalog_systems(id),
  r2_object_key text not null unique,
  content_version integer not null default 1 check (content_version > 0),
  published boolean not null default false,
  created_at timestamptz not null default now(),
  constraint qynx_object_key_length check
    (char_length(r2_object_key) between 1 and 500)
);

create index qynx_catalog_selection_idx on public.qynx_catalog_questions
  (subject_id, system_id, id) where published;

create table public.qynx_blocks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.qynx_accounts(user_id) on delete restrict,
  mode text not null check (mode in ('tutor', 'exam')),
  access_source text not null check (access_source in ('trial', 'paid', 'owner')),
  trial_grant_id uuid,
  question_count smallint not null check (question_count between 1 and 40),
  idempotency_key text not null check
    (char_length(idempotency_key) between 16 and 100),
  status text not null default 'active' check (status in ('active', 'finished')),
  created_at timestamptz not null default now(),
  finished_at timestamptz,
  constraint qynx_trial_block_source check
    ((access_source = 'trial') = (trial_grant_id is not null)),
  constraint qynx_trial_block_size check
    (access_source <> 'trial' or question_count = 40),
  constraint qynx_finished_block_timestamp check
    ((status = 'finished') = (finished_at is not null)),
  foreign key (user_id, trial_grant_id)
    references public.qynx_trial_grants(user_id, id) on delete restrict,
  unique (user_id, idempotency_key)
);

-- Concurrent/retried requests cannot create a second trial block for a mode.
create unique index qynx_one_trial_block_per_mode
  on public.qynx_blocks(trial_grant_id, mode)
  where trial_grant_id is not null;
create index qynx_user_blocks_recent on public.qynx_blocks(user_id, created_at desc);

create table public.qynx_block_items (
  block_id uuid not null references public.qynx_blocks(id) on delete restrict,
  position smallint not null check (position between 0 and 39),
  question_id uuid not null references public.qynx_catalog_questions(id) on delete restrict,
  primary key (block_id, position),
  unique (block_id, question_id)
);

create table public.qynx_attempts (
  block_id uuid not null,
  position smallint not null,
  selected_answer integer not null check (selected_answer >= 0),
  answered_at timestamptz not null default now(),
  primary key (block_id, position),
  foreign key (block_id, position)
    references public.qynx_block_items(block_id, position) on delete restrict
);

create table public.qynx_bookmarks (
  user_id uuid not null references public.qynx_accounts(user_id) on delete restrict,
  question_id uuid not null references public.qynx_catalog_questions(id) on delete restrict,
  created_at timestamptz not null default now(),
  primary key (user_id, question_id)
);

-- RLS is a second barrier. There are intentionally no client policies: all
-- read/write paths require the Worker and its own authorization checks.
alter table public.qynx_accounts enable row level security;
alter table public.qynx_admins enable row level security;
alter table public.qynx_trial_grants enable row level security;
alter table public.qynx_paid_access enable row level security;
alter table public.qynx_access_events enable row level security;
alter table public.qynx_catalog_subjects enable row level security;
alter table public.qynx_catalog_systems enable row level security;
alter table public.qynx_catalog_questions enable row level security;
alter table public.qynx_blocks enable row level security;
alter table public.qynx_block_items enable row level security;
alter table public.qynx_attempts enable row level security;
alter table public.qynx_bookmarks enable row level security;

revoke all on table
  public.qynx_accounts, public.qynx_admins, public.qynx_trial_grants,
  public.qynx_paid_access, public.qynx_access_events,
  public.qynx_catalog_subjects, public.qynx_catalog_systems,
  public.qynx_catalog_questions, public.qynx_blocks,
  public.qynx_block_items, public.qynx_attempts,
  public.qynx_bookmarks
from public, anon, authenticated;

grant select, insert, update, delete on table
  public.qynx_accounts, public.qynx_admins, public.qynx_trial_grants,
  public.qynx_paid_access, public.qynx_catalog_subjects,
  public.qynx_catalog_systems, public.qynx_catalog_questions,
  public.qynx_blocks, public.qynx_block_items,
  public.qynx_attempts, public.qynx_bookmarks
to service_role;
grant select, insert on table public.qynx_access_events to service_role;
revoke all on sequence public.qynx_access_events_id_seq from public, anon, authenticated;
grant usage, select on sequence public.qynx_access_events_id_seq to service_role;
