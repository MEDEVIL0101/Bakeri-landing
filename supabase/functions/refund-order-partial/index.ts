import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { getStripeClient } from "../_shared/stripe.ts";
import { logNotification } from "../_shared/notificationLog.ts";
import { giftCardRefundable, restoreGiftCard } from "../_shared/giftCards.ts";

// Partial refunds (2026-11-28). The vendor gives the customer back part of
// what they paid — e.g. they ordered something they already had — and the
// order otherwise carries on unchanged (status untouched). Full refunds /
// cancels stay in cancel-order.
//
// Body: { order_id, preview: true }               → what can still be refunded
//       { order_id, amount_cents, reason? }       → issue the refund
//
// The refundable amount always comes from Stripe itself (captured minus
// already refunded, across the order's deposit + balance charges), never
// from our own bookkeeping, so refunds made in the Stripe Dashboard count too.

const SUPABASE_URL              = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const SUPABASE_ANON_KEY         = Deno.env.get("SUPABASE_ANON_KEY")!;
const WEBHOOK_SECRET            = Deno.env.get("BAKERI_WEBHOOK_SECRET")!;

const stripe = getStripeClient();

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, content-type, apikey",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json", ...CORS } });
}

// Orders whose money has (or may have) been taken. The live Stripe status is
// still checked below — e.g. a ready-now order can be "confirmed" while its
// card is only on hold.
const REFUNDABLE_STATUSES = [
  "confirmed", "ready_for_pickup", "out_for_delivery",
  "awaiting_shipment", "preparing", "shipped", "delivered", "completed",
];

function money(cents: number): string {
  return `$${(cents / 100).toFixed(2)}`;
}

