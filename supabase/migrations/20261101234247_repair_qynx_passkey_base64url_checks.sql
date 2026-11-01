-- PostgreSQL regex repetition bounds cannot exceed 255.
-- Preserve the original Base64URL alphabet and length limits separately.
set local lock_timeout = '3s';
alter table public.qynx_passkey_challenges drop constraint qynx_passkey_challenges_challenge_check, add constraint qynx_passkey_challenges_challenge_check check (length(challenge) between 32 and 256 and challenge ~ '^[A-Za-z0-9_-]+$');
alter table public.qynx_owner_passkeys drop constraint qynx_owner_passkeys_credential_id_check, add constraint qynx_owner_passkeys_credential_id_check check (length(credential_id) between 1 and 2048 and credential_id ~ '^[A-Za-z0-9_-]+$');
