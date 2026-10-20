-- Run in the owner's NEW Supabase project only.
-- Never run against or reference the original application's backend.

CREATE TABLE IF NOT EXISTS public.sync_events (
  id uuid PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  device_id uuid NOT NULL,
  entity_type text NOT NULL,
  entity_id text NOT NULL,
  operation text NOT NULL CHECK (operation IN ('upsert', 'delete', 'append')),
  logical_clock bigint NOT NULL CHECK (logical_clock >= 0),
  nonce text NOT NULL,
  ciphertext text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  client_created_at timestamptz NOT NULL,
  UNIQUE (user_id, device_id, logical_clock)
);

CREATE INDEX IF NOT EXISTS sync_events_user_created
  ON public.sync_events(user_id, created_at, id);

ALTER TABLE public.sync_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS sync_events_select_own ON public.sync_events;
CREATE POLICY sync_events_select_own
  ON public.sync_events FOR SELECT
  TO authenticated
  USING ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS sync_events_insert_own ON public.sync_events;
CREATE POLICY sync_events_insert_own
  ON public.sync_events FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT auth.uid()) = user_id);

-- Events are immutable. No UPDATE policy is intentionally granted.
DROP POLICY IF EXISTS sync_events_delete_own ON public.sync_events;
CREATE POLICY sync_events_delete_own
  ON public.sync_events FOR DELETE
  TO authenticated
  USING ((SELECT auth.uid()) = user_id);

REVOKE ALL ON public.sync_events FROM anon;
GRANT SELECT, INSERT, DELETE ON public.sync_events TO authenticated;

CREATE TABLE IF NOT EXISTS public.sync_devices (
  id uuid PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  label_ciphertext text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz
);

ALTER TABLE public.sync_devices ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS sync_devices_all_own ON public.sync_devices;
CREATE POLICY sync_devices_all_own
  ON public.sync_devices
  TO authenticated
  USING ((SELECT auth.uid()) = user_id)
  WITH CHECK ((SELECT auth.uid()) = user_id);

REVOKE ALL ON public.sync_devices FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.sync_devices TO authenticated;
