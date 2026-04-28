-- Stores FCM device tokens for each user.
-- The Flutter app inserts/upserts a row here when it starts.

CREATE TABLE IF NOT EXISTS public.user_push_tokens (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  fcm_token   text NOT NULL,
  platform    text,                        -- 'android' | 'ios'
  created_at  timestamptz DEFAULT now(),
  updated_at  timestamptz DEFAULT now(),
  UNIQUE (user_id, fcm_token)
);

-- Users can only read/write their own token.
ALTER TABLE public.user_push_tokens ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users manage own token"
  ON public.user_push_tokens
  FOR ALL
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- Stores sent notification history (written by the Edge Function via service role).
CREATE TABLE IF NOT EXISTS public.notifications (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title          text NOT NULL,
  body           text NOT NULL,
  target_user_id uuid,                     -- null = sent to all users
  sent_count     integer DEFAULT 0,
  sent_at        timestamptz DEFAULT now()
);

-- Only the service role (Edge Function) writes; admins can read via their JWT.
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Authenticated can read notifications"
  ON public.notifications
  FOR SELECT
  USING (auth.role() = 'authenticated');
