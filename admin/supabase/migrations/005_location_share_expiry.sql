-- Lets the public tracking page expire a share even if the app is paused
-- before it can mark the row inactive.
ALTER TABLE public.location_shares
  ADD COLUMN IF NOT EXISTS expires_at timestamptz;
