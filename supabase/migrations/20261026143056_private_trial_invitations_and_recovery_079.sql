-- Registration does not grant study access. Existing grants are preserved.
create table public.qynx_trial_requests (
 user_id uuid primary key references auth.users(id) on delete cascade,
 created_at timestamptz not null default now(),
 status text not null default 'pending' check(status in ('pending','issued','redeemed','declined')),
 approved_by uuid references public.qynx_admins(user_id),
 code_hash text unique check(code_hash ~ '^[0-9a-f]{64}$'),
 code_expires_at timestamptz, redeemed_at timestamptz
);
alter table public.qynx_trial_requests enable row level security;
revoke all on public.qynx_trial_requests from public,anon,authenticated;
grant all on public.qynx_trial_requests to service_role;
create index qynx_trial_requests_pending on public.qynx_trial_requests(created_at) where status in ('pending','issued');

create function public.qynx_queue_registration() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 insert into public.qynx_trial_requests(user_id) values(new.id) on conflict do nothing;
 return new;
end; $$;
revoke all on function public.qynx_queue_registration() from public,anon,authenticated;
create trigger qynx_queue_registration after insert on auth.users
 for each row execute function public.qynx_queue_registration();

create or replace function public.qynx_register_visit(p_user_id uuid,p_owner uuid,p_ip text,p_country text)
returns void language plpgsql security invoker set search_path='' as $$
begin
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text,818347));
 insert into public.qynx_accounts(user_id,first_seen_at,last_seen_at,first_ip,last_ip,first_country,last_country)
 values(p_user_id,now(),now(),left(p_ip,64),left(p_ip,64),left(p_country,2),left(p_country,2))
 on conflict(user_id) do update set first_seen_at=coalesce(public.qynx_accounts.first_seen_at,now()),
 first_ip=coalesce(public.qynx_accounts.first_ip,excluded.first_ip),first_country=coalesce(public.qynx_accounts.first_country,excluded.first_country),
 last_seen_at=now(),last_ip=excluded.last_ip,last_country=excluded.last_country;
 if p_user_id<>p_owner and not exists(select 1 from public.qynx_admins where user_id=p_user_id and active)
 and not exists(select 1 from public.qynx_paid_access where user_id=p_user_id)
 and not exists(select 1 from public.qynx_trial_grants where user_id=p_user_id) then
  insert into public.qynx_trial_requests(user_id) values(p_user_id) on conflict do nothing;
 end if;
 begin perform public.qynx_checkpoint_if_due(p_user_id,'heartbeat');
 exception when others then raise warning 'QYNX progress checkpoint deferred'; end;
end; $$;

