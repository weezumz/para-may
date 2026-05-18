// @ts-nocheck
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const ADMIN_ORIGIN = Deno.env.get('ADMIN_ORIGIN') || '';
const corsHeaders = {
  'Access-Control-Allow-Origin': ADMIN_ORIGIN || '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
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
    throw new Error('Forbidden: this account is not allowed to manage admin users.');
  }
  return role;
}

function metadataRole(metadata: Record<string, unknown> | undefined): string {
  return String(metadata?.role || '').toLowerCase();
}

function adminPanelRole(role: string): AdminRole | null {
  return roleNames.includes(role as AdminRole) ? role as AdminRole : null;
}

async function syncAdminRole(
  adminClient: ReturnType<typeof createClient>,
  email: string | undefined,
  role: string,
) {
  const normalized = (email || '').trim().toLowerCase();
  if (!normalized) return;
  const adminRole = adminPanelRole(role);
  try {
    if (adminRole) {
      await adminClient
        .from('admin_roles')
        .upsert({ email: normalized, role: adminRole, updated_at: new Date().toISOString() }, { onConflict: 'email' });
      return;
    }
    await adminClient.from('admin_roles').delete().eq('email', normalized);
  } catch {
    // The setup migration may not be installed yet. User auth changes should still succeed.
  }
}

async function audit(
  adminClient: ReturnType<typeof createClient>,
  actor: { id?: string; email?: string },
  actorRole: string,
  action: string,
  targetType: string,
  targetId: string,
  metadata: Record<string, unknown> = {},
) {
  try {
    await adminClient.from('admin_audit_logs').insert({
      actor_id: actor.id || null,
      actor_email: actor.email || null,
      actor_role: actorRole,
      action,
      target_type: targetType,
      target_id: targetId,
      metadata,
      created_at: new Date().toISOString(),
    });
  } catch {
    // Audit table may not be installed yet; do not break the admin action.
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    // Verify caller is authenticated
    const authHeader = req.headers.get('Authorization');
    if (!authHeader) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), {
        status: 401, headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }

    // Build service-role admin client
    const adminClient = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
      { auth: { autoRefreshToken: false, persistSession: false } },
    );

    // Verify caller is a valid Supabase user (prevents unauthenticated calls)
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
    const callerRole = await assertAdminRole(adminClient, user.email, ['superadmin', 'admin'], user.app_metadata);

    const body = await req.json();
    const { action, user_id, email, password, user_metadata } = body;

    let result: unknown;

    if (action === 'list') {
      const { data, error } = await adminClient.auth.admin.listUsers({ perPage: 1000 });
      if (error) throw error;
      result = data.users;
    } else if (action === 'create') {
      if (!email || !password) throw new Error('email and password are required');
      const requestedRole = metadataRole(user_metadata);
      if (callerRole !== 'superadmin' && ['superadmin', 'admin'].includes(requestedRole)) {
        throw new Error('Only a superadmin can create admin or superadmin users.');
      }
      const { data, error } = await adminClient.auth.admin.createUser({
        email,
        password,
        user_metadata: user_metadata || {},
        app_metadata: requestedRole ? { role: requestedRole } : undefined,
        email_confirm: true,
      });
      if (error) throw error;
      result = data.user;
      await syncAdminRole(adminClient, data.user?.email || email, requestedRole || 'user');
      await audit(adminClient, user, callerRole, 'user.create', 'user', data.user?.id || email, { email, role: requestedRole || 'user' });
    } else if (action === 'update') {
      if (!user_id) throw new Error('user_id is required');
      const { data: target, error: targetErr } = await adminClient.auth.admin.getUserById(user_id);
      if (targetErr) throw targetErr;
      const targetUser = target.user;
      if (callerRole !== 'superadmin') {
        const targetRole = metadataRole(targetUser?.user_metadata) || metadataRole(targetUser?.app_metadata);
        const requestedRole = metadataRole(user_metadata);
        if (['superadmin', 'admin'].includes(targetRole) || ['superadmin', 'admin'].includes(requestedRole)) {
          throw new Error('Only a superadmin can update admin or superadmin users.');
        }
      }
      const updates: Record<string, unknown> = {};
      if (email) updates.email = email;
      const requestedRole = metadataRole(user_metadata);
      if (user_metadata) {
        updates.user_metadata = user_metadata;
        if (requestedRole) {
          updates.app_metadata = { ...(targetUser?.app_metadata || {}), role: requestedRole };
        }
      }
      const { data, error } = await adminClient.auth.admin.updateUserById(user_id, updates);
      if (error) throw error;
      result = data.user;
      if (email && targetUser?.email && email.toLowerCase() !== targetUser.email.toLowerCase()) {
        await adminClient.from('admin_roles').delete().eq('email', targetUser.email.toLowerCase());
      }
      if (user_metadata) {
        await syncAdminRole(adminClient, data.user?.email || email || targetUser?.email, requestedRole || 'user');
      }
      await audit(adminClient, user, callerRole, 'user.update', 'user', user_id, { email, role: metadataRole(user_metadata) || undefined });
    } else if (action === 'delete') {
      if (!user_id) throw new Error('user_id is required');
      if (user_id === user.id) throw new Error('You cannot delete your own admin account.');
      const { data: target, error: targetErr } = await adminClient.auth.admin.getUserById(user_id);
      if (targetErr) throw targetErr;
      const targetRole = metadataRole(target.user?.user_metadata) || metadataRole(target.user?.app_metadata);
      if (callerRole !== 'superadmin') {
        if (['superadmin', 'admin'].includes(targetRole)) {
          throw new Error('Only a superadmin can delete admin or superadmin users.');
        }
      }
      // Prevent deleting the last superadmin
      if (targetRole === 'superadmin') {
        const { data: allUsers } = await adminClient.auth.admin.listUsers({ perPage: 1000 });
        const superadminCount = (allUsers?.users || []).filter((u) => {
          const r = metadataRole(u.user_metadata) || metadataRole(u.app_metadata);
          return r === 'superadmin';
        }).length;
        if (superadminCount <= 1) {
          throw new Error('Cannot delete the last superadmin account.');
        }
      }
      const { error } = await adminClient.auth.admin.deleteUser(user_id);
      if (error) throw error;
      result = { success: true };
      await syncAdminRole(adminClient, target.user?.email, 'user');
      await audit(adminClient, user, callerRole, 'user.delete', 'user', user_id);
    } else {
      throw new Error(`Unknown action: ${action}`);
    }

    return new Response(JSON.stringify(result), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    return new Response(JSON.stringify({ error: message }), {
      status: 400, headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  }
});
