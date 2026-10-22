-- Applied only to the isolated QYNX project qxmoeeghcjgklwrnnwtp.
-- Dashboard-created objects owned by supabase_admin need the separate
-- Integrations > Data API > Automatically expose new tables toggle OFF.
alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on sequences from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on functions from anon, authenticated;
