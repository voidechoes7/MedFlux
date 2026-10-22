-- Applied to the isolated QYNX Supabase project qxmoeeghcjgklwrnnwtp.
-- The project-created event trigger continues to enable RLS on new tables.
-- Public API roles have no reason to call its SECURITY DEFINER function.
revoke all on function public.rls_auto_enable() from public;
revoke all on function public.rls_auto_enable() from anon, authenticated;
