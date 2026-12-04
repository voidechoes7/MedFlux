create table if not exists public.qynx_usernames (
  user_id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique check (username ~ '^[a-z0-9][a-z0-9_.-]{2,23}$')
);
alter table public.qynx_usernames enable row level security;
revoke all on public.qynx_usernames from public, anon, authenticated;
grant select, insert on public.qynx_usernames to service_role;

create or replace function public.qynx_assign_new_username()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.raw_app_meta_data ? 'qynx_username'
      and new.email ~ '^[0-9a-f-]{36}@login\.qynx\.invalid$' then
    insert into public.qynx_usernames(user_id, username)
    values (new.id, new.raw_app_meta_data->>'qynx_username');
  end if;
  return new;
end
$$;
revoke all on function public.qynx_assign_new_username() from public, anon, authenticated;
drop trigger if exists qynx_assign_new_username on auth.users;
create trigger qynx_assign_new_username after insert on auth.users
for each row execute function public.qynx_assign_new_username();

create or replace function public.qynx_username_account(p_username text)
returns text language sql stable security definer set search_path='' as $$
  select u.email::text from auth.users u join public.qynx_usernames n on n.user_id=u.id
  where n.username=p_username
$$;
revoke all on function public.qynx_username_account(text) from public, anon, authenticated;
grant execute on function public.qynx_username_account(text) to service_role;

create or replace function public.qynx_username_profile(p_user uuid, p_username text)
returns jsonb language plpgsql set search_path='' as $$
declare current_name text;
begin
  if p_username is not null then
    if p_username !~ '^[a-z0-9][a-z0-9_.-]{2,23}$' then
      return jsonb_build_object('error','INVALID_USERNAME');
    end if;
    insert into public.qynx_usernames(user_id,username)
    values(p_user,p_username) on conflict do nothing;
  end if;
  select username into current_name from public.qynx_usernames where user_id=p_user;
  if p_username is not null and current_name is null then
    return jsonb_build_object('error','USERNAME_UNAVAILABLE');
  end if;
  if p_username is not null and current_name <> p_username then
    return jsonb_build_object('error','USERNAME_ALREADY_SET');
  end if;
  return jsonb_build_object('username',current_name);
end
$$;
revoke all on function public.qynx_username_profile(uuid,text) from public, anon, authenticated;
grant execute on function public.qynx_username_profile(uuid,text) to service_role;

create table if not exists public.qynx_flashcards (
  user_id uuid not null references auth.users(id) on delete cascade,
  id uuid not null,
  exam text not null check (exam in ('step1','step2ck','step3')),
  front text not null check (char_length(btrim(front)) between 1 and 500),
  back text not null check (char_length(btrim(back)) between 1 and 2000),
  due_at timestamptz not null default now(),
  days integer not null default 0 check (days between 0 and 180),
  revision integer not null default 0,
  primary key(user_id,id)
);
create index if not exists qynx_flashcards_due on public.qynx_flashcards(user_id,exam,due_at,id);
alter table public.qynx_flashcards enable row level security;
revoke all on public.qynx_flashcards from public, anon, authenticated;
grant select, insert, update, delete on public.qynx_flashcards to service_role;

create or replace function public.qynx_flashcard_action(p_user uuid, p_action text, p_card jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
  saved public.qynx_flashcards%rowtype;
  card_id uuid;
  version integer;
  interval_days integer;
  cards jsonb;
begin
  if p_user is null then return jsonb_build_object('error','UNAUTHORIZED'); end if;
  if p_action='list' then
    select coalesce(jsonb_agg(to_jsonb(entry) - 'user_id' order by due_at,id),'[]'::jsonb)
    into cards from (
      select * from public.qynx_flashcards where user_id=p_user order by due_at,id limit 250
    ) entry;
    return jsonb_build_object('cards',cards);
  end if;

  card_id := (p_card->>'id')::uuid;
  if p_action='create' then
    perform pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user::text,587602));
    if (select count(*) from public.qynx_flashcards where user_id=p_user) >= 250 then
      return jsonb_build_object('error','FLASHCARD_LIMIT');
    end if;
    insert into public.qynx_flashcards(user_id,id,exam,front,back)
    values(p_user,card_id,p_card->>'exam',btrim(p_card->>'front'),btrim(p_card->>'back'))
    on conflict(user_id,id) do nothing returning * into saved;
  else
    version := (p_card->>'revision')::integer;
    select * into saved from public.qynx_flashcards
    where user_id=p_user and id=card_id and revision=version for update;
    if not found then return jsonb_build_object('error','FLASHCARD_CHANGED'); end if;
    if p_action='delete' then
      delete from public.qynx_flashcards where user_id=p_user and id=card_id;
      return jsonb_build_object('ok',true);
    elsif p_action='edit' then
      update public.qynx_flashcards
      set front=btrim(p_card->>'front'),back=btrim(p_card->>'back'),
          exam=p_card->>'exam',revision=revision+1
      where user_id=p_user and id=card_id returning * into saved;
    elsif p_action='review' and p_card->>'grade' in ('again','hard','good','easy') then
      interval_days := case p_card->>'grade'
        when 'again' then 0 when 'hard' then greatest(saved.days+1,1)
        when 'good' then greatest(saved.days*2,2) else greatest(saved.days*3,4) end;
      interval_days := least(180,interval_days);
      update public.qynx_flashcards
      set days=interval_days, due_at=now()+case when interval_days=0
        then interval '10 minutes' else make_interval(days=>interval_days) end,
        revision=revision+1
      where user_id=p_user and id=card_id returning * into saved;
    else
      return jsonb_build_object('error','INVALID_REQUEST');
    end if;
  end if;
  if saved.id is null then return jsonb_build_object('error','FLASHCARD_CHANGED'); end if;
  return jsonb_build_object('card',to_jsonb(saved)-'user_id');
end
$$;
revoke all on function public.qynx_flashcard_action(uuid,text,jsonb) from public, anon, authenticated;
grant execute on function public.qynx_flashcard_action(uuid,text,jsonb) to service_role;
