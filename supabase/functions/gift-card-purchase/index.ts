// Buying a gift card from a shop's storefront (gift cards phase 2, 2026-12-26).
//
//   POST { action: "intent", listing_id, amount_cents }
//        → a PaymentIntent on the shop's connected account for that amount.
//          The amount must be one the shop offers, or — when the shop allows
//          it — any amount from $10 to $2,000.
//   POST { action: "finalize", payment_intent_id, listing_id, purchaser_name,
//          purchaser_email, for_self, recipient_name, recipient_email, message }
//        → once Stripe says it's paid: records the order, issues the gift card
//          (source 'purchased', never expires) and emails it to the recipient
//          (and a copy to the buyer when it's for someone else).
//
// Separate from finalize-guest-digital-order on purpose: a gift card has no
// file, can't be discounted, and can't be paid with another gift card.
// Bakeri's normal fee applies to the purchase; when the card is later spent,
// no fee is taken on the gift card part (_shared/giftCards.ts).

import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { getStripeClient } from "../_shared/stripe.ts";
import { vendorFeeRate, vendorOnBasic, vendorPlanPaused } from "../_shared/vendorPlan.ts";
import { currencyForCountry } from "../_shared/currency.ts";
import { friendlyStripeError } from "../_shared/stripeErrors.ts";
import { readDirectChargeSettlement } from "../_shared/settlement.ts";
import { sendBakerOrderEmail } from "../_shared/bakerOrderEmail.ts";
import { resolveBakerEmail } from "../_shared/bakerEmail.ts";
import { logNotification } from "../_shared/notificationLog.ts";
import { postWithRetry } from "../_shared/postWithRetry.ts";
import { customerEmailIdentity } from "../_shared/senderIdentity.ts";
import { sendEmail } from "../_shared/resend.ts";
import { giftCardEmail } from "../_shared/giftCardEmail.ts";
import { bakeriEmailHtml, escapeHtml } from "../_shared/emailBase.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const WEBHOOK_SECRET = Deno.env.get("BAKERI_WEBHOOK_SECRET")!;
const stripe = getStripeClient();
const EMAIL_RE = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/;
const GIFT_MIN_CENTS = 1000;
const GIFT_MAX_CENTS = 200000;

