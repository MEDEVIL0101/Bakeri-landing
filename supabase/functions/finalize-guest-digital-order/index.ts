import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

// Public, unauthenticated endpoint for a baker's storefront (baker/index.html
// digital feed, baker/digital-checkout.html) — records a guest's already-paid
// digital purchase(s) and hands back signed download URLs in the same
// response, since a guest has no session to fetch them later.
//
// Unlike create-guest-marketplace-order (physical goods, pending-until-
// baker-accepts), a digital sale is "done" the moment payment succeeds —
// there's no pickup/handoff step, so this inserts the order straight into
// marketplace_status='completed' with completed_at=now(). That's the exact
// signal release-baker-payouts already watches for, so the existing
// 24h-dispute-then-sweep payout pipeline picks it up unchanged — no new
// payout logic needed for this listing kind.
//
// A digital cart can hold multiple items but is always single-baker (one
// storefront page) — see create-payment-intent's isDigital handling. One
// PaymentIntent covers the whole cart, so a failure past payment
// verification refunds the whole thing rather than attempting itemized
// partial refunds; create-payment-intent already re-validates every item
// before the charge happens, so that path should be rare.

import { getStripeClient } from "../_shared/stripe.ts";
import { PLATFORM_FEE_RATE } from "../_shared/fees.ts";
import { vendorFeeRate } from "../_shared/vendorPlan.ts";
import { readDirectChargeSettlement } from "../_shared/settlement.ts";
import { sendBakerOrderEmail } from "../_shared/bakerOrderEmail.ts";
import { resolveBakerEmail } from "../_shared/bakerEmail.ts";
import { logNotification } from "../_shared/notificationLog.ts";
import { postWithRetry } from "../_shared/postWithRetry.ts";
import { fillCourseLinks } from "../_shared/course.ts";
import { PRESALE_COLS, claimSellLimits, presaleRelease } from "../_shared/presale.ts";
import { addonPrices } from "../_shared/addon.ts";
import { resolvePromotions, redeemPromoCode } from "../_shared/promotions.ts";
import { type GiftHold, claimGiftHold, commitGiftHold, feeBaseAfterGift, giftCartMatches, giftLines, giftPaymentNote, releaseGiftHold } from "../_shared/giftCards.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const WEBHOOK_SECRET = Deno.env.get("BAKERI_WEBHOOK_SECRET")!;

const stripe = getStripeClient();

// 1 year. A guest has no session to re-fetch this later, and the emailed
// copy is the buyer's only lasting record of a purchase they paid for — a
// short window (was 7 days) just generates "my link expired" tickets with
// no self-serve recovery. resend-digital-download can re-mint a fresh one
// from the still-present file if this ever does lapse. Keep this value in
// sync with finalize-guest-digital-physical-order and resend-digital-download.
const SIGNED_URL_EXPIRY_SECONDS = 60 * 60 * 24 * 365;

const EMAIL_RE = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/;

