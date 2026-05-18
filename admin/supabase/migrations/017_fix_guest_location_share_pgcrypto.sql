-- Fix guest live-location shares after the secure token migration.
--
-- Supabase commonly installs pgcrypto in the `extensions` schema. The previous
-- guest-share RPC used `SECURITY DEFINER SET search_path = public`, so
-- gen_random_bytes() could not be found at runtime.

CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

CREATE OR REPLACE FUNCTION public.location_share_token(byte_count integer DEFAULT 24)
RETURNS text
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  token text;
BEGIN
  IF to_regprocedure('extensions.gen_random_bytes(integer)') IS NOT NULL THEN
    EXECUTE 'SELECT encode(extensions.gen_random_bytes($1), ''hex'')'
      USING byte_count INTO token;
  ELSIF to_regprocedure('public.gen_random_bytes(integer)') IS NOT NULL THEN
    EXECUTE 'SELECT encode(public.gen_random_bytes($1), ''hex'')'
      USING byte_count INTO token;
  ELSE
    token := left(
      repeat(replace(gen_random_uuid()::text, '-', ''), greatest(1, byte_count)),
      byte_count * 2
    );
  END IF;

  RETURN token;
END;
$$;

GRANT EXECUTE ON FUNCTION public.location_share_token(integer) TO anon, authenticated;

ALTER TABLE public.location_shares
  ALTER COLUMN public_token SET DEFAULT public.location_share_token(24);

UPDATE public.location_shares
SET public_token = public.location_share_token(24)
WHERE public_token IS NULL;

CREATE OR REPLACE FUNCTION public.create_guest_location_share(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  row_data public.location_shares%ROWTYPE;
BEGIN
  INSERT INTO public.location_shares (
    user_id,
    label,
    username,
    display_name,
    lat,
    lng,
    destination_name,
    destination_lat,
    destination_lng,
    current_mode,
    is_active,
    expires_at,
    write_token
  )
  VALUES (
    NULL,
    COALESCE(NULLIF(payload->>'label', ''), 'Para Commuter'),
    NULLIF(payload->>'username', ''),
    COALESCE(NULLIF(payload->>'display_name', ''), NULLIF(payload->>'label', ''), 'Para commuter'),
    COALESCE(NULLIF(payload->>'lat', '')::double precision, 0.0),
    COALESCE(NULLIF(payload->>'lng', '')::double precision, 0.0),
    NULLIF(payload->>'destination_name', ''),
    NULLIF(payload->>'destination_lat', '')::double precision,
    NULLIF(payload->>'destination_lng', '')::double precision,
    COALESCE(NULLIF(payload->>'current_mode', ''), 'inactive'),
    TRUE,
    now() + interval '2 hours',
    public.location_share_token(24)
  )
  RETURNING * INTO row_data;

  RETURN jsonb_build_object(
    'id', row_data.id,
    'public_token', row_data.public_token,
    'write_token', row_data.write_token
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.update_guest_location_share(
  share_id uuid,
  share_write_token text,
  patch jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF share_id IS NULL OR share_write_token IS NULL OR length(trim(share_write_token)) < 20 THEN
    RETURN;
  END IF;

  UPDATE public.location_shares SET
    lat = CASE WHEN patch ? 'lat' THEN NULLIF(patch->>'lat', '')::double precision ELSE lat END,
    lng = CASE WHEN patch ? 'lng' THEN NULLIF(patch->>'lng', '')::double precision ELSE lng END,
    destination_name = CASE WHEN patch ? 'destination_name' THEN NULLIF(patch->>'destination_name', '') ELSE destination_name END,
    destination_lat = CASE WHEN patch ? 'destination_lat' THEN NULLIF(patch->>'destination_lat', '')::double precision ELSE destination_lat END,
    destination_lng = CASE WHEN patch ? 'destination_lng' THEN NULLIF(patch->>'destination_lng', '')::double precision ELSE destination_lng END,
    current_mode = CASE WHEN patch ? 'current_mode' THEN NULLIF(patch->>'current_mode', '') ELSE current_mode END,
    current_route_name = CASE WHEN patch ? 'current_route_name' THEN NULLIF(patch->>'current_route_name', '') ELSE current_route_name END,
    eta_minutes = CASE WHEN patch ? 'eta_minutes' THEN NULLIF(patch->>'eta_minutes', '')::integer ELSE eta_minutes END,
    share_context_type = CASE WHEN patch ? 'share_context_type' THEN NULLIF(patch->>'share_context_type', '') ELSE share_context_type END,
    share_context_label = CASE WHEN patch ? 'share_context_label' THEN NULLIF(patch->>'share_context_label', '') ELSE share_context_label END,
    share_context_updated_at = CASE WHEN patch ? 'share_context_updated_at' THEN NULLIF(patch->>'share_context_updated_at', '')::timestamptz ELSE share_context_updated_at END,
    is_active = CASE WHEN patch ? 'is_active' THEN (patch->>'is_active')::boolean ELSE is_active END,
    arrived_at = CASE WHEN patch ? 'arrived_at' THEN NULLIF(patch->>'arrived_at', '')::timestamptz ELSE arrived_at END,
    stopped_at = CASE WHEN patch ? 'stopped_at' THEN NULLIF(patch->>'stopped_at', '')::timestamptz ELSE stopped_at END,
    expires_at = CASE WHEN patch ? 'expires_at' THEN NULLIF(patch->>'expires_at', '')::timestamptz ELSE expires_at END,
    updated_at = now()
  WHERE id = share_id
    AND write_token = share_write_token
    AND user_id IS NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.create_guest_location_share(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.update_guest_location_share(uuid, text, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_guest_location_share(jsonb) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.update_guest_location_share(uuid, text, jsonb) TO anon, authenticated;
