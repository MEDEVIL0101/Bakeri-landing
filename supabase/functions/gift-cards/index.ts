// Gift cards for the signed-in vendor (2026-12-26).
//
//   POST { action: "issue", amount_cents, recipient_name, recipient_email, message?, expires_at? }
//        → creates store credit (source 'issued') and emails it to the recipient.
//   POST { action: "preview", amount_cents, credit_type, recipient_name, message?, expires_at? }
//        → the exact email that "issue" would send (code shown as a sample).
//   POST { action: "resend", gift_card_id, email? }
//        → emails a card again (optionally to a corrected address).
//
// Cards are spent at storefront checkout (create-payment-intent + finalize-*,
// _shared/giftCards.ts). Voiding is the gift_card_void RPC, called directly.

import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { currencyForCountry } from "../_shared/currency.ts";
import { customerEmailIdentity } from "../_shared/senderIdentity.ts";
import { sendEmail } from "../_shared/resend.ts";
import { giftCardEmail } from "../_shared/giftCardEmail.ts";
import { vendorOnBasic } from "../_shared/vendorPlan.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, content-type, apikey, x-client-info",
};
function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json", ...CORS } });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return json({ error: "Unauthorized" }, 401);
  const anon = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, { global: { headers: { Authorization: authHeader } } });
  const { data: { user } } = await anon.auth.getUser();
  if (!user) return json({ error: "Unauthorized" }, 401);
  const db = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid request." }, 400); }
  const action = String(body.action ?? "");

  const { data: shop } = await db.from("profiles")
    .select("business_name, user_name, email, profile_slug, country").eq("id", user.id).single();
  const shopName = shop?.business_name?.trim() || shop?.user_name?.trim() || "Our shop";
  const shopUrl = shop?.profile_slug
    ? `https://bakeriapp.com/${encodeURIComponent(shop.profile_slug)}`
    : `https://bakeriapp.com/baker/index.html?id=${user.id}`;

  // deno-lint-ignore no-explicit-any
  async function emailCard(card: any, to: string): Promise<{ ok: boolean; error?: string }> {
    const { subject, html } = giftCardEmail({
      shopName, shopUrl, code: card.code, balanceCents: card.balance_cents, initialCents: card.initial_cents,
      currency: card.currency, creditType: card.credit_type, recipientName: card.recipient_name, message: card.message,
      fromName: card.source === "purchased" ? card.purchaser_name : null, expiresAt: card.expires_at,
    });
    const identity = await customerEmailIdentity(db, user!.id, shopName, shop?.email);
    const res = await sendEmail({ ...identity, to, subject, html });
    if (res.ok) await db.from("gift_cards").update({ last_emailed_at: new Date().toISOString() }).eq("id", card.id);
    return res;
  }

  const creditType = body.credit_type === "store_credit" ? "store_credit" : "gift_card";

  if (action === "preview") {
    const cents = Math.round(Number(body.amount_cents));
    const expiresRaw = String(body.expires_at ?? "").trim();
    const { subject, html } = giftCardEmail({
      shopName, shopUrl, code: "ABCD-EFGH-JKLM", balanceCents: cents > 0 ? cents : 0, initialCents: cents > 0 ? cents : 0,
      currency: currencyForCountry(shop?.country), creditType,
      recipientName: String(body.recipient_name ?? "").trim().slice(0, 120) || null,
      message: String(body.message ?? "").trim().slice(0, 500) || null,
      expiresAt: creditType === "store_credit" && expiresRaw && Number.isFinite(Date.parse(expiresRaw)) ? new Date(expiresRaw).toISOString() : null,
    });
    const identity = await customerEmailIdentity(db, user.id, shopName, shop?.email);
    return json({ subject, html, from: identity.from, reply_to: identity.reply_to ?? null });
  }

  if (action === "issue") {
    const cents = Math.round(Number(body.amount_cents));
    const name = String(body.recipient_name ?? "").trim().slice(0, 120);
    const email = String(body.recipient_email ?? "").trim().toLowerCase();
    const message = String(body.message ?? "").trim().slice(0, 500);
    const expiresRaw = String(body.expires_at ?? "").trim();
    if (!Number.isInteger(cents) || cents < 100 || cents > 200000) return json({ error: "Enter an amount from $1 to $2,000." }, 400);
    if (!EMAIL_RE.test(email)) return json({ error: "Enter the email address to send it to." }, 400);
    let expiresAt: string | null = null;
    if (expiresRaw && creditType === "store_credit") {
      const t = Date.parse(expiresRaw);
      if (!Number.isFinite(t) || t <= Date.now()) return json({ error: "Pick an expiry date in the future, or leave it blank." }, 400);
      expiresAt = new Date(t).toISOString();
    }
    if (await vendorOnBasic(db, user.id)) {
      return json({ error: "Gift cards are spent at checkout, which your plan doesn't include. Upgrade to Creator to use them." }, 400);
    }
    const { data: card, error } = await db.rpc("gift_card_issue", {
      p_user: user.id, p_cents: cents, p_source: "issued", p_currency: currencyForCountry(shop?.country),
      p_recipient_name: name, p_recipient_email: email, p_message: message, p_expires_at: expiresAt,
      p_credit_type: creditType,
    });
    if (error || !card) return json({ error: error?.message ?? "Couldn't create the gift card." }, 400);
    const sent = await emailCard(card, email);
    if (!sent.ok) console.error("gift card email failed:", sent.error);
    return json({ gift_card: { ...card, last_emailed_at: sent.ok ? new Date().toISOString() : null }, emailed: sent.ok });
  }

  if (action === "resend") {
    const id = String(body.gift_card_id ?? "");
    const { data: card } = await db.from("gift_cards").select("*").eq("id", id).eq("user_id", user.id).maybeSingle();
    if (!card) return json({ error: "Gift card not found." }, 404);
    if (card.voided_at) return json({ error: "This gift card was cancelled." }, 400);
    const to = String(body.email ?? card.recipient_email ?? card.purchaser_email ?? "").trim().toLowerCase();
    if (!EMAIL_RE.test(to)) return json({ error: "Enter the email address to send it to." }, 400);
    if (to !== card.recipient_email) {
      await db.from("gift_cards").update({ recipient_email: to, updated_at: new Date().toISOString() }).eq("id", card.id);
    }
    const sent = await emailCard({ ...card, recipient_email: to }, to);
    if (!sent.ok) return json({ error: "The email didn't send — please try again." }, 502);
    return json({ ok: true });
  }

  return json({ error: "Unknown action." }, 400);
});
