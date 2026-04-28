-- Tracks completed commutes for the Analytics → Daily/Hourly Travel Time charts.
-- The Flutter app inserts a row when the user completes a commute.

CREATE TABLE IF NOT EXISTS public.commute_analytics (
  id                          uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id                     uuid        REFERENCES auth.users(id) ON DELETE SET NULL,
  origin_name                 text,
  destination_name            text,
  estimated_duration_minutes  numeric,
  duration_minutes            numeric,
  route_ids                   text[],
  started_at                  timestamptz,
  completed_at                timestamptz DEFAULT now(),
  created_at                  timestamptz DEFAULT now()
);

ALTER TABLE public.commute_analytics ENABLE ROW LEVEL SECURITY;

-- Users can log their own commutes
CREATE POLICY "Users can insert own commute analytics"
  ON public.commute_analytics FOR INSERT
  WITH CHECK (auth.uid() = user_id);

-- Users can read their own; admins can read all
CREATE POLICY "Users and admins can read commute analytics"
  ON public.commute_analytics FOR SELECT
  USING (auth.uid() = user_id OR is_admin());
