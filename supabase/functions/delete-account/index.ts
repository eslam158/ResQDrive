// Supabase Edge Function: delete-account
//
// Deletes ONLY the authenticated caller's auth user. The `on delete cascade`
// foreign keys on every public table then remove that user's rows.
//
// Security rules:
//  * The caller must send a valid Supabase JWT in `Authorization: Bearer <jwt>`.
//  * The service-role key is read from the function's server environment only.
//    It is never returned, logged, or included in the response.
//  * The app only ever holds the anon key + the user's JWT.
//
// Responses:
//  200 { ok: true }                 account deleted (or already gone)
//  401 { error: "unauthorized" }    missing / invalid / expired JWT
//  405 { error: "method_not_allowed" }
//  500 { error: "server_misconfigured" | "delete_failed" }

import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, DELETE, OPTIONS",
  "Access-Control-Max-Age": "86400",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request): Promise<Response> => {
  // CORS preflight. Never touches the database.
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders });
  }

  if (req.method !== "POST" && req.method !== "DELETE") {
    return json({ error: "method_not_allowed" }, 405);
  }

  // Hosted Supabase injects these automatically. They must never be committed
  // to the repo or shipped in the Flutter app.
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

  if (!supabaseUrl || !supabaseAnonKey || !serviceRoleKey) {
    return json({ error: "server_misconfigured" }, 500);
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const [scheme, token] = authHeader.trim().split(/\s+/);

  if (scheme?.toLowerCase() !== "bearer" || !token) {
    return json({ error: "unauthorized" }, 401);
  }

  // 1) Verify the caller's JWT and resolve the user id from the token, not
  //    from the request body. A caller can therefore only delete himself.
  const userClient = createClient(supabaseUrl, supabaseAnonKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const {
    data: { user },
    error: userError,
  } = await userClient.auth.getUser(token);

  if (userError || !user) {
    return json({ error: "unauthorized" }, 401);
  }

  // 2) Delete the auth user with the admin API. Cascades clean up all rows.
  //    Only the service-role key is used here, and only on the server.
  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { error: deleteError } = await adminClient.auth.admin.deleteUser(
    user.id,
  );

  if (deleteError) {
    // Idempotent success: the token was valid but the user was already gone.
    const alreadyGone =
      deleteError.status === 404 || /not\s*found/i.test(deleteError.message);
    if (!alreadyGone) {
      // Do not echo the upstream message: it may contain internal details.
      return json({ error: "delete_failed" }, 500);
    }
  }

  return json({ ok: true }, 200);
});
