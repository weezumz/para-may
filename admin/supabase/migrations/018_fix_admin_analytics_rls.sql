-- Repair admin analytics after the admin/RLS migration batch.
-- This keeps app writes open while limiting admin reads to admin roles.

CREATE TABLE IF NOT EXISTS public.commute_analytics (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  origin_name text,
  destination_name text,
  route_ids text[] DEFAULT '{}'::text[],
  estimated_duration_minutes integer,
  duration_minutes integer,
  started_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.commute_analytics
  ADD COLUMN IF NOT EXISTS user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS origin_name text,
  ADD COLUMN IF NOT EXISTS destination_name text,
  ADD COLUMN IF NOT EXISTS route_ids text[] DEFAULT '{}'::text[],
  ADD COLUMN IF NOT EXISTS estimated_duration_minutes integer,
  ADD COLUMN IF NOT EXISTS duration_minutes integer,
  ADD COLUMN IF NOT EXISTS started_at timestamptz,
  ADD COLUMN IF NOT EXISTS completed_at timestamptz,
  ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now();

CREATE TABLE IF NOT EXISTS public.report_reviews (
  signal_key text PRIMARY KEY,
  source text,
  source_id text,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'reviewing', 'resolved')),
  notes text,
  updated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_by_email text,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.commute_feedback (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  origin_name text,
  destination_name text,
  is_positive boolean,
  comments text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.leg_feedback (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  route_id text,
  feedback text,
  comment text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  category text NOT NULL,
  description text,
  details text,
  route_id text,
  route_name text,
  status text NOT NULL DEFAULT 'open',
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.commute_feedback
  ADD COLUMN IF NOT EXISTS user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS origin_name text,
  ADD COLUMN IF NOT EXISTS destination_name text,
  ADD COLUMN IF NOT EXISTS is_positive boolean,
  ADD COLUMN IF NOT EXISTS comments text,
  ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now();

ALTER TABLE public.leg_feedback
  ADD COLUMN IF NOT EXISTS user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS route_id text,
  ADD COLUMN IF NOT EXISTS feedback text,
  ADD COLUMN IF NOT EXISTS comment text,
  ADD COLUMN IF NOT EXISTS comments text,
  ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now();

ALTER TABLE public.reports
  ADD COLUMN IF NOT EXISTS user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS category text,
  ADD COLUMN IF NOT EXISTS description text,
  ADD COLUMN IF NOT EXISTS details text,
  ADD COLUMN IF NOT EXISTS route_id text,
  ADD COLUMN IF NOT EXISTS route_name text,
  ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'open',
  ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now();

ALTER TABLE public.commute_analytics ALTER COLUMN user_id DROP NOT NULL;
ALTER TABLE public.commute_feedback ALTER COLUMN user_id DROP NOT NULL;
ALTER TABLE public.leg_feedback ALTER COLUMN user_id DROP NOT NULL;
ALTER TABLE public.reports ALTER COLUMN user_id DROP NOT NULL;

ALTER TABLE public.commute_analytics ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.commute_feedback ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leg_feedback ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.report_reviews ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT ON public.commute_analytics TO anon, authenticated;
GRANT INSERT ON public.commute_feedback TO anon, authenticated;
GRANT INSERT ON public.leg_feedback TO anon, authenticated;
GRANT INSERT ON public.reports TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.report_reviews TO authenticated;

DROP POLICY IF EXISTS "Anyone can insert commute analytics" ON public.commute_analytics;
DROP POLICY IF EXISTS "Users and admin roles can read commute analytics" ON public.commute_analytics;
CREATE POLICY "Anyone can insert commute analytics" ON public.commute_analytics FOR INSERT TO anon, authenticated
  WITH CHECK (user_id IS NULL OR (select auth.uid()) = user_id);
CREATE POLICY "Users and admin roles can read commute analytics" ON public.commute_analytics FOR SELECT TO authenticated
  USING ((select auth.uid()) = user_id OR public.has_admin_role(ARRAY['superadmin', 'admin', 'operator', 'support']::text[]));

DROP POLICY IF EXISTS "Anyone can insert commute feedback" ON public.commute_feedback;
DROP POLICY IF EXISTS "Anyone can read commute_feedback" ON public.commute_feedback;
DROP POLICY IF EXISTS "Public can read commute_feedback" ON public.commute_feedback;
DROP POLICY IF EXISTS "Enable read access for all users" ON public.commute_feedback;
DROP POLICY IF EXISTS "Admin report handlers can read commute_feedback" ON public.commute_feedback;
CREATE POLICY "Anyone can insert commute feedback" ON public.commute_feedback FOR INSERT TO anon, authenticated
  WITH CHECK (user_id IS NULL OR (select auth.uid()) = user_id);
CREATE POLICY "Admin report handlers can read commute_feedback" ON public.commute_feedback FOR SELECT TO authenticated
  USING (public.has_admin_role(ARRAY['superadmin', 'admin', 'operator', 'support']::text[]));

DROP POLICY IF EXISTS "Anyone can insert leg feedback" ON public.leg_feedback;
DROP POLICY IF EXISTS "Anyone can read leg_feedback" ON public.leg_feedback;
DROP POLICY IF EXISTS "Public can read leg_feedback" ON public.leg_feedback;
DROP POLICY IF EXISTS "Enable read access for all users" ON public.leg_feedback;
DROP POLICY IF EXISTS "Admin report handlers can read leg_feedback" ON public.leg_feedback;
CREATE POLICY "Anyone can insert leg feedback" ON public.leg_feedback FOR INSERT TO anon, authenticated
  WITH CHECK (user_id IS NULL OR (select auth.uid()) = user_id);
CREATE POLICY "Admin report handlers can read leg_feedback" ON public.leg_feedback FOR SELECT TO authenticated
  USING (public.has_admin_role(ARRAY['superadmin', 'admin', 'operator', 'support']::text[]));

DROP POLICY IF EXISTS "Anyone can insert reports" ON public.reports;
DROP POLICY IF EXISTS "Anyone can read reports" ON public.reports;
DROP POLICY IF EXISTS "Public can read reports" ON public.reports;
DROP POLICY IF EXISTS "Enable read access for all users" ON public.reports;
DROP POLICY IF EXISTS "Admin report handlers can read reports" ON public.reports;
DROP POLICY IF EXISTS "Admin report handlers can update reports" ON public.reports;
CREATE POLICY "Anyone can insert reports" ON public.reports FOR INSERT TO anon, authenticated
  WITH CHECK (user_id IS NULL OR (select auth.uid()) = user_id);
CREATE POLICY "Admin report handlers can read reports" ON public.reports FOR SELECT TO authenticated
  USING (public.has_admin_role(ARRAY['superadmin', 'admin', 'operator', 'support']::text[]));
CREATE POLICY "Admin report handlers can update reports" ON public.reports FOR UPDATE TO authenticated
  USING (public.has_admin_role(ARRAY['superadmin', 'admin', 'operator', 'support']::text[]))
  WITH CHECK (public.has_admin_role(ARRAY['superadmin', 'admin', 'operator', 'support']::text[]));

DROP POLICY IF EXISTS "Admin report handlers can read report reviews" ON public.report_reviews;
DROP POLICY IF EXISTS "Admin report handlers can write report reviews" ON public.report_reviews;
CREATE POLICY "Admin report handlers can read report reviews" ON public.report_reviews FOR SELECT TO authenticated
  USING (public.has_admin_role(ARRAY['superadmin', 'admin', 'operator', 'support']::text[]));
CREATE POLICY "Admin report handlers can write report reviews" ON public.report_reviews FOR ALL TO authenticated
  USING (public.has_admin_role(ARRAY['superadmin', 'admin', 'operator', 'support']::text[]))
  WITH CHECK (public.has_admin_role(ARRAY['superadmin', 'admin', 'operator', 'support']::text[]));

CREATE INDEX IF NOT EXISTS commute_analytics_completed_at_idx ON public.commute_analytics(completed_at DESC);
CREATE INDEX IF NOT EXISTS commute_analytics_user_id_idx ON public.commute_analytics(user_id);
CREATE INDEX IF NOT EXISTS report_reviews_updated_at_idx ON public.report_reviews(updated_at DESC);
