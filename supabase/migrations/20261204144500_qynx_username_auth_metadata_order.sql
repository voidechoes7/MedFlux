create or replace function public.qynx_assign_new_username()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.raw_app_meta_data ? 'qynx_username'
      and new.email ~ '^[0-9a-f-]{36}@login[.]qynx[.]invalid$' then
    insert into public.qynx_usernames(user_id, username)
    values (new.id, new.raw_app_meta_data->>'qynx_username')
    on conflict (user_id) do nothing;
  end if;
  return new;
end
$$;
revoke all on function public.qynx_assign_new_username() from public, anon, authenticated;
drop trigger if exists qynx_assign_new_username on auth.users;
create trigger qynx_assign_new_username
after insert or update of raw_app_meta_data, email on auth.users
for each row execute function public.qynx_assign_new_username();
