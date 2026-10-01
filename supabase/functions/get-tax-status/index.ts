// get-tax-status
// The app's Profile & Settings → Business → Sales Tax row. Reads the
// vendor's live Stripe Tax status from their own connected account (head
// office + registrations they set up in their Stripe dashboard), and syncs
// profiles.is_gst_registered ("collects sales tax") so the storefront knows
// whether to mention tax at all.
//
// Auth: the vendor's own session JWT.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { getTaxStatus, syncCollectsTax } from "../_shared/tax.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

// Standard accounts sign in to their own Stripe dashboard; this lands them
// straight on its tax settings page.
const STRIPE_TAX_SETTINGS_URL = "https://dashboard.stripe.com/settings/tax";

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Headers": "authorization, apikey, content-type",
      },
    });
  }

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return json({ error: "Unauthorized" }, 401);
  const userClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: { user } } = await userClient.auth.getUser();
  if (!user) return json({ error: "Unauthorized" }, 401);

  const db = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
  const { data: profile } = await db
    .from("profiles")
    .select("stripe_connect_account_id, stripe_connect_onboarding_complete, is_gst_registered")
    .eq("id", user.id)
    .single();

  if (!profile?.stripe_connect_account_id || !profile.stripe_connect_onboarding_complete) {
    return json({ stripe_connected: false, collects_tax: false, settings_url: STRIPE_TAX_SETTINGS_URL });
  }

  try {
    const status = await getTaxStatus(profile.stripe_connect_account_id);
    await syncCollectsTax(db, profile.stripe_connect_account_id, status.active, profile.is_gst_registered);
    return json({
      stripe_connected: true,
      collects_tax: status.active,
      status: status.status,
      missing_fields: status.missingFields,
      registrations: status.registrations.filter((r) => r.status === "active"),
      settings_url: STRIPE_TAX_SETTINGS_URL,
    });
  } catch (err) {
    console.error("get-tax-status failed", err);
    return json({ error: "Couldn't load your tax settings from Stripe. Try again shortly." }, 502);
  }
});
