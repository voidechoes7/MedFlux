alter table public.qynx_owner_passkeys add column if not exists rp_id text not null default 'qynx-iphone-preview.isa007.chatgpt.site';
alter table public.qynx_passkey_challenges add column if not exists rp_id text not null default 'qynx-iphone-preview.isa007.chatgpt.site';
