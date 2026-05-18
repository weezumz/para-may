// @ts-nocheck
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const ADMIN_ORIGIN = Deno.env.get('ADMIN_ORIGIN') || '';
const corsHeaders = {
  'Access-Control-Allow-Origin': ADMIN_ORIGIN || '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

const roleNames = ['superadmin', 'admin', 'operator', 'support'] as const;
type AdminRole = typeof roleNames[number];

function parseEmailList(value: string | undefined): string[] {
  return (value || '')
    .split(',')
    .map((email) => email.trim().toLowerCase())
    .filter(Boolean);
}

function loadAdminRoles(): Record<AdminRole, string[]> {
  const roles: Record<AdminRole, string[]> = {
    superadmin: [],
    admin: [],
    operator: [],
    support: [],
  };

  const json = Deno.env.get('PARA_ADMIN_ROLES');
  if (json) {
    try {
      const parsed = JSON.parse(json);
      for (const role of roleNames) {
        const raw = parsed[role];
        roles[role] = Array.isArray(raw) ? raw.map(String).map((e) => e.toLowerCase()) : parseEmailList(raw);
      }
    } catch {
      // Fall back to comma-separated env vars below.
    }
  }

  roles.superadmin = roles.superadmin.length
    ? roles.superadmin
    : parseEmailList(Deno.env.get('PARA_SUPERADMIN_EMAILS') || Deno.env.get('ADMIN_EMAILS'));
  roles.admin = roles.admin.length ? roles.admin : parseEmailList(Deno.env.get('PARA_ADMIN_EMAILS'));
  roles.operator = roles.operator.length ? roles.operator : parseEmailList(Deno.env.get('PARA_OPERATOR_EMAILS'));
  roles.support = roles.support.length ? roles.support : parseEmailList(Deno.env.get('PARA_SUPPORT_EMAILS'));
  return roles;
}

function roleForEmail(email: string | undefined): AdminRole | null {
  const normalized = (email || '').trim().toLowerCase();
  if (!normalized) return null;
  const roles = loadAdminRoles();
  for (const role of roleNames) {
    if (roles[role].includes(normalized)) return role;
  }
  return null;
}

function metadataRole(metadata: Record<string, unknown> | undefined): string {
  return String(metadata?.role || '').toLowerCase();
}

function adminPanelRole(role: string): AdminRole | null {
  return roleNames.includes(role as AdminRole) ? role as AdminRole : null;
}

async function resolveRole(
  adminClient: ReturnType<typeof createClient>,
  email: string | undefined,
  appMetadata?: Record<string, unknown>,
): Promise<AdminRole | null> {
  const configured = roleForEmail(email);
  if (configured) return configured;
  const metadataRoleValue = adminPanelRole(metadataRole(appMetadata));
  if (metadataRoleValue) return metadataRoleValue;
  const normalized = (email || '').trim().toLowerCase();
  if (!normalized) return null;
  try {
    const { data, error } = await adminClient
      .from('admin_roles')
      .select('role')
      .eq('email', normalized)
      .maybeSingle();
    if (error) throw error;
    return (data?.role || null) as AdminRole | null;
  } catch {
    return null;
  }
}

async function assertAdminRole(
  adminClient: ReturnType<typeof createClient>,
  email: string | undefined,
  allowed: AdminRole[],
  appMetadata?: Record<string, unknown>,
): Promise<AdminRole> {
  const role = await resolveRole(adminClient, email, appMetadata);
  if (!role || !allowed.includes(role)) {
    throw new Error('Forbidden: this account is not allowed to send notifications.');
  }
  return role;
}

interface ServiceAccount {
  client_email: string;
  private_key: string;
  project_id: string;
}

function toBase64Url(data: Uint8Array): string {
  return btoa(String.fromCharCode(...data))
    .replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
}

// Generate a short-lived OAuth2 access token using the Firebase service account.
// Uses the native Web Crypto API — no external dependencies needed.
async function getFCMAccessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = toBase64Url(new TextEncoder().encode(JSON.stringify({ alg: 'RS256', typ: 'JWT' })));
  const claim = toBase64Url(new TextEncoder().encode(JSON.stringify({
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  })));

  const signingInput = `${header}.${claim}`;

  const pem = sa.private_key
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s/g, '');

  const keyData = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const cryptoKey = await crypto.subtle.importKey(
    'pkcs8',
    keyData,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );

  const sig = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    cryptoKey,
    new TextEncoder().encode(signingInput),
  );

  const jwt = `${signingInput}.${toBase64Url(new Uint8Array(sig))}`;

  const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: `grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=${jwt}`,
  });

  const tokenJson = await tokenRes.json();
  if (!tokenJson.access_token) {
    throw new Error(`Failed to get FCM access token: ${JSON.stringify(tokenJson)}`);
  }
  return tokenJson.access_token;
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    // Verify caller has a valid Supabase session
    const authHeader = req.headers.get('Authorization');
    if (!authHeader) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), {
        status: 401, headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }

    const callerClient = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_ANON_KEY')!,
    );
    const { data: { user }, error: authErr } = await callerClient.auth.getUser(
      authHeader.replace('Bearer ', ''),
    );
    if (authErr || !user) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), {
        status: 401, headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }
    const adminClient = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
      { auth: { autoRefreshToken: false, persistSession: false } },
    );
    const callerRole = await assertAdminRole(adminClient, user.email, ['superadmin', 'admin'], user.app_metadata);

    const { title, body, target_user_id } = await req.json();
    if (!title || !body) throw new Error('title and body are required');

    // Load service account — store full JSON string as FIREBASE_SERVICE_ACCOUNT_KEY secret
    const serviceAccountJson = Deno.env.get('FIREBASE_SERVICE_ACCOUNT_KEY');
    if (!serviceAccountJson) {
      throw new Error(
        'FIREBASE_SERVICE_ACCOUNT_KEY secret is not set. ' +
        'Download your Firebase service account JSON from Firebase Console → Project Settings → Service Accounts, ' +
        'then add it as a Supabase Edge Function secret.',
      );
    }

    const serviceAccount: ServiceAccount = JSON.parse(serviceAccountJson);
    const accessToken = await getFCMAccessToken(serviceAccount);
    const fcmUrl = `https://fcm.googleapis.com/v1/projects/${serviceAccount.project_id}/messages:send`;

    // Fetch registered device tokens
    let query = adminClient.from('user_push_tokens').select('fcm_token, user_id');
    if (target_user_id) query = query.eq('user_id', target_user_id);
    const { data: tokens, error: tokensErr } = await query;
    if (tokensErr) throw tokensErr;

    let sentCount = 0;
    const invalidTokens: string[] = [];
    const failedTokens: string[] = [];

    for (const { fcm_token } of tokens || []) {
      if (!fcm_token) continue;
      const res = await fetch(fcmUrl, {
        method: 'POST',
        headers: {
          'Authorization': `Bearer ${accessToken}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          message: {
            token: fcm_token,
            notification: { title, body },
          },
        }),
      });

      if (res.ok) {
        sentCount++;
      } else {
        const errText = await res.text();
        console.error('FCM send failed for token', fcm_token, errText);
        // FCM returns UNREGISTERED or INVALID_ARGUMENT for stale/bad tokens — clean them up
        if (errText.includes('UNREGISTERED') || errText.includes('INVALID_ARGUMENT')) {
          invalidTokens.push(fcm_token);
        } else {
          failedTokens.push(fcm_token);
        }
      }
    }

    // Remove invalid/expired tokens so they don't accumulate
    if (invalidTokens.length) {
      await adminClient.from('user_push_tokens').delete().in('fcm_token', invalidTokens);
    }

    // Record in notification history
    await adminClient.from('notifications').insert({
      title,
      body,
      target_user_id: target_user_id || null,
      sent_count: sentCount,
      failed_count: failedTokens.length + invalidTokens.length,
      sent_at: new Date().toISOString(),
    });

    try {
      await adminClient.from('admin_audit_logs').insert({
        actor_id: user.id,
        actor_email: user.email,
        actor_role: callerRole,
        action: 'notification.send',
        target_type: 'notification',
        target_id: target_user_id || 'all',
        metadata: { title, target_user_id: target_user_id || null, sent: sentCount, failed: failedTokens.length },
        created_at: new Date().toISOString(),
      });
    } catch {
      // Audit table may not be installed yet; do not break notification sending.
    }

    return new Response(
      JSON.stringify({ sent: sentCount, failed: failedTokens.length, total: (tokens || []).length }),
      { headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
    );
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    return new Response(JSON.stringify({ error: message }), {
      status: 400, headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  }
});
