-- NEO-QBANK activation and end-to-end encrypted progress sync.
-- Content databases and media are deliberately excluded from this schema.
-- Client installations authenticate with anonymous Supabase Auth sessions.

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- The automatic-RLS trigger still works after its Data API execute grants are
-- removed.
DO $block$
BEGIN
  IF to_regprocedure('public.rls_auto_enable()') IS NOT NULL THEN
    REVOKE EXECUTE ON FUNCTION public.rls_auto_enable()
      FROM PUBLIC, anon, authenticated;
  END IF;
END
$block$;

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon;
GRANT USAGE ON SCHEMA private TO authenticated;

CREATE TABLE IF NOT EXISTS public.neo_admin_users (
  auth_user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  label text NOT NULL DEFAULT 'Owner',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.neo_licenses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  label text NOT NULL,
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'suspended', 'revoked', 'expired')),
  max_devices integer NOT NULL DEFAULT 3
    CHECK (max_devices BETWEEN 1 AND 20),
  expires_at timestamptz,
  sync_key_fingerprint text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.neo_activation_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  license_id uuid NOT NULL REFERENCES public.neo_licenses(id) ON DELETE CASCADE,
  code_hash text NOT NULL UNIQUE CHECK (length(code_hash) = 64),
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'disabled')),
  max_uses integer NOT NULL DEFAULT 1 CHECK (max_uses BETWEEN 1 AND 20),
  use_count integer NOT NULL DEFAULT 0 CHECK (use_count >= 0),
  expires_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  last_used_at timestamptz,
  CHECK (use_count <= max_uses)
);

CREATE TABLE IF NOT EXISTS public.neo_license_devices (
  id uuid PRIMARY KEY,
  license_id uuid NOT NULL REFERENCES public.neo_licenses(id) ON DELETE CASCADE,
  auth_user_id uuid NOT NULL UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE,
  platform text NOT NULL CHECK (
    platform IN ('android', 'windows', 'ios', 'web', 'other')
  ),
  label_ciphertext text,
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'revoked')),
  activated_at timestamptz NOT NULL DEFAULT now(),
  last_verified_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz,
  UNIQUE (license_id, id)
);

CREATE INDEX IF NOT EXISTS neo_license_devices_auth_idx
  ON public.neo_license_devices(auth_user_id, status);
CREATE INDEX IF NOT EXISTS neo_license_devices_license_idx
  ON public.neo_license_devices(license_id, status);
CREATE INDEX IF NOT EXISTS neo_activation_codes_license_idx
  ON public.neo_activation_codes(license_id);

-- Question text, answers, media, notes, and attempt details never appear here
-- in plaintext. Entity routing is also inside the ciphertext.
CREATE TABLE IF NOT EXISTS public.neo_sync_events (
  id uuid PRIMARY KEY,
  license_id uuid NOT NULL REFERENCES public.neo_licenses(id) ON DELETE CASCADE,
  device_id uuid NOT NULL REFERENCES public.neo_license_devices(id) ON DELETE CASCADE,
  origin_sequence bigint NOT NULL CHECK (origin_sequence >= 0),
  nonce text NOT NULL,
  ciphertext text NOT NULL,
  client_created_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (license_id, device_id, origin_sequence)
);

CREATE INDEX IF NOT EXISTS neo_sync_events_cursor_idx
  ON public.neo_sync_events(license_id, created_at, id);
CREATE INDEX IF NOT EXISTS neo_sync_events_device_idx
  ON public.neo_sync_events(device_id);

ALTER TABLE public.neo_admin_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.neo_licenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.neo_activation_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.neo_license_devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.neo_sync_events ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.neo_admin_users FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.neo_licenses FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.neo_activation_codes FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.neo_license_devices FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.neo_sync_events FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.is_neo_admin()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.neo_admin_users a
    WHERE a.auth_user_id = auth.uid()
  );
$function$;

CREATE OR REPLACE FUNCTION private.has_active_neo_license(p_license_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.neo_license_devices d
    JOIN public.neo_licenses l ON l.id = d.license_id
    WHERE d.auth_user_id = auth.uid()
      AND d.license_id = p_license_id
      AND d.status = 'active'
      AND l.status = 'active'
      AND (l.expires_at IS NULL OR l.expires_at > now())
  );
$function$;