// A plain <a href="signedUrl"> just navigates to the file — for a PDF or
// image, most browsers render it inline instead of downloading it, replacing
// the whole page the buyer was just looking at. Passing `download` here
// makes Supabase Storage answer with Content-Disposition: attachment, which
// is what actually makes a click trigger a real save-file download regardless
// of file type or browser — a client-side `download` attribute on the link
// can't do this reliably since the URL is cross-origin (storage.supabase.co,
// not bakeriapp.com). Named after the item (not the raw storage path, which
// is a content-hashed filename) so what lands in the buyer's Downloads
// folder is legible.
function buildDownloadFilename(itemName: string, filePath: string): string {
  const ext = (filePath.split(".").pop() || "").toLowerCase();
  const safeName = (itemName || "download").replace(/[\/\\?%*:|"<>]/g, "-").trim() || "download";
  return ext && ext !== filePath ? `${safeName}.${ext}` : safeName;
}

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

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS_HEADERS });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid request." }, 400);
  }

  // A promo code that takes the cart to $0 has no PaymentIntent at all —
  // create-payment-intent answers `free_order: true` and the page comes
  // straight here with the code. Nothing from the client is trusted: the
  // promo is re-resolved below and the order is only recorded if it still
  // comes to $0 and the code still has a redemption left.
  const freeOrder = body.free_order === true;
  const freePromoCode = freeOrder ? String(body.promo_code ?? "").trim() : "";
  const payment_intent_id = freeOrder ? "" : String(body.payment_intent_id ?? "").trim();
  // A gift card hold from create-payment-intent (_shared/giftCards.ts). With
  // no payment_intent_id the gift card covers the whole order.
  const gift_hold_id = freeOrder ? "" : String(body.gift_hold_id ?? "").trim();
  const giftOnly = !!gift_hold_id && !payment_intent_id;
  // menu_item_id (singular) kept for back-compat with any cached copy of the
  // storefront page still sending the old single-item shape. The richer
  // `items` shape (each with its own optional variant_id) is preferred when
  // present — same reasoning as finalize-guest-physical-order's requestedItems:
  // one requested line per cart line, NOT deduped by menu_item_id, since a
  // has_variants listing can appear more than once with a different option
  // picked (one shared digital file, but each option still needs its own
  // variant_id/variant_label recorded on its order_items row).
  const requestedLines: { menu_item_id: string; variant_id: string | null; bump_of?: string | null }[] = Array.isArray(body.items)
    ? (body.items as Record<string, unknown>[])
        .map((i) => ({ menu_item_id: String(i.id ?? "").trim(), variant_id: i.variant_id ? String(i.variant_id).trim() : null, bump_of: i.bump_of ? String(i.bump_of).trim() : null }))
        .filter((i) => i.menu_item_id)
    : (Array.isArray(body.menu_item_ids)
        ? [...new Set(body.menu_item_ids.map((id) => String(id).trim()).filter(Boolean))]
        : [String(body.menu_item_id ?? "").trim()].filter(Boolean)
      ).map((id) => ({ menu_item_id: id, variant_id: null }));
  const customer_name = String(body.customer_name ?? "").trim();
  const customer_email = String(body.customer_email ?? "").trim().toLowerCase();

  if ((!payment_intent_id && !freePromoCode && !gift_hold_id) || requestedLines.length === 0) return json({ error: "Invalid request." }, 400);
  if (!customer_name) return json({ error: "Please enter your name." }, 400);
  if (!EMAIL_RE.test(customer_email)) return json({ error: "Please enter a valid email address." }, 400);

  const db = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
  const menu_item_ids = [...new Set(requestedLines.map((l) => l.menu_item_id))];

  // Re-fetch every listing server-side — never trust client-supplied price/name.
  const { data: menuItemRows, error: itemsErr } = await db
    .from("menu_items")
    .select(`id, user_id, name, default_price, marketplace_price_from, listing_kind, is_listed_in_marketplace, digital_file_path, is_course, ${PRESALE_COLS}`)
    .in("id", menu_item_ids);

  // A missing/short result means at least one listing in the cart is gone —
  // we don't yet know which baker/connected account this belongs to (can't
  // even be sure every item shares one), so there's no account context to
  // scope a refund attempt to. Rare (create-payment-intent already rejects a
  // deleted/delisted item before charging); everything below this point does
  // know the account, so it refunds automatically on failure instead of
  // leaving the buyer charged with nothing to show for it.
  if (itemsErr || !menuItemRows || menuItemRows.length !== menu_item_ids.length) {
    return json({ error: "One of these items is no longer available." }, 400);
  }
  if (menuItemRows.some((i) => i.listing_kind !== "digital")) {
    return json({ error: "One of these items is not a digital download." }, 400);
  }
  const bakerIds = new Set(menuItemRows.map((i) => i.user_id));
  if (bakerIds.size !== 1) {
    return json({ error: "These items are from different bakers and can't be checked out together." }, 400);
  }

  const bakerId = menuItemRows[0].user_id as string;
  const itemsById = new Map(menuItemRows.map((i) => [i.id as string, i]));

  const variantMenuItemIds = [...new Set(requestedLines.filter((l) => l.variant_id).map((l) => l.menu_item_id))];
  const { data: variantRows } = variantMenuItemIds.length
    ? await db.from("listing_variants").select("id, menu_item_id, label, price").in("menu_item_id", variantMenuItemIds).is("deleted_at", null)
    : { data: [] as { id: string; menu_item_id: string; label: string; price: number }[] };
  const variantsById = new Map((variantRows ?? []).map((v) => [v.id, v]));

  // One resolved line per requested line — never trust client price for a
  // variant pick, same reasoning as finalize-guest-physical-order.
  // releaseAt: a pre-sale line — its download / course link is held until then (release-presales).
  interface DigitalLine { menuItemId: string; name: string; variantId: string | null; variantLabel: string | null; unitPriceCents: number; digitalFilePath: string | null; isCourse: boolean; releaseAt: string | null; }
  const digitalLines: DigitalLine[] = [];
  for (const req of requestedLines) {
    const menuItem = itemsById.get(req.menu_item_id);
    if (!menuItem) return json({ error: "One of these items is no longer available." }, 400);
    if (req.variant_id) {
      const variant = variantsById.get(req.variant_id);
      if (!variant || variant.menu_item_id !== req.menu_item_id) {
        return json({ error: `"${menuItem.name}" — that option is no longer available.` }, 400);
      }
      digitalLines.push({
        menuItemId: req.menu_item_id, name: `${menuItem.name} — ${variant.label}`,
        variantId: variant.id, variantLabel: variant.label,
        unitPriceCents: Math.round(variant.price * 100), digitalFilePath: menuItem.digital_file_path, isCourse: !!menuItem.is_course,
        releaseAt: presaleRelease(menuItem),
      });
    } else {
      digitalLines.push({
        menuItemId: req.menu_item_id, name: menuItem.name, variantId: null, variantLabel: null,
        unitPriceCents: Math.round((((menuItem.marketplace_price_from ?? 0) > 0 ? menuItem.marketplace_price_from : menuItem.default_price) ?? 0) * 100),
        digitalFilePath: menuItem.digital_file_path, isCourse: !!menuItem.is_course,
        releaseAt: presaleRelease(menuItem),
      });
    }
  }

  const { data: bakerProfile } = await db
    .from("profiles")
    .select("business_name, user_name, email, stripe_connect_account_id")
    .eq("id", bakerId)
    .single();
  const bakerDisplayName = bakerProfile?.business_name?.trim() || bakerProfile?.user_name?.trim() || "Baker";
  const connectedAccountId = bakerProfile?.stripe_connect_account_id ?? null;

  // A digital cart is always single-baker, so the PaymentIntent
  // create-payment-intent made for this was a direct charge on that baker's
  // own connected account — verification must target the same account.
  // Never trust the client alone on payment success.
  let intent: { status: string; metadata?: Record<string, string>; application_fee_amount?: number | null; amount?: number } = { status: "succeeded", metadata: {} };
  let giftHold: GiftHold | null = null;
  if (giftOnly) {
    // Nothing was charged: the claimed hold is the payment, and its stored
    // metadata is what the PaymentIntent would have carried.
    const claimed = await claimGiftHold(db, gift_hold_id, bakerId, null);
    if (!claimed.ok) return json({ error: claimed.error }, 400);
    giftHold = claimed.hold;
    intent = { status: "succeeded", metadata: giftHold.metadata ?? {}, application_fee_amount: 0, amount: 0 };
  } else if (!freeOrder) try {
    intent = connectedAccountId
      ? await stripe.paymentIntents.retrieve(payment_intent_id, { stripeAccount: connectedAccountId })
      : await stripe.paymentIntents.retrieve(payment_intent_id);
  } catch {
    return json({ error: "Could not verify payment." }, 400);
  }
  if (intent.status !== "succeeded") {
    return json({ error: `Payment not confirmed. Status: ${intent.status}` }, 400);
  }

  // Past this point the charge is confirmed real (server-verified against
  // Stripe, not just trusted from the client). The buyer already paid the
  // baker, so the right outcome is to still deliver if at all possible —
  // is_listed_in_marketplace only gates whether a *new* purchase can start
  // (enforced in create-payment-intent, before the charge happens) and
  // shouldn't block fulfilling one that's already been paid for. Only a
  // genuinely undeliverable file (never attached, or storage can't sign it)
  // falls back to a refund, since there's nothing left to hand over.
  const feeTaken = !!connectedAccountId && (intent.application_fee_amount ?? 0) > 0;
  async function refundAndFail(errorMessage: string) {
    await releaseGiftHold(db, giftHold?.hold_id ?? (gift_hold_id || null));
    if (giftOnly) return json({ error: errorMessage + " Nothing was taken from your gift card — please try again." }, 400);
    if (freeOrder) return json({ error: errorMessage + " Please try again or contact the vendor." }, 400);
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

  const orderId = crypto.randomUUID();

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
  if (giftHold && !giftCartMatches(giftHold, giftLines(requestedLines.map((l) => ({ id: l.menu_item_id, variant: l.variant_id, qty: 1, bump: l.bump_of ?? null }))))) {
    return refundAndFail("Your cart changed after checkout started.");
  }

  // A pre-sale download may not have its file yet — it's only needed on release.
  const missingFile = digitalLines.find((l) => !l.digitalFilePath && !l.isCourse && !l.releaseAt);
  if (missingFile) return refundAndFail(`"${missingFile.name}" has no file attached.`);

  // "Only N" limits — claimed now that the charge is real; refunded if it just sold out.
  const overLimit = await claimSellLimits(db, digitalLines.map((l) => l.menuItemId));
  if (overLimit !== null) {
    const name = digitalLines.find((l) => l.menuItemId === overLimit)?.name ?? "This item";
    return refundAndFail(`Sorry — "${name}" just sold out.`);
  }

  // Apply the same percent-off promotion the PaymentIntent was charged
  // under (create-payment-intent stamps promo_code on the PI metadata for a
  // coded promo; automatic sales resolve identically from the code = null
  // path). Overwrites each line's authoritative unit price with the sale
  // price so the recorded order matches what was actually charged.
  {
    const promo = await resolvePromotions(
      bakerId,
      digitalLines.map((l) => ({
        menu_item_id: l.menuItemId, listing_kind: "digital",
        unit_price_cents: l.unitPriceCents, quantity: 1,
      })),
      freeOrder ? freePromoCode : ((intent.metadata?.promo_code as string) ?? null),
    );
    promo.lines.forEach((rl, i) => { digitalLines[i].unitPriceCents = rl.effective_unit_price_cents; });
    (await addonPrices(db, requestedLines)).forEach((cents, i) => { digitalLines[i].unitPriceCents = cents; });
    if (freeOrder) {
      if (promo.codeStatus !== "valid" || digitalLines.some((l) => l.unitPriceCents > 0)) {
        return json({ error: "This code no longer covers the full price — please go back and try again." }, 400);
      }
      // Claims the redemption before recording anything, so a code with a
      // use limit can't be stretched by firing this repeatedly.
      if (!(await redeemPromoCode(promo.codePromotionId, `free:${orderId}`))) {
        return json({ error: "This code has already been used up." }, 400);
      }
    } else {
      await redeemPromoCode(promo.codeStatus === "valid" ? promo.codePromotionId : null, payment_intent_id || `gift:${gift_hold_id}`);
    }
  }

  const subtotalCents = digitalLines.reduce((sum, l) => sum + l.unitPriceCents, 0);
  // Guest checkout: buyer pays exactly the item price(s) — Bakeri's service
  // charge comes out of the baker's cut instead (see create-payment-intent).
  const giftCents = giftHold?.amount_cents ?? 0;
  const platformFeeCents = Math.round(feeBaseAfterGift(subtotalCents, giftCents) * await vendorFeeRate(db, bakerId));
  const totalCents = subtotalCents;
  // A gift card order must come to exactly what it was priced at — nothing
  // else verifies the gift card share the way Stripe verifies a card charge.
  if (giftHold && (subtotalCents !== giftHold.items_cents || (!giftOnly && (intent.amount ?? 0) + giftCents !== totalCents))) {
    return refundAndFail("The price changed while you were checking out.");
  }

  // Already settled instantly if direct — record the real Stripe fee now so
  // this closes the payout loop immediately instead of waiting on
  // release-baker-payouts (whose sweep only runs for platform_custody orders).
  const settlement = connectedAccountId && !freeOrder && !giftOnly
    ? await readDirectChargeSettlement(stripe, payment_intent_id, connectedAccountId, platformFeeCents)
    : null;

  // One download entry per cart line, labelled with exactly what the buyer
  // chose (line.name carries any variant). A has_variants digital listing
  // shares one uploaded file across every option, so each DISTINCT file is
  // signed once and the URL reused across the lines that point at it — but
  // the buyer still gets a button per line so her receipt reads back as the
  // things she actually bought, each saving under its own name. The per-line
  // `&download=` filename is appended after signing (the token covers the
  // path + expiry, not the query string). If any file fails to sign, refund
  // the whole cart rather than partially deliver — same all-or-nothing
  // contract as every other failure path here.
  const signedByPath = new Map<string, string>();
  for (const path of new Set(digitalLines.filter((l) => !l.isCourse && !l.releaseAt).map((l) => l.digitalFilePath as string))) {
    const { data: signedUrlData, error: signedUrlErr } = await db.storage
      .from("digital-products")
      .createSignedUrl(path, SIGNED_URL_EXPIRY_SECONDS);
    if (signedUrlErr || !signedUrlData?.signedUrl) {
      console.error("createSignedUrl failed:", path, signedUrlErr?.message);
      return refundAndFail("We couldn't prepare your download.");
    }
    signedByPath.set(path, signedUrlData.signedUrl);
  }
  // A course has no file: its link (an enrollment) is filled in once the
  // order is recorded — see fillCourseLinks below.
  const downloads: { item_name: string; download_url: string; menu_item_id: string; kind?: string; release_at?: string }[] = digitalLines.map((line) => {
    // Pre-sale: nothing to hand over yet — the buyer sees "Arrives <date>".
    if (line.releaseAt) return { item_name: line.name, download_url: "", menu_item_id: line.menuItemId, ...(line.isCourse ? { kind: "course" } : {}), release_at: line.releaseAt };
    if (line.isCourse) return { item_name: line.name, download_url: "", menu_item_id: line.menuItemId, kind: "course" };
    const path = line.digitalFilePath as string;
    return {
      item_name: line.name,
      download_url: `${signedByPath.get(path)}&download=${encodeURIComponent(buildDownloadFilename(line.name, path))}`,
      menu_item_id: line.menuItemId,
    };
  });

  // Order name: the single item's name, or "First item + N more" for a
  // cart — matches create-guest-marketplace-order's convention.
  const orderName = digitalLines.length === 1 ? digitalLines[0].name : `${digitalLines[0].name} + ${digitalLines.length - 1} more`;

  const clientIp = getClientIp(req);
  const now = new Date().toISOString();

  const { error: orderErr } = await db.from("orders").insert({
    id: orderId,
    user_id: bakerId,
    order_name: orderName,
    baker_display_name: bakerDisplayName,
    customer_name,
    customer_phone: "",
    customer_email,
    due_date: now,
    status: "Confirmed",
    notes: "",
    is_paid: true,
    payment_note: freeOrder
      ? `Free — promo code ${freePromoCode.toUpperCase()} covered the full price`
      : giftHold
      ? `${giftPaymentNote(giftCents, totalCents - giftCents, giftHold.code)} (Bakeri service charge: $${(platformFeeCents / 100).toFixed(2)}, deducted from your payout)`
      : `Total charged: $${(totalCents / 100).toFixed(2)} (Bakeri service charge: $${(platformFeeCents / 100).toFixed(2)}, deducted from your payout)`,
    platform_fee_cents: platformFeeCents,
    deposit_amount: 0,
    deposit_note: "",
    fulfillment_type: "Digital",
    delivery_details: "",
    is_delivery: false,
    delivery_address: null,
    created_at: now,
    updated_at: now,
    color_name: "green",
    order_source: "marketplace",
    marketplace_status: "completed",
    completed_at: now,
    buyer_profile_id: null,
    buyer_display_name: customer_name,
    scheduled_pickup_date: null,
    payment_intent_id: freeOrder || giftOnly ? null : payment_intent_id,
    payment_status: freeOrder ? null : "captured",
    gift_card_id: giftHold?.gift_card_id ?? null,
    gift_card_cents: giftCents,
    payment_model: connectedAccountId ? "direct" : "platform_custody",
    reference_photo_count: 0,
    lead_channel: "website",
    ip_address: clientIp,
    ...(settlement ?? {}),
  });

  if (orderErr) {
    console.error("orders insert failed:", orderErr.message);
    return refundAndFail("Something went wrong recording your order.");
  }
  if (giftHold && !(await commitGiftHold(db, giftHold.hold_id, orderId))) {
    console.error("gift card commit failed for order", orderId);
  }

  const { error: itemInsertErr } = await db.from("order_items").insert(
    digitalLines.map((line) => ({
      id: crypto.randomUUID(),
      user_id: bakerId,
      order_id: orderId,
      recipe_id: null,
      // Recorded so resend-digital-download can resolve this line straight
      // back to its file instead of falling back to a listing-name match.
      menu_item_id: line.menuItemId,
      custom_name: line.name,
      quantity: 1,
      unit: "download",
      price_per_unit: line.unitPriceCents / 100,
      variant_id: line.variantId,
      variant_label: line.variantLabel,
      notes: "",
      presale_release_at: line.releaseAt,
      updated_at: now,
    }))
  );

  if (itemInsertErr) {
    console.error("order_items insert failed:", itemInsertErr.message);
    // Order already recorded and paid — don't fail the purchase over this.
  }

  // Best-effort, never blocks the response — this is a completed, already-
  // paid sale with no baker-accept step, so it's the baker's only
  // notification of the sale (same reasoning as finalize-guest-physical-order).
  const bakerEmail = await resolveBakerEmail(db, bakerId, bakerProfile?.email);
  if (bakerEmail) {
    const result = await sendBakerOrderEmail({
      db,
      bakerId,
      bakerEmail,
      items: digitalLines.map((line) => ({
        custom_name: line.name,
        quantity: 1,
        price_per_unit: line.unitPriceCents / 100,
        menu_item_id: line.menuItemId,
      })),
      customerName: customer_name,
      customerEmail: customer_email,
      totalCents,
      kind: "sale",
    });
    await logNotification(db, orderId, "baker_sale_email", result.ok ? "sent" : "failed", result.error);
  }

  // Push notification for the baker — reuses "new_order" as the
  // notification `type` so it routes identically to a ready_now/preorder
  // new-order push (NotificationClickRouter -> openBakerOrders; that type is
  // baker-only so no `audience` tag is needed). A digital sale inserts
  // straight into marketplace_status='completed' rather than 'pending', so
  // it never passes through trg_fn_marketplace_order_notify's INSERT branch
  // and would otherwise get no push at all — confirmed live 2026-08-24 (a
  // baker asking why she wasn't notified of her sales had nothing to do
  // with her device notification settings; this code path just never sent
  // one in the first place).
  const pushResult = await postWithRetry(
    `${SUPABASE_URL}/functions/v1/notify-marketplace`,
    {
      recipient_user_id: bakerId,
      title: "🎉 New Sale!",
      body: `${customer_name} bought ${orderName}`,
      data: { type: "new_order", order_id: orderId },
    },
    { anonKey: SUPABASE_ANON_KEY, webhookSecret: WEBHOOK_SECRET }
  );
  await logNotification(db, orderId, "baker_new_sale_push", pushResult.ok ? "sent" : "failed", pushResult.error, "push");

  // Deliver the buyer's download links from the server, not the browser.
  // digital-checkout.html / checkout.html used to fire this as a
  // `fetch(...).catch(()=>{})` after finalize returned — if the tab closed,
  // the connection dropped, or an in-app browser tore down the page first,
  // the buyer got nothing and nothing was logged (SUPPORT_LOG 2026-09-06:
  // whitneyr44@yahoo.com — baker sale email sent, no delivery email anywhere).
  // Best-effort, never blocks the paid sale; a failure is logged as
  // guest_digital_delivery/failed for resend-digital-download to pick up.
  await fillCourseLinks(db, downloads, { bakerId, email: customer_email, name: customer_name, orderId });
  // A pre-sale course is enrolled now (the spot is theirs) but its link goes out on opening day.
  downloads.forEach((d) => { if (d.release_at) d.download_url = ""; });
  const deliveryResult = await postWithRetry(
    `${SUPABASE_URL}/functions/v1/send-guest-digital-delivery-email`,
    { order_id: orderId, downloads },
    { anonKey: SUPABASE_ANON_KEY, webhookSecret: WEBHOOK_SECRET }
  );
  if (!deliveryResult.ok) {
    console.error("send-guest-digital-delivery-email failed:", deliveryResult.error);
    await logNotification(db, orderId, "guest_digital_delivery", "failed", deliveryResult.error);
  }

  return json({
    order_id: orderId,
    baker_name: bakerDisplayName,
    downloads,
    subtotal_cents: subtotalCents,
    platform_fee_cents: platformFeeCents,
    total_cents: totalCents,
    gift_card_cents: giftCents,
    expires_in_seconds: SIGNED_URL_EXPIRY_SECONDS,
  });
});
