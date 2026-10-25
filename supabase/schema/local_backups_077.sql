-- Public-key encrypted QYNX application recovery archives. Private key stays offline.
create table public.qynx_backup_config (
 singleton boolean primary key default true check(singleton),public_key text not null,
 fingerprint text not null check(fingerprint ~ '^[A-F0-9]{40}$'),
 pairing_hash text,pairing_expires_at timestamptz,agent_hash text,paired_at timestamptz,
 last_agent_export_at timestamptz,last_manual_export_at timestamptz
);
create table public.qynx_backup_exports (
 id uuid primary key default gen_random_uuid(),created_at timestamptz not null default clock_timestamp(),
 kind text not null check(kind in ('manual','weekly')),encrypted_bytes integer not null check(encrypted_bytes>0)
);
alter table public.qynx_backup_config enable row level security;
alter table public.qynx_backup_exports enable row level security;
revoke all on public.qynx_backup_config,public.qynx_backup_exports from public,anon,authenticated,service_role;
-- The public recipient is installed by the database administrator, never changed by the app.
insert into public.qynx_backup_config(public_key,fingerprint) values($recipient$-----BEGIN PGP PUBLIC KEY BLOCK-----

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
YSxknStAa5Qb38o=
=OwTn
-----END PGP PUBLIC KEY BLOCK-----
$recipient$,'31179047E63B738E86F235F0A12AAEA5422D869E');

create or replace function public.qynx_build_encrypted_archive(p_kind text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_tables jsonb:='{}';v_rows jsonb;r record;v_schema jsonb;v_auth jsonb;v_doc jsonb;v_cipher text;v_key text;v_fp text;v_created timestamptz:=clock_timestamp();
begin
 if p_kind is null or p_kind not in ('manual','weekly') then raise exception 'INVALID_REQUEST';end if;
 select public_key,fingerprint into strict v_key,v_fp from public.qynx_backup_config where singleton;
 -- Strong relation locks keep a single repeatable-read snapshot consistent with explicit study resets/deletes.
 for r in select c.relname from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and c.relkind='r' and c.relname like 'qynx_%' and c.relname<>'qynx_backup_config' order by c.relname loop
  execute format('lock table public.%I in share mode',r.relname);
 end loop;
 for r in select c.relname from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and c.relkind='r' and c.relname like 'qynx_%' and c.relname<>'qynx_backup_config' order by c.relname loop
  execute format('select coalesce(jsonb_agg(to_jsonb(t)),''[]''::jsonb) from public.%I t',r.relname) into v_rows;
  v_tables:=v_tables||jsonb_build_object(r.relname,v_rows);
 end loop;
 select jsonb_build_object(
  'tables',coalesce((select jsonb_agg(jsonb_build_object('name',c.relname,'rls',c.relrowsecurity,
   'createSql',format('create table public.%I (%s)',c.relname,(select string_agg(format('%I %s%s%s%s',a.attname,format_type(a.atttypid,a.atttypmod),
    case when a.attidentity='a' then ' generated always as identity' when a.attidentity='d' then ' generated by default as identity' else '' end,
    case when a.attidentity='' and d.adbin is not null then ' default '||pg_get_expr(d.adbin,d.adrelid) else '' end,
    case when a.attnotnull then ' not null' else '' end),',' order by a.attnum) from pg_attribute a left join pg_attrdef d on d.adrelid=a.attrelid and d.adnum=a.attnum where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped)),
   'constraints',coalesce((select jsonb_agg(jsonb_build_object('name',x.conname,'type',x.contype,'definition',pg_get_constraintdef(x.oid))) from pg_constraint x where x.conrelid=c.oid),'[]'::jsonb),
   'indexes',coalesce((select jsonb_agg(pg_get_indexdef(i.indexrelid)) from pg_index i where i.indrelid=c.oid and not exists(select 1 from pg_constraint k where k.conindid=i.indexrelid)),'[]'::jsonb),
   'grants',coalesce((select jsonb_agg(jsonb_build_object('role',case when a.grantee=0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end,'privilege',a.privilege_type)) from aclexplode(coalesce(c.relacl,acldefault('r',c.relowner)))a),'[]'::jsonb),
   'policies',coalesce((select jsonb_agg(jsonb_build_object('name',p.polname,'command',p.polcmd,'permissive',p.polpermissive,
    'roles',(select jsonb_agg(case when z=0 then 'PUBLIC' else pg_get_userbyid(z) end) from unnest(p.polroles)z),
    'using',pg_get_expr(p.polqual,p.polrelid),'check',pg_get_expr(p.polwithcheck,p.polrelid))) from pg_policy p where p.polrelid=c.oid),'[]'::jsonb)
  ) order by c.relname) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind='r' and c.relname like 'qynx_%'),'[]'::jsonb),
  'functions',coalesce((select jsonb_agg(jsonb_build_object('sql',pg_get_functiondef(p.oid),'identity',p.oid::regprocedure::text,
   'grants',(select jsonb_agg(jsonb_build_object('role',case when a.grantee=0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end,'privilege',a.privilege_type)) from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner)))a))) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname like 'qynx_%' and p.prokind='f'),'[]'::jsonb),
  'views',coalesce((select jsonb_agg(jsonb_build_object('name',c.relname,'definition',pg_get_viewdef(c.oid,true),'options',c.reloptions)) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind='v' and c.relname like 'qynx_%'),'[]'::jsonb),
  'sequences',coalesce((select jsonb_agg(to_jsonb(s)) from pg_sequences s where schemaname='public'),'[]'::jsonb)
 ) into v_schema;
 select jsonb_build_object('users',coalesce((select jsonb_agg(to_jsonb(u)) from auth.users u),'[]'::jsonb),
  'identities',coalesce((select jsonb_agg(to_jsonb(i)) from auth.identities i),'[]'::jsonb)) into v_auth;
 v_doc:=jsonb_build_object('format','qynx-general-recovery','version',1,'capturedAt',v_created,
  'databaseVersion',current_setting('server_version'),'tables',v_tables,'schema',v_schema,'auth',v_auth,
  'excludes',jsonb_build_array('Cloudflare content','Auth sessions and refresh tokens','MFA secret factors','platform secrets and SMTP settings','Android signing key'),
  'restorePolicy','Restore to an isolated compatible Supabase project first; retain account UUIDs; users sign in again; owner reenrolls MFA.');
 if octet_length(v_doc::text)>33554432 then raise exception 'BACKUP_TOO_LARGE';end if;
 v_cipher:=extensions.armor(extensions.pgp_pub_encrypt(v_doc::text,extensions.dearmor(v_key),'cipher-algo=aes256,compress-algo=1,compress-level=6'));
 if octet_length(v_cipher)>10485760 then raise exception 'BACKUP_TOO_LARGE';end if;
 insert into public.qynx_backup_exports(kind,encrypted_bytes) values(p_kind,octet_length(v_cipher));
 return jsonb_build_object('format','qynx-general-encrypted','version',1,'fingerprint',v_fp,'createdAt',v_created,
  'filename','QYNX-general-'||to_char(v_created at time zone 'UTC','YYYYMMDD-HH24MISS')||'-'||gen_random_uuid()::text||'.asc',
  'ciphertext',v_cipher);
