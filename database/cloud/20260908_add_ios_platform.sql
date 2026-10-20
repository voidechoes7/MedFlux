-- Native iOS clients identify themselves as "ios". Keep this constraint in
-- sync with every value emitted by AppController._platformName().
ALTER TABLE public.neo_license_devices
  DROP CONSTRAINT IF EXISTS neo_license_devices_platform_check;

ALTER TABLE public.neo_license_devices
  ADD CONSTRAINT neo_license_devices_platform_check
  CHECK (platform IN ('android', 'windows', 'ios', 'web', 'other'));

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
