import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { currencyForCountry } from "../_shared/currency.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { PRESALE_COLS, presaleRelease, releaseLabel } from "../_shared/presale.ts";

// Public, unauthenticated endpoint for a baker's storefront (baker/index.html
// "Ships to You" feed, baker/physical-checkout.html, and the ship leg of
// checkout.html) — records a guest's already-paid physical purchase and
// atomically decrements stock in the same call, since there's no baker
// accept step to catch an oversell later.
//
// Unlike create-guest-marketplace-order (ready_now/preorder, pending-until-
// baker-accepts), a physical (ships) sale is sold outright the moment
// payment succeeds, same as finalize-guest-digital-order — no baker-accept
// step, stock-bound instead of unlimited-copy: decrement_menu_item_stock_batch
// (20260820000001_physical_products.sql) does the real, atomic "enough
// left?" check that create-payment-intent's pre-charge validation can only
// approximate.
//
// Where it diverges from digital: "sold" isn't "done" for something that
// still has to ship. This inserts marketplace_status='awaiting_shipment',
// not 'completed' — the baker still owes a shipment, and mark-order-shipped
// (20260822000005_shipping_tracking.sql) is what actually moves it to
// 'completed' once tracking is recorded.
//
// A ship cart can hold multiple items but is always single-baker (its own
// storefront mini-cart) — see create-payment-intent's isPhysical handling.

import { getStripeClient } from "../_shared/stripe.ts";
import { PLATFORM_FEE_RATE } from "../_shared/fees.ts";
import { vendorFeeRate } from "../_shared/vendorPlan.ts";
import { readDirectChargeSettlement } from "../_shared/settlement.ts";
import { sendBakerOrderEmail } from "../_shared/bakerOrderEmail.ts";
import { resolveBakerEmail } from "../_shared/bakerEmail.ts";
import { customerEmailIdentity } from "../_shared/senderIdentity.ts";
import { logNotification } from "../_shared/notificationLog.ts";
import { postWithRetry } from "../_shared/postWithRetry.ts";
import { countryCode } from "../_shared/shipping.ts";
import { resolvePromotions, redeemPromoCode } from "../_shared/promotions.ts";
import { type GiftHold, claimGiftHold, commitGiftHold, feeBaseAfterGift, giftCartMatches, giftLines, giftPaymentNote, releaseGiftHold } from "../_shared/giftCards.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const WEBHOOK_SECRET = Deno.env.get("BAKERI_WEBHOOK_SECRET")!;

const stripe = getStripeClient();

const EMAIL_RE = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/;

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...CORS_HEADERS },
  });
}

function getClientIp(req: Request): string | null {
  const h = req.headers;
  return (
    h.get("cf-connecting-ip") ||
    h.get("x-real-ip") ||
    h.get("x-forwarded-for")?.split(",")[0]?.trim() ||
    null
  );
}

