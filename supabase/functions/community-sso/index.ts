// community-sso — signs a bakeriapp.com user into community.bakeriapp.com.
//
// Called only by bakeriapp.com/community-sso.html (a hidden page the forum loads in an
// iframe). It checks the caller's Bakeri session (their JWT) and returns a single-use
// magic-link token_hash. The forum redeems it with verifyOtp(), which gives the forum
// its OWN session — the Bakeri session's refresh token is never shared or rotated.
//
// No email is sent (generateLink only creates the token).

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.4";

const ALLOWED_ORIGINS = new Set(["https://bakeriapp.com", "https://www.bakeriapp.com"]);
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

function cors(origin: string | null): Record<string, string> {
  return {
    "Access-Control-Allow-Origin": origin && ALLOWED_ORIGINS.has(origin) ? origin : "https://bakeriapp.com",
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

Deno.serve(async (req) => {
  const origin = req.headers.get("Origin");
  const headers = { ...cors(origin), "Content-Type": "application/json", "Cache-Control": "no-store" };
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(origin) });
  const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers });

  if (req.method !== "POST" || !origin || !ALLOWED_ORIGINS.has(origin)) return json({ error: "Forbidden" }, 403);
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return json({ error: "Unauthorized" }, 401);

  try {
    const userClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, { global: { headers: { Authorization: authHeader } } });
    const { data: { user }, error } = await userClient.auth.getUser();
    if (error || !user?.email) return json({ error: "Unauthorized" }, 401);

    const admin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    // Accounts with two-factor on must sign in to the forum themselves (a link session is aal1).
    const { data: factors } = await admin.auth.admin.mfa.listFactors({ userId: user.id });
    if ((factors?.factors ?? []).some((f) => f.status === "verified")) return json({ none: true, reason: "mfa" });

    const { data, error: linkError } = await admin.auth.admin.generateLink({ type: "magiclink", email: user.email });
    const tokenHash = data?.properties?.hashed_token;
    if (linkError || !tokenHash) {
      console.error("community-sso generateLink failed", linkError?.message);
      return json({ error: "Could not sign in" }, 500);
    }
    return json({ token_hash: tokenHash });
  } catch (e) {
    console.error("community-sso error", (e as Error).message);
    return json({ error: "Could not sign in" }, 500);
  }
});