const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type" };
function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json", ...CORS } });
}
const money = (c: number) => `$${(c / 100).toFixed(2)}`;

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid request." }, 400); }
  const db = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
  const action = String(body.action ?? "");
  const listingId = String(body.listing_id ?? "").trim();

  const { data: listing } = await db.from("menu_items")
    .select("id, user_id, name, listing_kind, is_gift_card, is_listed_in_marketplace, deleted_at, gift_card_amounts, gift_card_allow_custom")
    .eq("id", listingId).maybeSingle();
  if (!listing || !listing.is_gift_card || listing.listing_kind !== "digital") return json({ error: "This gift card isn't available." }, 400);
  const shopId = listing.user_id as string;
  const { data: shop } = await db.from("profiles")
    .select("business_name, user_name, email, profile_slug, country, stripe_connect_account_id, stripe_connect_onboarding_complete")
    .eq("id", shopId).single();
  const shopName = shop?.business_name?.trim() || shop?.user_name?.trim() || "This shop";
  const account = shop?.stripe_connect_account_id as string | null;

  if (action === "intent") {
    if (!listing.is_listed_in_marketplace || listing.deleted_at) return json({ error: "This gift card isn't available right now." }, 400);
    const cents = Math.round(Number(body.amount_cents));
    const offered = ((listing.gift_card_amounts ?? []) as number[]).map((a) => Math.round(Number(a) * 100));
    const ok = Number.isInteger(cents) && (offered.includes(cents) ||
      (listing.gift_card_allow_custom && cents >= GIFT_MIN_CENTS && cents <= GIFT_MAX_CENTS));
    if (!ok) {
      return json({ error: listing.gift_card_allow_custom ? "Choose an amount from $10 to $2,000." : "Choose one of the amounts shown." }, 400);
    }
    if (!account || !shop?.stripe_connect_onboarding_complete) return json({ error: `${shopName} hasn't finished setting up payments yet. Check back soon!` }, 400);
    if (await vendorPlanPaused(db, shopId)) return json({ error: `${shopName} isn't taking orders right now.` }, 400);
    if (await vendorOnBasic(db, shopId)) return json({ error: "This shop takes payment directly, not by card through Bakeri." }, 400);
    const fee = Math.round(cents * await vendorFeeRate(db, shopId));
    try {
      const intent = await stripe.paymentIntents.create({
        amount: cents,
        currency: currencyForCountry(shop?.country),
        capture_method: "automatic",
        automatic_payment_methods: { enabled: true },
        application_fee_amount: fee,
        metadata: { kind: "gift_card_purchase", menu_item_id: listing.id, amount_cents: String(cents), platform_fee_cents: String(fee), baker_ids: shopId },
      }, { stripeAccount: account });
      return json({ payment_intent_id: intent.id, client_secret: intent.client_secret, amount_cents: cents, stripe_connect_account_id: account });
    } catch (err) {
      return json({ error: friendlyStripeError(err) }, 500);
    }
  }

  if (action === "finalize") {
    const piId = String(body.payment_intent_id ?? "").trim();
    const purchaserName = String(body.purchaser_name ?? "").trim().slice(0, 120);
    const purchaserEmail = String(body.purchaser_email ?? "").trim().toLowerCase();
    const forSelf = body.for_self === true;
    const recipientName = forSelf ? purchaserName : String(body.recipient_name ?? "").trim().slice(0, 120);
    const recipientEmail = forSelf ? purchaserEmail : String(body.recipient_email ?? "").trim().toLowerCase();
    const message = forSelf ? "" : String(body.message ?? "").trim().slice(0, 500);
    if (!piId || !account) return json({ error: "Invalid request." }, 400);
    if (!purchaserName) return json({ error: "Please enter your name." }, 400);
    if (!EMAIL_RE.test(purchaserEmail)) return json({ error: "Please enter a valid email address." }, 400);
    if (!EMAIL_RE.test(recipientEmail)) return json({ error: "Please enter the email to send the gift card to." }, 400);

    // deno-lint-ignore no-explicit-any
    let intent: any;
    try { intent = await stripe.paymentIntents.retrieve(piId, { stripeAccount: account }); }
    catch { return json({ error: "Could not verify payment." }, 400); }
    if (intent.status !== "succeeded") return json({ error: `Payment not confirmed. Status: ${intent.status}` }, 400);
    if (intent.metadata?.kind !== "gift_card_purchase" || intent.metadata?.menu_item_id !== listing.id) {
      return json({ error: "This payment isn't for this gift card." }, 400);
    }
    const cents = Number(intent.metadata.amount_cents);
    if (!Number.isInteger(cents) || cents !== intent.amount) return json({ error: "Could not verify payment." }, 400);

    // Already recorded (a retry, or a double tap)? Hand back the same card.
    const { data: existing } = await db.from("orders").select("id").eq("payment_intent_id", piId).maybeSingle();
    if (existing) {
      const { data: card } = await db.from("gift_cards").select("code, initial_cents, recipient_email").eq("purchase_order_id", existing.id).maybeSingle();
      return json({ order_id: existing.id, code: card?.code ?? null, amount_cents: card?.initial_cents ?? cents, recipient_email: card?.recipient_email ?? recipientEmail, baker_name: shopName });
    }

    const fee = Math.round(cents * await vendorFeeRate(db, shopId));
    const settlement = await readDirectChargeSettlement(stripe, piId, account, fee);
    const orderId = crypto.randomUUID();
    const now = new Date().toISOString();
    const itemName = `${listing.name} — ${money(cents)}`;
    const { error: orderErr } = await db.from("orders").insert({
      id: orderId, user_id: shopId, order_name: itemName, baker_display_name: shopName,
      customer_name: purchaserName, customer_phone: "", customer_email: purchaserEmail,
      due_date: now, status: "Confirmed", notes: forSelf ? "" : `Gift card for ${recipientName || recipientEmail}`,
      is_paid: true,
      payment_note: `Gift card bought for ${money(cents)} (Bakeri service charge: ${money(fee)}, deducted from your payout)`,
      platform_fee_cents: fee, deposit_amount: 0, deposit_note: "", fulfillment_type: "Digital",
      delivery_details: "", is_delivery: false, delivery_address: null, created_at: now, updated_at: now,
      color_name: "green", order_source: "marketplace", marketplace_status: "completed", completed_at: now,
      buyer_profile_id: null, buyer_display_name: purchaserName, scheduled_pickup_date: null,
      payment_intent_id: piId, payment_status: "captured", payment_model: "direct", reference_photo_count: 0,
      lead_channel: "website", ...(settlement ?? {}),
    });
    if (orderErr) {
      console.error("gift card order insert failed:", orderErr.message);
      return json({ error: "Payment succeeded but we had trouble recording your gift card — contact the shop with this reference: " + piId }, 500);
    }
    await db.from("order_items").insert({
      id: crypto.randomUUID(), user_id: shopId, order_id: orderId, recipe_id: null, menu_item_id: listing.id,
      custom_name: itemName, quantity: 1, unit: "gift card", price_per_unit: cents / 100, notes: "", updated_at: now,
    });

    const { data: card, error: cardErr } = await db.rpc("gift_card_issue", {
      p_user: shopId, p_cents: cents, p_source: "purchased", p_currency: currencyForCountry(shop?.country),
      p_recipient_name: recipientName, p_recipient_email: recipientEmail, p_message: message, p_expires_at: null,
      p_purchaser_name: purchaserName, p_purchaser_email: purchaserEmail, p_purchase_order: orderId,
    });
    if (cardErr || !card) {
      console.error("gift card issue failed:", cardErr?.message);
      return json({ error: "Payment succeeded but we had trouble creating the gift card — contact the shop with this reference: " + piId }, 500);
    }

    const shopUrl = shop?.profile_slug ? `https://bakeriapp.com/${encodeURIComponent(shop.profile_slug)}` : `https://bakeriapp.com/baker/index.html?id=${shopId}`;
    const identity = await customerEmailIdentity(db, shopId, shopName, shop?.email);
    const giftMail = giftCardEmail({
      shopName, shopUrl, code: card.code, balanceCents: cents, initialCents: cents, currency: card.currency,
      recipientName, message, fromName: forSelf ? null : purchaserName, expiresAt: null,
    });
    const sent = await sendEmail({ ...identity, to: recipientEmail, subject: giftMail.subject, html: giftMail.html });
    if (sent.ok) await db.from("gift_cards").update({ last_emailed_at: new Date().toISOString() }).eq("id", card.id);
    else await logNotification(db, orderId, "gift_card_email", "failed", sent.error);
    if (!forSelf) {
      const copy = bakeriEmailHtml({
        eyebrow: "Gift card",
        heading: `Your ${money(cents)} gift card is on its way`,
        greeting: `Hi ${escapeHtml(purchaserName)},`,
        paragraphs: [
          `Thanks for buying a gift card from <strong style="color:#14110e;">${escapeHtml(shopName)}</strong>. We've emailed it to ${escapeHtml(recipientName || recipientEmail)} (${escapeHtml(recipientEmail)}).`,
          `In case they need it, the code is <strong style="color:#14110e;font-family:Menlo,Consolas,monospace;letter-spacing:.08em;">${escapeHtml(card.code)}</strong>. It never expires.`,
        ],
        footnote: `Questions? Just reply — it goes straight to ${escapeHtml(shopName)}.`,
        signoffName: shopName,
      });
      await sendEmail({ ...identity, to: purchaserEmail, subject: `Your gift card for ${recipientName || recipientEmail} is on its way`, html: copy });
    }

    const bakerEmail = await resolveBakerEmail(db, shopId, shop?.email);
    if (bakerEmail) {
      const r = await sendBakerOrderEmail({
        db, bakerId: shopId, bakerEmail,
        items: [{ custom_name: itemName, quantity: 1, price_per_unit: cents / 100, menu_item_id: listing.id }],
        customerName: purchaserName, customerEmail: purchaserEmail, totalCents: cents, kind: "sale",
      });
      await logNotification(db, orderId, "baker_sale_email", r.ok ? "sent" : "failed", r.error);
    }
    const push = await postWithRetry(`${SUPABASE_URL}/functions/v1/notify-marketplace`, {
      recipient_user_id: shopId, title: "🎁 Gift card sold!", body: `${purchaserName} bought a ${money(cents)} gift card`,
      data: { type: "new_order", order_id: orderId },
    }, { anonKey: SUPABASE_ANON_KEY, webhookSecret: WEBHOOK_SECRET });
    await logNotification(db, orderId, "baker_new_sale_push", push.ok ? "sent" : "failed", push.error, "push");

    return json({ order_id: orderId, code: card.code, amount_cents: cents, recipient_email: recipientEmail, emailed: sent.ok, baker_name: shopName });
  }

  return json({ error: "Unknown action." }, 400);
});
