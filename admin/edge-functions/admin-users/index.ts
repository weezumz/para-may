// @ts-nocheck
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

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

    const body = await req.json();
    const { action, user_id, email, password, user_metadata } = body;

    let result: unknown;

    if (action === 'list') {
      const { data, error } = await adminClient.auth.admin.listUsers({ perPage: 1000 });
      if (error) throw error;
      result = data.users;
    } else if (action === 'create') {
      if (!email || !password) throw new Error('email and password are required');
      const { data, error } = await adminClient.auth.admin.createUser({
        email,
        password,
        user_metadata: user_metadata || {},
        email_confirm: true,
      });
      if (error) throw error;
      result = data.user;
    } else if (action === 'update') {
      if (!user_id) throw new Error('user_id is required');
      const updates: Record<string, unknown> = {};
      if (email) updates.email = email;
      if (user_metadata) updates.user_metadata = user_metadata;
      const { data, error } = await adminClient.auth.admin.updateUserById(user_id, updates);
      if (error) throw error;
      result = data.user;
    } else if (action === 'delete') {
      if (!user_id) throw new Error('user_id is required');
      const { error } = await adminClient.auth.admin.deleteUser(user_id);
      if (error) throw error;
      result = { success: true };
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
