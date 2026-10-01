import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { getStripeClient } from "../_shared/stripe.ts";

// Sends Stripe's receipt for a completed Tap to Pay charge (2026-10-01).
// The customer confirms "Send receipt to x?" (or types a different
// address) on the vendor's phone AFTER paying, so receipt_email can't be
// set at create-terminal-payment-intent time — instead it's set here on
// the already-succeeded PaymentIntent, which makes Stripe send the
// receipt (branded as the baker's connected account, since it's a direct
// charge). Live mode only — Stripe never sends receipt emails in test mode.
//
// Baker-JWT authenticated; the PaymentIntent must carry this baker's id in
// metadata (set by create-terminal-payment-intent) so one baker can't
// trigger receipts on another's charges.

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const stripe = getStripeClient();

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
  });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Headers": "authorization, content-type",
      },
    });
  }

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return json({ error: "Unauthorized" }, 401);

  const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
  const anonClient = createClient(SUPABASE_URL, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: { user }, error: authErr } = await anonClient.auth.getUser();
  if (authErr || !user) return json({ error: "Unauthorized" }, 401);

  try {
    const { payment_intent_id, email: rawEmail } = await req.json();
    const email = typeof rawEmail === "string" ? rawEmail.trim() : "";
    if (typeof payment_intent_id !== "string" || !payment_intent_id.startsWith("pi_")) {
      throw new Error("Invalid payment");
    }
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
      throw new Error("That email doesn't look right");
    }

    const { data: baker } = await supabase
      .from("profiles")
      .select("stripe_connect_account_id")
      .eq("id", user.id)
      .single();
    if (!baker?.stripe_connect_account_id) throw new Error("Stripe isn't set up");
    const stripeAccount = baker.stripe_connect_account_id;

    const intent = await stripe.paymentIntents.retrieve(payment_intent_id, { stripeAccount });
    if (intent.metadata?.baker_id !== user.id) throw new Error("Forbidden");
    if (intent.status !== "succeeded") throw new Error("This payment didn't go through");

    await stripe.paymentIntents.update(payment_intent_id, { receipt_email: email }, { stripeAccount });
    return json({ sent: true });
  } catch (err: unknown) {
    return json({ error: err instanceof Error ? err.message : String(err) }, 500);
  }
});