-- Keep device ownership checks out of RLS policy subqueries. Querying
-- neo_license_devices directly from another policy is itself filtered by that
-- table's RLS and makes every legitimate sync INSERT fail.
CREATE OR REPLACE FUNCTION private.owns_active_neo_device(
  p_license_id uuid,
  p_device_id uuid
)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.neo_license_devices d
    WHERE d.id = p_device_id
      AND d.license_id = p_license_id
      AND d.auth_user_id = (SELECT auth.uid())
      AND d.status = 'active'
      AND d.revoked_at IS NULL
  );
$function$;

REVOKE ALL ON FUNCTION private.is_neo_admin() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.has_active_neo_license(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.owns_active_neo_device(uuid, uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_neo_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION private.has_active_neo_license(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.owns_active_neo_device(uuid, uuid)
  TO authenticated;

CREATE POLICY neo_admin_users_read_self
  ON public.neo_admin_users FOR SELECT TO authenticated
  USING (auth_user_id = (SELECT auth.uid()));

CREATE POLICY neo_licenses_admin_all
  ON public.neo_licenses FOR ALL TO authenticated
  USING ((SELECT private.is_neo_admin()))
  WITH CHECK ((SELECT private.is_neo_admin()));

CREATE POLICY neo_activation_codes_admin_all
  ON public.neo_activation_codes FOR ALL TO authenticated
  USING ((SELECT private.is_neo_admin()))
  WITH CHECK ((SELECT private.is_neo_admin()));

CREATE POLICY neo_license_devices_admin_all
  ON public.neo_license_devices FOR ALL TO authenticated
  USING ((SELECT private.is_neo_admin()))
  WITH CHECK ((SELECT private.is_neo_admin()));

CREATE POLICY neo_sync_events_select_allowed
  ON public.neo_sync_events FOR SELECT TO authenticated
  USING (
    (SELECT private.is_neo_admin())
    OR (SELECT private.has_active_neo_license(license_id))
  );

CREATE POLICY neo_sync_events_insert_own_device
  ON public.neo_sync_events FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT private.has_active_neo_license(license_id))
    AND (SELECT private.owns_active_neo_device(license_id, device_id))
  );

GRANT SELECT ON public.neo_admin_users TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.neo_licenses TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.neo_activation_codes TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.neo_license_devices TO authenticated;
GRANT SELECT, INSERT ON public.neo_sync_events TO authenticated;

CREATE OR REPLACE FUNCTION public.activate_neo_device(
  p_activation_code text,
  p_device_id uuid,
  p_platform text,
  p_label_ciphertext text DEFAULT NULL
)
RETURNS TABLE (
  license_id uuid, device_id uuid, activation_status text,
  verified_at timestamptz, next_check_hours integer,
  offline_grace_days integer
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_normalized_code text;
  v_code_hash text;
  v_code public.neo_activation_codes%ROWTYPE;
  v_license public.neo_licenses%ROWTYPE;
  v_existing public.neo_license_devices%ROWTYPE;
  v_active_devices integer;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication is required'; END IF;
  IF p_platform NOT IN ('android', 'windows', 'ios', 'web', 'other') THEN
    RAISE EXCEPTION 'Unsupported platform';
  END IF;

  v_normalized_code := upper(regexp_replace(
    coalesce(p_activation_code, ''), '[^A-Z0-9]', '', 'g'
  ));
  IF length(v_normalized_code) < 32 THEN RAISE EXCEPTION 'Activation failed'; END IF;
  v_code_hash := encode(extensions.digest(v_normalized_code, 'sha256'), 'hex');

  SELECT * INTO v_code FROM public.neo_activation_codes c
  WHERE c.code_hash = v_code_hash FOR UPDATE;
  IF NOT FOUND OR v_code.status <> 'active'
     OR (v_code.expires_at IS NOT NULL AND v_code.expires_at <= now()) THEN
    RAISE EXCEPTION 'Activation failed';
  END IF;

  SELECT * INTO v_license FROM public.neo_licenses l
  WHERE l.id = v_code.license_id FOR UPDATE;
  IF NOT FOUND OR v_license.status <> 'active'
     OR (v_license.expires_at IS NOT NULL AND v_license.expires_at <= now()) THEN
    RAISE EXCEPTION 'Activation failed';
  END IF;

  SELECT * INTO v_existing FROM public.neo_license_devices d
  WHERE d.id = p_device_id OR d.auth_user_id = v_user_id
  LIMIT 1 FOR UPDATE;

  IF FOUND THEN
    IF v_existing.id <> p_device_id OR v_existing.auth_user_id <> v_user_id
       OR v_existing.license_id <> v_license.id
       OR v_existing.status <> 'active' THEN
      RAISE EXCEPTION 'Activation failed';
    END IF;
    UPDATE public.neo_license_devices
    SET label_ciphertext = p_label_ciphertext, platform = p_platform,
        last_verified_at = now()
    WHERE id = p_device_id;
    RETURN QUERY SELECT v_license.id, p_device_id, 'active'::text, now(), 24, 7;
    RETURN;
  END IF;

  SELECT count(*) INTO v_active_devices FROM public.neo_license_devices d
  WHERE d.license_id = v_license.id AND d.status = 'active';
  IF v_code.use_count >= v_code.max_uses THEN
    RAISE EXCEPTION 'Activation failed';
  END IF;
  IF v_active_devices >= v_license.max_devices THEN
    RAISE EXCEPTION 'Device limit reached';
  END IF;

  INSERT INTO public.neo_license_devices
    (id, license_id, auth_user_id, platform, label_ciphertext)
  VALUES (p_device_id, v_license.id, v_user_id, p_platform, p_label_ciphertext);

  UPDATE public.neo_activation_codes
  SET use_count = use_count + 1, last_used_at = now()
  WHERE id = v_code.id;

  RETURN QUERY SELECT v_license.id, p_device_id, 'active'::text, now(), 24, 7;
END;
$function$;

CREATE OR REPLACE FUNCTION public.check_neo_activation(p_device_id uuid)
RETURNS TABLE (
  license_id uuid, device_id uuid, activation_status text,
  verified_at timestamptz, next_check_hours integer,
  offline_grace_days integer
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_device public.neo_license_devices%ROWTYPE;
  v_license public.neo_licenses%ROWTYPE;
  v_status text;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication is required'; END IF;

  SELECT * INTO v_device FROM public.neo_license_devices d
  WHERE d.id = p_device_id AND d.auth_user_id = v_user_id;
  IF NOT FOUND THEN
    RETURN QUERY SELECT NULL::uuid, p_device_id, 'not_activated'::text, now(), 24, 7;
    RETURN;
  END IF;

  SELECT * INTO v_license FROM public.neo_licenses l
  WHERE l.id = v_device.license_id;
  v_status := CASE
    WHEN v_device.status = 'revoked' OR v_license.status = 'revoked' THEN 'revoked'
    WHEN v_license.status = 'suspended' THEN 'suspended'
    WHEN v_license.status = 'expired' THEN 'expired'
    WHEN v_license.expires_at IS NOT NULL AND v_license.expires_at <= now()
      THEN 'expired'
    ELSE 'active'
  END;

  IF v_status = 'active' THEN
    UPDATE public.neo_license_devices SET last_verified_at = now()
    WHERE id = p_device_id;
  END IF;
  RETURN QUERY SELECT v_license.id, p_device_id, v_status, now(), 24, 7;
END;
$function$;

CREATE OR REPLACE FUNCTION public.configure_neo_sync(
  p_device_id uuid,
  p_sync_key_fingerprint text
)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_license_id uuid;
  v_current text;
BEGIN
  IF auth.uid() IS NULL OR p_sync_key_fingerprint !~ '^[a-f0-9]{64}$' THEN
    RAISE EXCEPTION 'Sync configuration failed';
  END IF;

  SELECT d.license_id INTO v_license_id
  FROM public.neo_license_devices d
  JOIN public.neo_licenses l ON l.id = d.license_id
  WHERE d.id = p_device_id
    AND d.auth_user_id = auth.uid()
    AND d.status = 'active'
    AND l.status = 'active'
    AND (l.expires_at IS NULL OR l.expires_at > now())
  FOR UPDATE OF l;

  IF NOT FOUND THEN RAISE EXCEPTION 'Sync configuration failed'; END IF;

  SELECT l.sync_key_fingerprint INTO v_current
  FROM public.neo_licenses l WHERE l.id = v_license_id;
  IF v_current IS NULL THEN
    UPDATE public.neo_licenses
    SET sync_key_fingerprint = p_sync_key_fingerprint, updated_at = now()
    WHERE id = v_license_id;
    RETURN true;
  END IF;
  RETURN v_current = p_sync_key_fingerprint;
END;
$function$;

REVOKE ALL ON FUNCTION public.activate_neo_device(text, uuid, text, text)
  FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.check_neo_activation(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.activate_neo_device(text, uuid, text, text)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.check_neo_activation(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.configure_neo_sync(uuid, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.configure_neo_sync(uuid, text)
  TO authenticated;

COMMENT ON TABLE public.neo_sync_events IS
  'Append-only end-to-end encrypted progress events; no QBank content.';