-- Service-only RPC: Worker verifies the owner's live JWT and AAL2 first.
create function public.qynx_trial_invitation(p_actor uuid,p_owner uuid,p_action text,p_subject uuid default null,p_hash text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_rows jsonb;v_expires timestamptz;
begin
 if p_actor is distinct from p_owner or not exists(select 1 from public.qynx_admins where user_id=p_actor and active) then
  return jsonb_build_object('error','FORBIDDEN'); end if;
 if p_action='list' then
  select coalesce(jsonb_agg(x.data order by x.created_at),'[]'::jsonb) into v_rows from (
   select r.created_at,jsonb_build_object('userId',r.user_id,'email',u.email,'createdAt',r.created_at,'status',r.status,'codeExpiresAt',r.code_expires_at) data
   from public.qynx_trial_requests r join auth.users u on u.id=r.user_id
   where r.status in ('pending','issued') and r.user_id<>p_owner and u.deleted_at is null
    and not exists(select 1 from public.qynx_admins a where a.user_id=r.user_id and a.active)
    and not exists(select 1 from public.qynx_trial_grants t where t.user_id=r.user_id)
    and not exists(select 1 from public.qynx_paid_access a where a.user_id=r.user_id)
   order by r.created_at limit 100) x;
  return jsonb_build_object('requests',v_rows,'serverTime',clock_timestamp());
 end if;
 if p_subject is null or p_subject=p_owner or p_action not in ('issue','decline') then return jsonb_build_object('error','INVALID_REQUEST'); end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_subject::text,818347));
 if not exists(select 1 from auth.users where id=p_subject and deleted_at is null)
 or exists(select 1 from public.qynx_admins where user_id=p_subject and active)
 or exists(select 1 from public.qynx_accounts where user_id=p_subject and blocked)
 or exists(select 1 from public.qynx_trial_grants where user_id=p_subject)
 or exists(select 1 from public.qynx_paid_access where user_id=p_subject) then return jsonb_build_object('error','TRIAL_UNAVAILABLE'); end if;
 if p_action='decline' then
  update public.qynx_trial_requests set status='declined',code_hash=null,code_expires_at=null,approved_by=p_actor where user_id=p_subject;
  return jsonb_build_object('ok',true);
 end if;
 if p_hash is null or p_hash !~ '^[0-9a-f]{64}$' then return jsonb_build_object('error','INVALID_REQUEST'); end if;
 v_expires:=clock_timestamp()+interval '7 days';
 insert into public.qynx_accounts(user_id) values(p_subject) on conflict do nothing;
 insert into public.qynx_trial_requests(user_id,status,approved_by,code_hash,code_expires_at)
 values(p_subject,'issued',p_actor,p_hash,v_expires) on conflict(user_id) do update
 set status='issued',approved_by=p_actor,code_hash=p_hash,code_expires_at=v_expires;
 return jsonb_build_object('ok',true,'expiresAt',v_expires);
end; $$;

create function public.qynx_redeem_trial(p_user_id uuid,p_hash text)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare v public.qynx_trial_requests%rowtype;v_start timestamptz:=clock_timestamp();
begin
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text,818347));
 select * into v from public.qynx_trial_requests where user_id=p_user_id for update;
 if not found or v.status<>'issued' or v.code_hash is distinct from p_hash or v.code_expires_at<=v_start
 or not exists(select 1 from public.qynx_admins where user_id=v.approved_by and active)
 or exists(select 1 from public.qynx_accounts where user_id=p_user_id and blocked)
 or exists(select 1 from public.qynx_paid_access where user_id=p_user_id)
 or exists(select 1 from public.qynx_trial_grants where user_id=p_user_id) then
  return jsonb_build_object('error','INVALID_TRIAL_CODE'); end if;
 insert into public.qynx_trial_grants(user_id,approved_by,starts_at,expires_at,status)
 values(p_user_id,v.approved_by,v_start,v_start+interval '3 days','active');
 update public.qynx_trial_requests set status='redeemed',code_hash=null,redeemed_at=v_start where user_id=p_user_id;
 return jsonb_build_object('ok',true,'expiresAt',v_start+interval '3 days');
end; $$;

create table public.qynx_recovery_keys (
 user_id uuid primary key references public.qynx_accounts(user_id) on delete cascade,
 key_hash text not null unique check(key_hash ~ '^[0-9a-f]{64}$'),
 acknowledged boolean not null default false,
 lease_id uuid,lease_until timestamptz,
 updated_at timestamptz not null default now()
);
alter table public.qynx_recovery_keys enable row level security;
revoke all on public.qynx_recovery_keys from public,anon,authenticated;
grant all on public.qynx_recovery_keys to service_role;

