-- Read-only view of auth.users for the admin panel.
-- Run this in your Supabase dashboard database query tool.

DROP VIEW IF EXISTS public.users_view;
CREATE OR REPLACE VIEW public.users_view AS
SELECT
  id,
  email,
  created_at,
  last_sign_in_at,
  email_confirmed_at,
  raw_user_meta_data,
  raw_app_meta_data
FROM auth.users;

-- Allow any authenticated user to read it (admin panel uses anon key + JWT).
GRANT SELECT ON public.users_view TO authenticated;