interface ShippingAddress {
  name: string;
  line1: string;
  line2?: string;
  city: string;
  province: string;
  postal_code: string;
  country: string;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS_HEADERS });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid request." }, 400);
  }

  const payment_intent_id = String(body.payment_intent_id ?? "").trim();
  // A gift card hold from create-payment-intent (_shared/giftCards.ts). With
  // no payment_intent_id the gift card covers the whole order.
  const gift_hold_id = String(body.gift_hold_id ?? "").trim();
  const giftOnly = !!gift_hold_id && !payment_intent_id;
  // One requested line per cart line — NOT deduped by menu_item_id, since a
  // has_variants listing can appear as more than one line (e.g. Small +
  // Large of the same cookie-cutter set), each with its own variant_id and
  // needing its own stock decrement.
  const requestedItems: { menu_item_id: string; quantity: number; variant_id: string | null }[] = Array.isArray(body.items)
    ? (body.items as Record<string, unknown>[])
        .map((i) => ({
          menu_item_id: String(i.menu_item_id ?? "").trim(),
          quantity: Math.floor(Number(i.quantity) || 0),
          variant_id: i.variant_id ? String(i.variant_id).trim() : null,
        }))
        .filter((i) => i.menu_item_id && i.quantity > 0)
    : [];
  const customer_name = String(body.customer_name ?? "").trim();
  const customer_email = String(body.customer_email ?? "").trim().toLowerCase();
  const rawAddress = (body.shipping_address ?? {}) as Record<string, unknown>;
  const shipping_address: ShippingAddress = {
    name: String(rawAddress.name ?? "").trim(),
    line1: String(rawAddress.line1 ?? "").trim(),
    line2: String(rawAddress.line2 ?? "").trim(),
    city: String(rawAddress.city ?? "").trim(),
    province: String(rawAddress.province ?? "").trim(),
    postal_code: String(rawAddress.postal_code ?? "").trim(),
    country: String(rawAddress.country ?? "").trim(),
  };

  if ((!payment_intent_id && !gift_hold_id) || requestedItems.length === 0) return json({ error: "Invalid request." }, 400);
  if (!customer_name) return json({ error: "Please enter your name." }, 400);
  if (!EMAIL_RE.test(customer_email)) return json({ error: "Please enter a valid email address." }, 400);
  if (!shipping_address.name || !shipping_address.line1 || !shipping_address.city ||
      !shipping_address.province || !shipping_address.postal_code || !shipping_address.country) {
    return json({ error: "Please enter the full shipping address." }, 400);
  }

  const db = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
  const menuItemIds = [...new Set(requestedItems.map((i) => i.menu_item_id))];

  // Re-fetch every listing server-side — never trust client-supplied price/name.
  const { data: menuItemRows, error: itemsErr } = await db
    .from("menu_items")
    .select(`id, user_id, name, default_price, marketplace_price_from, listing_kind, is_listed_in_marketplace, available_qty_today, unit, shipping_fee, shipping_always_full_price, has_variants, ${PRESALE_COLS}`)
    .in("id", menuItemIds);

  if (itemsErr || !menuItemRows || menuItemRows.length !== menuItemIds.length) {
    return json({ error: "One of these items is no longer available." }, 400);
  }
  if (menuItemRows.some((i) => i.listing_kind !== "physical")) {
    return json({ error: "One of these items isn't a shippable item." }, 400);
  }
  const bakerIds = new Set(menuItemRows.map((i) => i.user_id));
  if (bakerIds.size !== 1) {
    return json({ error: "These items are from different bakers and can't be checked out together." }, 400);
  }

  const bakerId = menuItemRows[0].user_id as string;
  const itemsById = new Map(menuItemRows.map((i) => [i.id as string, i]));

  // Only fetch listing_variants for listings a requested line actually
  // picked one from — most physical carts have none.
  const variantMenuItemIds = [...new Set(requestedItems.filter((i) => i.variant_id).map((i) => i.menu_item_id))];
  const { data: variantRows } = variantMenuItemIds.length
    ? await db.from("listing_variants").select("id, menu_item_id, label, price, stock_qty").in("menu_item_id", variantMenuItemIds).is("deleted_at", null)
    : { data: [] as { id: string; menu_item_id: string; label: string; price: number; stock_qty: number }[] };
  const variantsById = new Map((variantRows ?? []).map((v) => [v.id, v]));

  // Resolve each requested line into its authoritative unit price/name —
  // never trust client-supplied price for a variant pick, same reasoning
  // as create-payment-intent's own re-fetch.
  interface OrderLine {
    menuItemId: string;
    name: string;
    quantity: number;
    variantId: string | null;
    variantLabel: string | null;
    unitPriceCents: number;
    unit: string;
    releaseAt: string | null;   // pre-sale: ships on this date
  }
  const lines: OrderLine[] = [];
  for (const req of requestedItems) {
    const menuItem = itemsById.get(req.menu_item_id);
    if (!menuItem) return json({ error: "One of these items is no longer available." }, 400);
    if (req.variant_id) {
      const variant = variantsById.get(req.variant_id);
      if (!variant || variant.menu_item_id !== req.menu_item_id) {
        return json({ error: `"${menuItem.name}" — that option is no longer available.` }, 400);
      }
      lines.push({
        menuItemId: req.menu_item_id, name: `${menuItem.name} — ${variant.label}`, quantity: req.quantity,
        variantId: variant.id, variantLabel: variant.label,
        unitPriceCents: Math.round(variant.price * 100), unit: menuItem.unit || "item", releaseAt: presaleRelease(menuItem),
      });
    } else {
      lines.push({
        menuItemId: req.menu_item_id, name: menuItem.name, quantity: req.quantity,
        variantId: null, variantLabel: null,
        unitPriceCents: Math.round((((menuItem.marketplace_price_from ?? 0) > 0 ? menuItem.marketplace_price_from : menuItem.default_price) ?? 0) * 100),
        unit: menuItem.unit || "item", releaseAt: presaleRelease(menuItem),
      });
    }
  }
  // Latest pre-sale release among the lines (null = ships as normal).
  const shipsAt = lines.map((l) => l.releaseAt).filter(Boolean).sort().pop() ?? null;

  const { data: bakerProfile } = await db
    .from("profiles")
    .select("business_name, user_name, email, stripe_connect_account_id, shipping_free_over_threshold, shipping_additional_item_percent, country")
    .eq("id", bakerId)
    .single();
  const bakerDisplayName = bakerProfile?.business_name?.trim() || bakerProfile?.user_name?.trim() || "Baker";
  const connectedAccountId = bakerProfile?.stripe_connect_account_id ?? null;
  const shippingFreeOverThreshold = bakerProfile?.shipping_free_over_threshold ?? 0;
  const shippingAdditionalItemPercent = bakerProfile?.shipping_additional_item_percent ?? 100;

  // A ship cart is always single-baker, so the PaymentIntent
  // create-payment-intent made for this was a direct charge on that baker's
  // own connected account — verification must target the same account.
  // Never trust the client alone on payment success.
  // deno-lint-ignore no-explicit-any
  let intent: any = { status: "succeeded", metadata: {}, application_fee_amount: 0, amount: 0 };
  let giftHold: GiftHold | null = null;
  if (giftOnly) {
    // Nothing was charged: the claimed hold is the payment, and its stored
    // metadata is what the PaymentIntent would have carried.
    const claimed = await claimGiftHold(db, gift_hold_id, bakerId, null);
    if (!claimed.ok) return json({ error: claimed.error }, 400);
    giftHold = claimed.hold;
    intent = { status: "succeeded", metadata: giftHold.metadata ?? {}, application_fee_amount: 0, amount: 0 };
  } else {
    try {
      intent = connectedAccountId
        ? await stripe.paymentIntents.retrieve(payment_intent_id, { stripeAccount: connectedAccountId })
        : await stripe.paymentIntents.retrieve(payment_intent_id);
    } catch {
      return json({ error: "Could not verify payment." }, 400);
    }
    if (intent.status !== "succeeded") {
      return json({ error: `Payment not confirmed. Status: ${intent.status}` }, 400);
    }
  }

  // Past this point the charge is confirmed real. Only a genuine stock
  // shortfall (caught atomically below) falls back to a refund — anything
  // else the buyer already paid for should still be delivered/recorded.
  const feeTaken = !!connectedAccountId && (intent.application_fee_amount ?? 0) > 0;
  async function refundAndFail(errorMessage: string) {
    await releaseGiftHold(db, giftHold?.hold_id ?? gift_hold_id);
    if (giftOnly) return json({ error: errorMessage + " Nothing was taken from your gift card — please try again." }, 400);
    let refunded = false;
    try {
      // Bakeri's fee goes back too — this sale never happened.
      await stripe.refunds.create(
        { payment_intent: payment_intent_id, ...(feeTaken ? { refund_application_fee: true } : {}) },
        connectedAccountId ? { stripeAccount: connectedAccountId } : undefined
      );
      refunded = true;
    } catch (err) {
      console.error("auto-refund failed:", err instanceof Error ? err.message : err);
    }
    return json({
      error: refunded
        ? "We couldn't complete your order, so your payment was automatically refunded. Please try again, or contact the baker if you don't see the refund within a few days."
        : errorMessage + " Your payment could not be automatically refunded — contact the baker with this reference: " + payment_intent_id,
    }, 400);
  }

  // The gift card part of a split payment: claimed now that the card part is
  // confirmed. Either way the cart must be the one that was priced.
  if (gift_hold_id && !giftOnly) {
    const claimed = await claimGiftHold(db, gift_hold_id, bakerId, payment_intent_id);
    if (!claimed.ok) return refundAndFail(claimed.error);
    giftHold = claimed.hold;
  }
  if (!gift_hold_id && intent.metadata?.gift_hold_id) {
    return refundAndFail("This order was paid partly by gift card, but the gift card was missing.");
  }
  if (giftHold && !giftCartMatches(giftHold, giftLines(requestedItems.map((i) => ({ id: i.menu_item_id, variant: i.variant_id, qty: i.quantity }))))) {
    return refundAndFail("Your cart changed after checkout started.");
  }

  // The charge was priced for one destination country (create-payment-
  // intent → metadata.ship_country); an address in another country would
  // dodge the shop's "where you ship" rule, so it's refunded instead.
  const pricedCountry = intent.metadata?.ship_country as string | undefined;
  if (pricedCountry && countryCode(shipping_address.country) !== pricedCountry) {
    return refundAndFail("The shipping country changed after payment.");
  }

  // Atomic, all-or-nothing stock decrement per source — one Postgres
  // transaction per RPC call, so a mid-batch shortfall rolls back every
  // decrement already applied within that call. This is the real "enough
  // left?" check; create-payment-intent's pre-charge validation can only
  // approximate it against a stale read. Split by line kind since a plain
  // line decrements the base listing's available_qty_today while a variant
  // line decrements that variant's own stock_qty (see
  // decrement_listing_variant_stock_batch).
  const plainLines = lines.filter((l) => !l.variantId);
  const variantLines = lines.filter((l) => l.variantId);
  if (plainLines.length > 0) {
    const { error: stockErr } = await db.rpc("decrement_menu_item_stock_batch", {
      p_items: plainLines.map((l) => ({ id: l.menuItemId, qty: l.quantity })),
    });
    if (stockErr) {
      console.error("decrement_menu_item_stock_batch failed:", stockErr.message);
      return refundAndFail("One of these items sold out just now.");
    }
  }
  if (variantLines.length > 0) {
    const { error: variantStockErr } = await db.rpc("decrement_listing_variant_stock_batch", {
      p_items: variantLines.map((l) => ({ id: l.variantId, qty: l.quantity })),
    });
    if (variantStockErr) {
      console.error("decrement_listing_variant_stock_batch failed:", variantStockErr.message);
      return refundAndFail("One of these options sold out just now.");
    }
  }

  // Apply the same percent-off promotion the PaymentIntent was charged
  // under (see create-payment-intent). Automatic sales resolve from the
  // code = null path; a coded promo is carried on the PI metadata. Rewrites
  // each authoritative unit price to the sale price so the recorded order
  // matches the charge.
  {
    const promo = await resolvePromotions(
      bakerId,
      lines.map((l) => ({
        menu_item_id: l.menuItemId, listing_kind: "physical",
        unit_price_cents: l.unitPriceCents, quantity: l.quantity,
      })),
      (intent.metadata?.promo_code as string) ?? null,
    );
    promo.lines.forEach((rl, i) => { lines[i].unitPriceCents = rl.effective_unit_price_cents; });
    await redeemPromoCode(promo.codeStatus === "valid" ? promo.codePromotionId : null, payment_intent_id || `gift:${gift_hold_id}`);
  }

  const subtotalCents = lines.reduce((sum, l) => sum + l.unitPriceCents * l.quantity, 0);
  // Flat manual fee, once per distinct base listing (not per unit, and not
  // per variant line — two sizes of the same cookie-cutter set still only
  // pay the fee once) — same reasoning as the storefront cart total.
  // Re-derived here from the baker's own listing rather than trusted from
  // the client. Waived entirely once the item subtotal alone clears the
  // baker's storefront-wide free-shipping threshold (0 = no such rule) —
  // same rule the storefront cart applies before charging, re-applied here
  // so this recomputed total always matches what create-payment-intent
  // actually charged.
  //
  // Combined-shipping: among the distinct base listings here, the one with
  // the highest shipping_fee charges in full; every other distinct listing
  // charges round(shipping_fee * shippingAdditionalItemPercent / 100)
  // instead of its own full fee, unless it has shipping_always_full_price
  // set (always full fee regardless of rank). This is the authoritative,
  // ground-truth implementation of the same rule baker/index.html and
  // baker/physical-checkout.html compute client-side as a pre-payment
  // preview — this is what actually settles the charge.
  const shippingFreeOverThresholdCents = Math.round(shippingFreeOverThreshold * 100);
  const distinctMenuItemIds = [...new Set(lines.map((l) => l.menuItemId))];
  function computeShippingFeeCents(): number {
    if (distinctMenuItemIds.length === 0) return 0;
    let highestId = distinctMenuItemIds[0];
    let highestFeeCents = Math.round((itemsById.get(highestId)?.shipping_fee ?? 0) * 100);
    for (const id of distinctMenuItemIds) {
      const feeCents = Math.round((itemsById.get(id)?.shipping_fee ?? 0) * 100);
      if (feeCents > highestFeeCents) { highestFeeCents = feeCents; highestId = id; }
    }
    return distinctMenuItemIds.reduce((sum, id) => {
      const item = itemsById.get(id);
      const feeCents = Math.round((item?.shipping_fee ?? 0) * 100);
      if (id === highestId) return sum + feeCents;
      if (item?.shipping_always_full_price) return sum + feeCents;
      return sum + Math.round(feeCents * shippingAdditionalItemPercent / 100);
    }, 0);
  }
  // What create-payment-intent actually charged (incl. any per-country
  // extra) — older intents without it fall back to the item-fee rule.
  const chargedShipping = intent.metadata?.shipping_cents;
  const shippingFeeCents = chargedShipping != null && chargedShipping !== ""
    ? Number(chargedShipping)
    : (shippingFreeOverThresholdCents > 0 && subtotalCents >= shippingFreeOverThresholdCents)
      ? 0
      : computeShippingFeeCents();
  // Guest checkout: buyer pays exactly the item price(s) plus shipping —
  // Bakeri's service charge comes out of the baker's cut instead (see
  // create-payment-intent), computed off the item subtotal only, same as
  // tax/shipping never being part of that base elsewhere in the app.
  const giftCents = giftHold?.amount_cents ?? 0;
  const platformFeeCents = Math.round(feeBaseAfterGift(subtotalCents, giftCents) * await vendorFeeRate(db, bakerId));
  const totalCents = subtotalCents + shippingFeeCents;
  // A gift card order must come to exactly what it was priced at — nothing
  // else verifies the gift card share the way Stripe verifies a card charge.
  if (giftHold && (subtotalCents !== giftHold.items_cents || shippingFeeCents !== giftHold.shipping_cents ||
      (!giftOnly && (intent.amount ?? 0) + giftCents !== totalCents))) {
    return refundAndFail("The price changed while you were checking out.");
  }

  const settlement = connectedAccountId && !giftOnly
    ? await readDirectChargeSettlement(stripe, payment_intent_id, connectedAccountId, platformFeeCents)
    : null;

  const orderName = lines.length === 1 ? lines[0].name : `${lines[0].name} + ${lines.length - 1} more`;

  const addressLines = [
    shipping_address.name,
    shipping_address.line1,
    shipping_address.line2,
    [shipping_address.city, shipping_address.province, shipping_address.postal_code].filter(Boolean).join(", "),
    shipping_address.country,
  ].filter((l): l is string => Boolean(l));

  const clientIp = getClientIp(req);
  const orderId = crypto.randomUUID();
  const now = new Date().toISOString();

  const { error: orderErr } = await db.from("orders").insert({
    id: orderId,
    user_id: bakerId,
    order_name: orderName,
    baker_display_name: bakerDisplayName,
    customer_name,
    customer_phone: "",
    customer_email,
    // A pre-sale ships on its release date — the order lands on the schedule then.
    due_date: shipsAt ?? now,
    status: "Confirmed",
    notes: shipsAt ? `Pre-sale — ships ${releaseLabel(shipsAt)}` : "",
    is_paid: true,
    payment_note: giftHold
      ? `${giftPaymentNote(giftCents, totalCents - giftCents, giftHold.code)} (Bakeri service charge: $${(platformFeeCents / 100).toFixed(2)}, deducted from your payout)`
      : `Total charged: $${(totalCents / 100).toFixed(2)} (Bakeri service charge: $${(platformFeeCents / 100).toFixed(2)}, deducted from your payout)`,
    gift_card_id: giftHold?.gift_card_id ?? null,
    gift_card_cents: giftCents,
    platform_fee_cents: platformFeeCents,
    deposit_amount: 0,
    deposit_note: "",
    fulfillment_type: "Shipping",
    delivery_details: addressLines.join("\n"),
    is_delivery: false,
    delivery_address: null,
    shipping_address,
    created_at: now,
    updated_at: now,
    color_name: "green",
    order_source: "marketplace",
    // Unlike digital (finalize-guest-digital-order), a physical sale isn't
    // actually done the moment payment succeeds — the baker still owes the
    // customer a shipment. 'awaiting_shipment' keeps this out of the
    // Completed tab (OrdersView.activeOrders excludes only 'completed') and
    // flags it under Needs Action until mark-order-shipped moves it to
    // 'completed' with tracking info attached.
    marketplace_status: "awaiting_shipment",
    completed_at: null,
    buyer_profile_id: null,
    buyer_display_name: customer_name,
    scheduled_pickup_date: null,
    payment_intent_id: giftOnly ? null : payment_intent_id,
    payment_status: "captured",
    payment_model: connectedAccountId ? "direct" : "platform_custody",
    reference_photo_count: 0,
    lead_channel: "website",
    ip_address: clientIp,
    ...(settlement ?? {}),
  });

  if (orderErr) {
    console.error("orders insert failed:", orderErr.message);
    await releaseGiftHold(db, giftHold?.hold_id);
    // Stock is already decremented and the charge already captured — unlike
    // the pre-decrement failure paths above, refunding here would leave
    // stock permanently short with no order to show for it. Record what we
    // can and surface the reference instead.
    return json({
      error: "Payment succeeded but we had trouble recording your order — contact the baker with this reference: " + (payment_intent_id || gift_hold_id),
    }, 400);
  }

  if (giftHold && !(await commitGiftHold(db, giftHold.hold_id, orderId))) {
    console.error("gift card commit failed for order", orderId);
  }

  const orderItemsPayload = lines.map((line) => ({
    id: crypto.randomUUID(),
    user_id: bakerId,
    order_id: orderId,
    recipe_id: null,
    custom_name: line.name,
    quantity: line.quantity,
    unit: line.unit,
    price_per_unit: line.unitPriceCents / 100,
    variant_id: line.variantId,
    variant_label: line.variantLabel,
    notes: "",
    updated_at: now,
  }));

  const { error: itemInsertErr } = await db.from("order_items").insert(orderItemsPayload);

  if (itemInsertErr) {
    console.error("order_items insert failed:", itemInsertErr.message);
    // Order already recorded and paid — don't fail the purchase over this.
  }

  // Sent from here directly (unlike finalize-guest-digital-order, which
  // hands signed download URLs back to the client to relay to a separate
  // email function) — there's no client-generated artifact to shuttle back
  // for a physical order, so there's nothing gained by a second round trip.
  // A failed send here never blocks the order — it's already paid and
  // recorded either way; the confirmation screen is the buyer's fallback.
  const resendApiKey = Deno.env.get("RESEND_API_KEY");
  if (resendApiKey) {
    const itemRows = orderItemsPayload
      .map((i) => `<tr><td style="padding:6px 0;">${i.quantity}× ${escapeHtml(i.custom_name)}</td><td style="padding:6px 0;text-align:right;">$${(i.price_per_unit * i.quantity).toFixed(2)}</td></tr>`)
      .join("");
    const shippingRow = shippingFeeCents > 0
      ? `<tr><td style="padding:6px 0;color:#6B5F54;">Shipping</td><td style="padding:6px 0;text-align:right;color:#6B5F54;">$${(shippingFeeCents / 100).toFixed(2)}</td></tr>`
      : "";
    const giftRow = giftCents > 0
      ? `<tr><td style="padding:6px 0;color:#6B5F54;">Gift card</td><td style="padding:6px 0;text-align:right;color:#6B5F54;">−$${(giftCents / 100).toFixed(2)}</td></tr>`
      : "";
    const totalRow = `<tr><td style="padding:6px 0;font-weight:700;">${giftCents > 0 ? "Charged to card" : "Total"}</td><td style="padding:6px 0;text-align:right;font-weight:700;">$${((totalCents - giftCents) / 100).toFixed(2)} ${currencyForCountry(bakerProfile?.country).toUpperCase()}</td></tr>`;
    const addressHtml = addressLines.map((l) => escapeHtml(l)).join("<br/>");
    const identity = await customerEmailIdentity(db, bakerId, bakerDisplayName, bakerProfile?.email);
    const html = `
      <div style="font-family:-apple-system,sans-serif;max-width:480px;margin:0 auto;padding:24px;color:#241712;">
        <h2 style="margin:0 0 8px;">Your order will ship soon</h2>
        <p style="color:#6B5F54;line-height:1.5;">
          Thanks for your purchase from ${escapeHtml(bakerDisplayName)} — ${escapeHtml(orderName)} will ship to the address below.
        </p>
        <p style="line-height:1.6;margin-top:16px;">📦 ${addressHtml}</p>
        <table style="width:100%;border-collapse:collapse;margin-top:16px;border-top:1px solid #E8E4DC;padding-top:12px;">
          ${itemRows}${shippingRow}${giftRow}${totalRow}
        </table>
        <p style="color:#A89B8C;font-size:12px;margin-top:24px;">Order reference: ${orderId.replace(/-/g, "").slice(0, 8).toUpperCase()}</p>
        <p style="color:#A89B8C;font-size:12px;line-height:1.5;margin-top:12px;">
          Questions about this order? Just reply to this email — it reaches ${escapeHtml(bakerDisplayName)} directly.
        </p>
      </div>
    `;
    try {
      const resendRes = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${resendApiKey}` },
        body: JSON.stringify({
          from: identity.from,
          reply_to: identity.reply_to,
          to: customer_email,
          subject: `Order confirmed — ${orderName}`,
          html,
        }),
      });
      if (!resendRes.ok) console.error("Resend send failed:", await resendRes.text());
    } catch (err) {
      console.error("Resend send threw:", err instanceof Error ? err.message : err);
    }
  }

  // Best-effort, never blocks the response — this is a paid sale with no
  // baker-accept step, so unlike create-guest-marketplace-order there's no
  // existing "new order" push for this to sit alongside from
  // trg_fn_marketplace_order_notify (it inserts straight into
  // marketplace_status='awaiting_shipment', not 'pending', so that trigger's
  // INSERT branch never sees it) — the email below and the push after it are
  // the baker's only notification of the sale.
  const bakerEmail = await resolveBakerEmail(db, bakerId, bakerProfile?.email);
  if (bakerEmail) {
    const result = await sendBakerOrderEmail({
      db,
      bakerId,
      bakerEmail,
      items: orderItemsPayload.map((i, idx) => ({
        custom_name: i.custom_name,
        quantity: i.quantity,
        price_per_unit: i.price_per_unit,
        menu_item_id: lines[idx].menuItemId,
      })),
      customerName: customer_name,
      customerEmail: customer_email,
      addressLines,
      totalCents,
      kind: "sale",
    });
    await logNotification(db, orderId, "baker_sale_email", result.ok ? "sent" : "failed", result.error);
  }

  // Push notification for the baker — reuses "new_order" as the
  // notification `type` so it routes identically to a ready_now/preorder
  // new-order push (NotificationClickRouter -> openBakerOrders; that type is
  // baker-only so no `audience` tag is needed). See the comment above for
  // why this order type otherwise gets no push at all.
  const pushResult = await postWithRetry(
    `${SUPABASE_URL}/functions/v1/notify-marketplace`,
    {
      recipient_user_id: bakerId,
      title: "📦 New Order!",
      body: `${customer_name} ordered ${orderName} — pack & ship it!`,
      data: { type: "new_order", order_id: orderId },
    },
    { anonKey: SUPABASE_ANON_KEY, webhookSecret: WEBHOOK_SECRET }
  );
  await logNotification(db, orderId, "baker_new_sale_push", pushResult.ok ? "sent" : "failed", pushResult.error, "push");

  return json({
    order_id: orderId,
    baker_name: bakerDisplayName,
    items: orderItemsPayload.map((i) => ({ item_name: i.custom_name, quantity: i.quantity, price_per_unit: i.price_per_unit })),
    subtotal_cents: subtotalCents,
    shipping_fee_cents: shippingFeeCents,
    platform_fee_cents: platformFeeCents,
    total_cents: totalCents,
    gift_card_cents: giftCents,
  });
});

function escapeHtml(str: unknown): string {
  return String(str ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
}