create function public.qynx_recovery_key(p_user_id uuid,p_owner uuid,p_action text,p_hash text default null,p_lease uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 -- Public recovery never changes an owner/admin account or bypasses MFA.
 if p_user_id=p_owner or exists(select 1 from public.qynx_admins where user_id=p_user_id and active)
 or exists(select 1 from auth.mfa_factors where user_id=p_user_id and status='verified') then
  return case when p_action='status' then jsonb_build_object('exempt',true,'ready',true) else jsonb_build_object('error','RECOVERY_UNAVAILABLE') end;
 end if;
 if p_action='status' then
  return jsonb_build_object('ready',coalesce((select acknowledged from public.qynx_recovery_keys where user_id=p_user_id),false),'exempt',false);
 end if;
 if p_hash is null or p_hash !~ '^[0-9a-f]{64}$' or p_action is null or p_action not in ('issue','ack','finish') then return jsonb_build_object('error','INVALID_REQUEST'); end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text,818347));
 if p_action='issue' then
  insert into public.qynx_accounts(user_id) values(p_user_id) on conflict do nothing;
  insert into public.qynx_recovery_keys(user_id,key_hash) values(p_user_id,p_hash)
  on conflict(user_id) do update set key_hash=p_hash,acknowledged=false,updated_at=clock_timestamp()
   where public.qynx_recovery_keys.lease_id is null;
  if not found then return jsonb_build_object('error','RECOVERY_IN_PROGRESS'); end if;
 elsif p_action='ack' then
  update public.qynx_recovery_keys set acknowledged=true where user_id=p_user_id and key_hash=p_hash and lease_id is null;
  if not found then return jsonb_build_object('error','INVALID_RECOVERY_KEY'); end if;
 else
  update public.qynx_recovery_keys set key_hash=p_hash,acknowledged=false,lease_id=null,lease_until=null,updated_at=clock_timestamp()
   where user_id=p_user_id and lease_id=p_lease and p_lease is not null;
  if not found then return jsonb_build_object('error','INVALID_RECOVERY_KEY'); end if;
  insert into public.qynx_device_sessions(session_id,user_id,revoked_at)
   select id,p_user_id,clock_timestamp() from auth.sessions where user_id=p_user_id
   on conflict(session_id) do update set revoked_at=excluded.revoked_at where public.qynx_device_sessions.user_id=p_user_id;
 end if;
 return jsonb_build_object('ok',true);
end; $$;

create function public.qynx_claim_recovery(p_email text,p_hash text,p_owner uuid,p_lease uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_user uuid;v public.qynx_recovery_keys%rowtype;
begin
 select k.user_id into v_user from public.qynx_recovery_keys k join auth.users u on u.id=k.user_id
 where lower(u.email)=lower(p_email) and k.key_hash=p_hash and u.deleted_at is null
 and (u.banned_until is null or u.banned_until<=now());
 if v_user is null or v_user=p_owner or p_lease is null
 or exists(select 1 from public.qynx_admins where user_id=v_user and active)
 or exists(select 1 from auth.mfa_factors where user_id=v_user and status='verified') then return jsonb_build_object('error','INVALID_RECOVERY_KEY'); end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_user::text,818347));
 select * into v from public.qynx_recovery_keys where user_id=v_user for update;
 if v.key_hash is distinct from p_hash or (v.lease_id is not null and v.lease_until>clock_timestamp()) then return jsonb_build_object('error','INVALID_RECOVERY_KEY'); end if;
 update public.qynx_recovery_keys set lease_id=p_lease,lease_until=clock_timestamp()+interval '5 minutes' where user_id=v_user;
 return jsonb_build_object('userId',v_user);
end; $$;

create or replace function public.qynx_session_active(p_user_id uuid,p_session_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from auth.sessions s join auth.users u on u.id=s.user_id
 where s.id=p_session_id and s.user_id=p_user_id and (s.not_after is null or s.not_after>now()) and u.deleted_at is null
 and (u.banned_until is null or u.banned_until<=now())
 and not exists(select 1 from public.qynx_device_sessions d where d.session_id=s.id and d.user_id=p_user_id and d.revoked_at is not null)
 and not exists(select 1 from public.qynx_recovery_keys k where k.user_id=p_user_id and k.lease_id is not null));
$$;

revoke all on function public.qynx_trial_invitation(uuid,uuid,text,uuid,text),public.qynx_redeem_trial(uuid,text),
 public.qynx_recovery_key(uuid,uuid,text,text,uuid),public.qynx_claim_recovery(text,text,uuid,uuid) from public,anon,authenticated;
grant execute on function public.qynx_trial_invitation(uuid,uuid,text,uuid,text),public.qynx_redeem_trial(uuid,text),
 public.qynx_recovery_key(uuid,uuid,text,text,uuid),public.qynx_claim_recovery(text,text,uuid,uuid) to service_role;