end;$$;
revoke all on function public.qynx_build_encrypted_archive(text) from public,anon,authenticated,service_role;

create or replace function public.qynx_general_backup(p_actor uuid,p_owner uuid,p_action text default 'status',p_pair_hash text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v public.qynx_backup_config%rowtype;
begin
 if p_actor is null or p_actor is distinct from p_owner or not exists(select 1 from public.qynx_admins where user_id=p_actor and active) then return jsonb_build_object('error','FORBIDDEN');end if;
 if p_action is null or p_action not in ('status','create','pair','revoke') then return jsonb_build_object('error','INVALID_REQUEST');end if;
 select * into strict v from public.qynx_backup_config where singleton for update;
 if p_action='create' then
  if v.last_manual_export_at>now()-interval '10 minutes' then return jsonb_build_object('error','BACKUP_RATE_LIMITED');end if;
  update public.qynx_backup_config set last_manual_export_at=clock_timestamp() where singleton;
  return public.qynx_build_encrypted_archive('manual');
 elsif p_action='pair' then
  if coalesce(p_pair_hash,'') !~ '^[a-f0-9]{64}$' then return jsonb_build_object('error','INVALID_REQUEST');end if;
  update public.qynx_backup_config set pairing_hash=p_pair_hash,pairing_expires_at=now()+interval '10 minutes' where singleton;
  return jsonb_build_object('ok',true,'expiresAt',now()+interval '10 minutes','fingerprint',v.fingerprint);
 elsif p_action='revoke' then
  update public.qynx_backup_config set pairing_hash=null,pairing_expires_at=null,agent_hash=null,paired_at=null where singleton;
  return jsonb_build_object('ok',true);
 end if;
 return jsonb_build_object('configured',true,'fingerprint',v.fingerprint,'computerPaired',v.agent_hash is not null,
  'pairedAt',v.paired_at,'weeklyDays',7,'lastWeeklyAt',v.last_agent_export_at,'lastManualAt',v.last_manual_export_at,
  'exports',coalesce((select jsonb_agg(to_jsonb(x)) from (select created_at,kind,encrypted_bytes from public.qynx_backup_exports order by created_at desc limit 10)x),'[]'::jsonb));
end;$$;

create or replace function public.qynx_backup_collect(p_code_hash text default null,p_token_hash text default null,p_new_token_hash text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v public.qynx_backup_config%rowtype;
begin
 if (p_code_hash is null)=(p_token_hash is null) then return jsonb_build_object('error','UNAUTHORIZED');end if;
 if (select count(*) from public.qynx_admins where active)<>1 then return jsonb_build_object('error','UNAUTHORIZED');end if;
 select * into strict v from public.qynx_backup_config where singleton for update;
 if p_code_hash is not null then
  if p_code_hash is distinct from v.pairing_hash or v.pairing_expires_at is null or v.pairing_expires_at<=now() or coalesce(p_new_token_hash,'') !~ '^[a-f0-9]{64}$'
  then return jsonb_build_object('error','UNAUTHORIZED');end if;
  update public.qynx_backup_config set agent_hash=p_new_token_hash,paired_at=now(),pairing_hash=null,pairing_expires_at=null where singleton;
  return jsonb_build_object('ok',true,'fingerprint',v.fingerprint);
 end if;
 if p_token_hash is distinct from v.agent_hash or v.agent_hash is null then return jsonb_build_object('error','UNAUTHORIZED');end if;
 if v.last_agent_export_at>now()-interval '1 hour' then return jsonb_build_object('error','BACKUP_RATE_LIMITED');end if;
 update public.qynx_backup_config set last_agent_export_at=clock_timestamp() where singleton;
 return public.qynx_build_encrypted_archive('weekly');
end;$$;
revoke all on function public.qynx_general_backup(uuid,uuid,text,text),public.qynx_backup_collect(text,text,text) from public,anon,authenticated;
grant execute on function public.qynx_general_backup(uuid,uuid,text,text),public.qynx_backup_collect(text,text,text) to service_role;
