-- Fix NEO-QBANK sync uploads blocked by nested RLS on neo_license_devices.
-- Safe to run more than once.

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

REVOKE ALL ON FUNCTION private.owns_active_neo_device(uuid, uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.owns_active_neo_device(uuid, uuid)
  TO authenticated;

DROP POLICY IF EXISTS neo_sync_events_insert_own_device
  ON public.neo_sync_events;

CREATE POLICY neo_sync_events_insert_own_device
  ON public.neo_sync_events
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT private.has_active_neo_license(license_id))
    AND (SELECT private.owns_active_neo_device(license_id, device_id))
  );

NOTIFY pgrst, 'reload schema';
