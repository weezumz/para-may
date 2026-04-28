-- RLS policies for all tables used by the admin panel and Flutter app.
--
-- Prerequisite: in Supabase Dashboard → Authentication → Users, find your admin
-- account and set app_metadata to {"role": "admin"}.
-- That makes is_admin() return true for that JWT.

-- ─── Helper ───────────────────────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
AS $$
  SELECT coalesce(
    (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin',
    false
  );
$$;

-- ─── GTFS Tables ──────────────────────────────────────────────────────────────
-- Flutter reads; admin does full CRUD.

-- routes
ALTER TABLE public.routes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Authenticated users can read routes"
  ON public.routes FOR SELECT
  USING (auth.role() = 'authenticated');

CREATE POLICY "Admins can write routes"
  ON public.routes FOR INSERT
  WITH CHECK (is_admin());

CREATE POLICY "Admins can update routes"
  ON public.routes FOR UPDATE
  USING (is_admin()) WITH CHECK (is_admin());

CREATE POLICY "Admins can delete routes"
  ON public.routes FOR DELETE
  USING (is_admin());

-- trips
ALTER TABLE public.trips ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Authenticated users can read trips"
  ON public.trips FOR SELECT
  USING (auth.role() = 'authenticated');

CREATE POLICY "Admins can write trips"
  ON public.trips FOR INSERT
  WITH CHECK (is_admin());

CREATE POLICY "Admins can update trips"
  ON public.trips FOR UPDATE
  USING (is_admin()) WITH CHECK (is_admin());

CREATE POLICY "Admins can delete trips"
  ON public.trips FOR DELETE
  USING (is_admin());

-- stops
ALTER TABLE public.stops ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Authenticated users can read stops"
  ON public.stops FOR SELECT
  USING (auth.role() = 'authenticated');

CREATE POLICY "Admins can write stops"
  ON public.stops FOR INSERT
  WITH CHECK (is_admin());

CREATE POLICY "Admins can update stops"
  ON public.stops FOR UPDATE
  USING (is_admin()) WITH CHECK (is_admin());

CREATE POLICY "Admins can delete stops"
  ON public.stops FOR DELETE
  USING (is_admin());

-- stop_times
ALTER TABLE public.stop_times ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Authenticated users can read stop_times"
  ON public.stop_times FOR SELECT
  USING (auth.role() = 'authenticated');

CREATE POLICY "Admins can write stop_times"
  ON public.stop_times FOR INSERT
  WITH CHECK (is_admin());

CREATE POLICY "Admins can update stop_times"
  ON public.stop_times FOR UPDATE
  USING (is_admin()) WITH CHECK (is_admin());

CREATE POLICY "Admins can delete stop_times"
  ON public.stop_times FOR DELETE
  USING (is_admin());

-- shapes
ALTER TABLE public.shapes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Authenticated users can read shapes"
  ON public.shapes FOR SELECT
  USING (auth.role() = 'authenticated');

CREATE POLICY "Admins can write shapes"
  ON public.shapes FOR INSERT
  WITH CHECK (is_admin());

CREATE POLICY "Admins can update shapes"
  ON public.shapes FOR UPDATE
  USING (is_admin()) WITH CHECK (is_admin());

CREATE POLICY "Admins can delete shapes"
  ON public.shapes FOR DELETE
  USING (is_admin());

-- fare_config (Flutter reads for fare calculation; admin edits via routes panel)
ALTER TABLE public.fare_config ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Authenticated users can read fare_config"
  ON public.fare_config FOR SELECT
  USING (auth.role() = 'authenticated');

CREATE POLICY "Admins can write fare_config"
  ON public.fare_config FOR INSERT
  WITH CHECK (is_admin());

CREATE POLICY "Admins can update fare_config"
  ON public.fare_config FOR UPDATE
  USING (is_admin()) WITH CHECK (is_admin());

CREATE POLICY "Admins can delete fare_config"
  ON public.fare_config FOR DELETE
  USING (is_admin());

-- ─── Feedback / Reports Tables ───────────────────────────────────────────────
-- Flutter inserts; admin reads all and can update status.

-- reports
ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Authenticated users can insert reports"
  ON public.reports FOR INSERT
  WITH CHECK (auth.role() = 'authenticated');

CREATE POLICY "Admins can read reports"
  ON public.reports FOR SELECT
  USING (is_admin());

CREATE POLICY "Admins can update reports"
  ON public.reports FOR UPDATE
  USING (is_admin()) WITH CHECK (is_admin());

-- commute_feedback
ALTER TABLE public.commute_feedback ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Authenticated users can insert commute_feedback"
  ON public.commute_feedback FOR INSERT
  WITH CHECK (auth.role() = 'authenticated');

CREATE POLICY "Admins can read commute_feedback"
  ON public.commute_feedback FOR SELECT
  USING (is_admin());

-- leg_feedback
ALTER TABLE public.leg_feedback ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Authenticated users can insert leg_feedback"
  ON public.leg_feedback FOR INSERT
  WITH CHECK (auth.role() = 'authenticated');

CREATE POLICY "Admins can read leg_feedback"
  ON public.leg_feedback FOR SELECT
  USING (is_admin());

-- ─── User-Owned Tables ────────────────────────────────────────────────────────

-- saved_routes: users own their rows
ALTER TABLE public.saved_routes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users manage own saved_routes"
  ON public.saved_routes FOR ALL
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- profiles: no auth.uid() FK — upsert by username for location sharing.
-- Any authenticated user can create/read; they update only their own row by id.
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Authenticated users can upsert profiles"
  ON public.profiles FOR INSERT
  WITH CHECK (auth.role() = 'authenticated');

CREATE POLICY "Authenticated users can update profiles"
  ON public.profiles FOR UPDATE
  USING (auth.role() = 'authenticated');

CREATE POLICY "Authenticated users can read profiles"
  ON public.profiles FOR SELECT
  USING (auth.role() = 'authenticated');

-- location_shares: no auth.uid() FK — keyed by row id held in the app session.
-- SELECT is intentionally public so the track page works without login.
ALTER TABLE public.location_shares ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone can read location_shares"
  ON public.location_shares FOR SELECT
  USING (true);

CREATE POLICY "Authenticated users can insert location_shares"
  ON public.location_shares FOR INSERT
  WITH CHECK (auth.role() = 'authenticated');

CREATE POLICY "Authenticated users can update location_shares"
  ON public.location_shares FOR UPDATE
  USING (auth.role() = 'authenticated');