async function postWithRetry(url: string, body: unknown): Promise<{ ok: boolean; error?: string }> {
  let lastError = "unknown error";
  const delaysMs = [0, 600, 1400, 2600];
  for (let attempt = 0; attempt < delaysMs.length; attempt++) {
    if (delaysMs[attempt] > 0) await new Promise((r) => setTimeout(r, delaysMs[attempt]));
    try {
      const res = await fetch(url, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "apikey": SUPABASE_ANON_KEY,
          "Authorization": `Bearer ${SUPABASE_ANON_KEY}`,
          "x-webhook-secret": WEBHOOK_SECRET,
        },
        body: JSON.stringify(body),
      });
      if (res.ok) return { ok: true };
      lastError = (await res.text()).slice(0, 500);
    } catch (err) {
      lastError = err instanceof Error ? err.message : String(err);
    }
  }
  return { ok: false, error: lastError };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return json({ error: "Unauthorized" }, 401);
  const anonClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: { user }, error: authErr } = await anonClient.auth.getUser();
  if (authErr || !user) return json({ error: "Unauthorized" }, 401);

  const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

  try {
    const body = await req.json();
    const orderId = String(body.order_id ?? "").trim();
    const preview = body.preview === true;
    const amountCents = Number(body.amount_cents);
    const reason = typeof body.reason === "string" ? body.reason.trim().slice(0, 500) : "";
    if (!orderId) throw new Error("order_id is required");
    if (!preview && (!Number.isInteger(amountCents) || amountCents <= 0)) {
      throw new Error("Enter an amount to refund.");
    }

    const { data: order, error: fetchErr } = await supabase
      .from("orders")
      .select("id, user_id, order_name, buyer_profile_id, lead_channel, payment_intent_id, deposit_payment_intent_id, payment_model, marketplace_status")
      .eq("id", orderId)
      .single();
    if (fetchErr || !order) throw new Error("Order not found");
    if (order.user_id !== user.id) return json({ error: "Forbidden" }, 403);

    const { data: pastRefunds } = await supabase
      .from("order_refunds")
      .select("id, amount_cents, reason, created_at")
      .eq("order_id", orderId)
      .order("created_at", { ascending: true });

    // Direct charges live on the vendor's own Stripe account.
    let stripeOpts: { stripeAccount: string } | undefined;
    if (order.payment_model === "direct") {
      const { data: baker } = await supabase
        .from("profiles")
        .select("stripe_connect_account_id, stripe_connect_express_account_id_legacy")
        .eq("id", order.user_id)
        .single();
      const acctId = baker?.stripe_connect_account_id ?? baker?.stripe_connect_express_account_id_legacy;
      if (acctId) stripeOpts = { stripeAccount: acctId };
    }

    // Balance (payment_intent_id) first, then the deposit.
    const intentIds = [...new Set([order.payment_intent_id, order.deposit_payment_intent_id])]
      .filter((id): id is string => !!id && !id.startsWith("mock_"));

    const charges: { intentId: string; refundable: number }[] = [];
    for (const id of intentIds) {
      try {
        const intent = await stripe.paymentIntents.retrieve(id, { expand: ["latest_charge"] }, stripeOpts);
        // deno-lint-ignore no-explicit-any
        const charge = intent.latest_charge as any;
        if (intent.status !== "succeeded" || !charge || typeof charge !== "object") continue;
        const refundable = (charge.amount_captured ?? charge.amount ?? 0) - (charge.amount_refunded ?? 0);
        if (refundable > 0) charges.push({ intentId: id, refundable });
      } catch (err) {
        console.error(`refund-order-partial: could not read ${id}:`, err instanceof Error ? err.message : err);
        throw new Error("Couldn't check this order's payment. Please try again.");
      }
    }
    // What a gift card paid comes back last — onto the same gift card.
    const giftRemainingCents = await giftCardRefundable(supabase, orderId);
    const cardRemainingCents = charges.reduce((s, c) => s + c.refundable, 0);
    const remainingCents = cardRemainingCents + giftRemainingCents;
    const statusOk = REFUNDABLE_STATUSES.includes(order.marketplace_status ?? "");

    if (preview) {
      return json({
        can_refund: statusOk && remainingCents > 0,
        remaining_cents: statusOk ? remainingCents : 0,
        refunds: pastRefunds ?? [],
      });
    }

    if (!statusOk) throw new Error("This order can't be partly refunded.");
    if (remainingCents <= 0) {
      throw new Error(intentIds.length === 0
        ? "This order wasn't paid through Bakeri, so there's nothing to refund here."
        : "There's nothing left to refund on this order — or the card hasn't been charged yet.");
    }
    if (amountCents > remainingCents) {
      throw new Error(`You can refund up to ${money(remainingCents)} on this order.`);
    }

    // Issue the refund, spilling from the balance charge into the deposit
    // if needed. refund_application_fee returns Bakeri's fee in proportion.
    // The idempotency key stops a double-tap issuing the same refund twice.
    const minute = Math.floor(Date.now() / 60000);
    let left = amountCents;
    const refundIds: string[] = [];
    for (const c of charges) {
      if (left <= 0) break;
      const take = Math.min(left, c.refundable);
      try {
        const refund = await stripe.refunds.create(
          {
            payment_intent: c.intentId,
            amount: take,
            refund_application_fee: !!stripeOpts,
            metadata: { bakeri_order_id: orderId, kind: "partial" },
          },
          { ...(stripeOpts ?? {}), idempotencyKey: `partial-${orderId}-${c.intentId}-${take}-${minute}` },
        );
        refundIds.push(refund.id);
        left -= take;
      } catch (err) {
        if (refundIds.length > 0) {
          // Part went through — record what did so the numbers stay true.
          break;
        }
        throw new Error(err instanceof Error ? err.message : "Stripe refund failed");
      }
    }
    // Whatever the bank card couldn't take goes back on the gift card.
    let giftRestoredCents = 0;
    if (left > 0 && giftRemainingCents > 0 && amountCents - left >= cardRemainingCents) {
      giftRestoredCents = await restoreGiftCard(supabase, orderId, Math.min(left, giftRemainingCents), reason || "Partial refund");
      left -= giftRestoredCents;
    }
    const refundedCents = amountCents - left;
    const cardRefundedCents = refundedCents - giftRestoredCents;
    // Refunding a gift card someone bought takes that much back off the card.
    if (cardRefundedCents > 0) {
      const { error: gcErr } = await supabase.rpc("gift_card_purchase_refund", { p_order: orderId, p_cents: cardRefundedCents });
      if (gcErr) console.error("gift_card_purchase_refund:", gcErr.message);
    }
    if (refundedCents <= 0) throw new Error("The refund didn't go through. Please try again.");

    const { error: insErr } = await supabase.from("order_refunds").insert({
      order_id: orderId,
      vendor_id: user.id,
      amount_cents: refundedCents,
      reason: reason || null,
      stripe_refund_ids: refundIds,
      gift_card_cents: giftRestoredCents,
    });
    if (insErr) console.error("refund-order-partial: insert failed:", insErr.message);

    await supabase.from("orders").update({ updated_at: new Date().toISOString() }).eq("id", orderId);

    const { error: msgErr } = await supabase.from("order_messages").insert({
      order_id: orderId,
      sender_profile_id: user.id,
      message: `Your vendor refunded ${[
        cardRefundedCents > 0 ? `${money(cardRefundedCents)} to your payment method` : "",
        giftRestoredCents > 0 ? `${money(giftRestoredCents)} back onto your gift card` : "",
      ].filter(Boolean).join(" and ")}.${reason ? ` Note: ${reason}` : ""}`,
    });
    if (msgErr) console.error("refund-order-partial: message insert failed:", msgErr.message);

    let notified = true;
    if (order.buyer_profile_id) {
      const r = await postWithRetry(`${SUPABASE_URL}/functions/v1/notify-marketplace`, {
        recipient_user_id: order.buyer_profile_id,
        title: "Refund issued",
        body: `You've been refunded ${money(refundedCents)} for ${order.order_name ?? "your order"}.`,
        data: { type: "order_partial_refund", order_id: orderId },
      });
      if (!r.ok) {
        notified = false;
        await logNotification(supabase, orderId, "order_partial_refund", "failed", r.error, "push");
      }
    } else if (order.lead_channel === "website") {
      const r = await postWithRetry(`${SUPABASE_URL}/functions/v1/send-guest-order-refunded-email`, {
        order_id: orderId,
        amount_cents: refundedCents,
        reason: reason || null,
      });
      if (!r.ok) {
        notified = false;
        await logNotification(supabase, orderId, "guest_order_partial_refund", "failed", r.error, "email");
      }
    }

    return json({
      success: true,
      refunded_cents: refundedCents,
      remaining_cents: remainingCents - refundedCents,
      incomplete: left > 0,
      notified,
    });
  } catch (err: unknown) {
    return json({ error: err instanceof Error ? err.message : String(err) }, 400);
  }
});
