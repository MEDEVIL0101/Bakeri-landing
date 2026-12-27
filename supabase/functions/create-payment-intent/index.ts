import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { PRESALE_COLS, presaleCheckoutError, presaleRelease } from "../_shared/presale.ts";
import { getStripeClient } from "../_shared/stripe.ts";
import { PLATFORM_FEE_RATE, parseTipCents, tipStripeFeeCoverCents } from "../_shared/fees.ts";
import { vendorFeeRate, vendorOnBasic, vendorPlanPaused } from "../_shared/vendorPlan.ts";
import { friendlyStripeError } from "../_shared/stripeErrors.ts";
import { currencyForCountry } from "../_shared/currency.ts";
import { resolvePromotions, type BaseLine } from "../_shared/promotions.ts";
import { addonPrices } from "../_shared/addon.ts";
import { PREORDER_COLS, dayOffError, loadDaysOff } from "../_shared/preorderDates.ts";
import { shippingCentsFor, countryCode, ShippingError } from "../_shared/shipping.ts";
import { GIFT_STATUS_MESSAGE, feeBaseAfterGift, finishGiftHold, giftLines, placeGiftHold, releaseGiftHold } from "../_shared/giftCards.ts";

const stripe = getStripeClient();

// Thrown by the hasDigital/hasPhysical validation blocks below (item gone,
// unlisted, sold out, or an unrecognized variant) — caught at the bottom
// and turned into the same 400 + friendly message shape those blocks used
// to return directly, before validation needed to happen inline inside a
// forEach rather than a plain for-loop with early returns.
class ValidationError extends Error {}

const SEVEN_DAYS_MS = 7 * 24 * 60 * 60 * 1000;
const DEPOSIT_FRACTION = 0.5; // 50% deposit for custom orders

interface CartItemPayload {
  listing_id: string;
  baker_id: string;
  name: string;
  quantity: number;
  price_from: number;
  listing_kind: "ready_now" | "preorder" | "custom" | "digital" | "physical";
  pickup_date?: string | null;
  // The date the buyer picked on a pre-order with several (baker_unavailable_dates check).
  chosen_preorder_date?: string | null;
  // A picked listing_variants row (see AddEditMenuItemView's Variants
  // toggle) — only ever set for a digital/physical item with has_variants.
  // price_from is NOT trusted for these; the real charge uses the
  // variant's own price fetched fresh below, same reasoning as re-fetching
  // the base listing itself instead of trusting the client's price_from.
  variant_id?: string | null;
  /** A limited-time add-on taken with this product (_shared/addon.ts). */
  bump_of?: string | null;
  /** Assorted box: the chosen size (menu_item_size_tiers) — its price is the charge. */
  tier_id?: string | null;
}

interface RequestBody {
  items: CartItemPayload[];
  currency?: string;
  tax_amount_cents?: number;
  // A storefront promo code the buyer entered, if any. Automatic sales
  // apply with no code. Re-validated + priced server-side (see
  // _shared/promotions.ts) — the client never decides the discount.
  promo_code?: string | null;
  // Ignored since 2026-12-11 — shipping is computed here (_shared/shipping.ts)
  // from the vendor's own fees and the destination country, never taken
  // from the client.
  shipping_fee_cents?: number;
  // Where shipped items are going — required when the cart has physical
  // items: the shop may only ship to some countries, at a per-country extra.
  shipping_address?: { country?: string | null } | null;
  // Storefront tip on a pickup (ready-now/preorder) cart — see the tip block
  // below. Rejected for any other cart.
  tip_cents?: number;
  // A gift card from this shop (_shared/giftCards.ts) — pays as much of the
  // order as its balance allows; the rest is charged by card.
  gift_card_code?: string | null;
}

type PaymentFlow = "immediate" | "setup_intent" | "deposit_and_save";

function detectPaymentFlow(items: CartItemPayload[]): PaymentFlow {
  if (items.some((i) => i.listing_kind === "custom")) {
    return "deposit_and_save";
  }
  // Pre-orders are paid at the point of sale (Harvey 2026-11-10), so there's
  // no card-hold to expire — only a pre-order sharing a cart with a held
  // Ready Now item still needs the save-the-card flow.
  if (items.every((i) => i.listing_kind !== "ready_now")) return "immediate";
  const now = Date.now();
  const hasFarPreorder = items.some((i) => {
    if (i.listing_kind !== "preorder" || !i.pickup_date) return false;
    const pickup = new Date(i.pickup_date).getTime();
    return pickup - now > SEVEN_DAYS_MS;
  });
  if (hasFarPreorder) return "setup_intent";
  return "immediate";
}

function getSupabaseClient() {
  return createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? ""
  );
}

interface BakerConnectRow {
  id: string;
  business_name: string | null;
  user_name: string | null;
  stripe_connect_account_id: string | null;
  stripe_connect_onboarding_complete: boolean;
  country: string | null;
}

// A storefront can't take a real checkout until its baker has finished
// Stripe Connect — otherwise there's no destination to eventually pay them
// out to. Checked against every baker present in the cart, not just the
// primary one, since a connect account can lapse between page load and
// submit.
async function fetchBakerConnectRows(bakerIds: string[]): Promise<BakerConnectRow[] | null> {
  const supabase = getSupabaseClient();
  const { data, error } = await supabase
    .from("profiles")
    .select("id, business_name, user_name, stripe_connect_account_id, stripe_connect_onboarding_complete, country")
    .in("id", bakerIds);
  if (error || !data || data.length !== bakerIds.length) return null;
  return data;
}

function allBakersStripeReady(rows: BakerConnectRow[]): boolean {
  return rows.every((p) => p.stripe_connect_onboarding_complete && p.stripe_connect_account_id);
}

// Both the app (CheckoutView.swift, real signed-in buyer) and the guest
// storefront (baker/checkout.html, digital-checkout.html — always just the
// anon key, no session) call this same endpoint. The service charge is only
// added to the customer's total for the app; a guest checkout pays exactly
// the item price and Bakeri's cut comes out of the baker's side instead —
// see _shared/fees.ts. Detected by whether the Authorization bearer
// resolves to a real signed-in user, not a client-supplied flag, since the
// fee side this determines shouldn't be something the client can choose.
async function isAuthenticatedBuyer(authHeader: string | null): Promise<boolean> {
  if (!authHeader) return false;
  const anonClient = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    { global: { headers: { Authorization: authHeader } } }
  );
  const { data: { user } } = await anonClient.auth.getUser();
  return Boolean(user);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, {
      headers: {
        "Access-Control-Allow-Origin": "*",
        // apikey added: this function had only ever been called from the
        // native app (URLSession, not subject to CORS at all) until
        // baker/checkout.html — a browser fetch() with an apikey header
        // fails preflight without it. No change to the function's own
        // logic; it already has no auth check either way.
        "Access-Control-Allow-Headers": "authorization, apikey, content-type",
      },
    });
  }

  // A gift card hold placed below — released if anything after it fails.
  let giftHoldId: string | null = null;
  try {
    const isApp = await isAuthenticatedBuyer(req.headers.get("Authorization"));
    const { items, currency: requestedCurrency = "cad", tax_amount_cents = 0, shipping_address = null, promo_code = null, tip_cents: rawTip = 0, gift_card_code = null }: RequestBody = await req.json();

    if (!items || items.length === 0) {
      return new Response(JSON.stringify({ error: "No items" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });
    }

    const paymentFlow = detectPaymentFlow(items);

    if (paymentFlow === "setup_intent") {
      return new Response(
        JSON.stringify({ error: "Use create-setup-intent for pre-sale orders beyond 7 days", payment_flow: "setup_intent" }),
        { status: 400, headers: { "Content-Type": "application/json" } }
      );
    }

    // Authoritative per-line price for any variant pick — never trust
    // price_from for these, filled in by the hasDigital/hasPhysical
    // validation blocks below before itemsTotalCents is computed.
    const authoritativePriceByIndex = new Map<number, number>();

    // Regular (non-deposit) orders now hold the funds — authorize at checkout,
    // capture only once the baker actually accepts the order (capture-payment,
    // called from MarketplaceOrderSheet's accept actions). If the baker never
    // accepts (declines, or the guest-order expiry cron times it out), the
    // authorization is simply cancelled — no charge, no non-refundable Stripe
    // fee. Digital and physical goods both capture immediately instead —
    // digital because there's no physical handoff to wait for, physical
    // because it's sold outright on purchase (decrements stock rather than
    // needing a baker accept step). A cart is always single-baker (its own
    // storefront mini-cart) and can hold multiple items of EITHER instant-
    // capture kind mixed together — checkout.html's digital+ship leg settles
    // as one combined PaymentIntent (see finalize-guest-digital-physical-order)
    // rather than one charge per kind — but never mixed with a pickup
    // (ready_now/preorder) or custom item, which stay manual-capture and
    // always get their own separate PaymentIntent.
    const hasDigital = items.some((i) => i.listing_kind === "digital");
    const hasPhysical = items.some((i) => i.listing_kind === "physical");
    const isInstantCaptureCart = items.every((i) => i.listing_kind === "digital" || i.listing_kind === "physical");
    // Pre-orders are charged at checkout like downloads and shipped goods
    // (Harvey 2026-11-10); only Ready Now items stay held until the baker
    // accepts (capture-payment treats an already-charged intent as captured).
    const chargeNow = items.every((i) => i.listing_kind === "digital" || i.listing_kind === "physical" || i.listing_kind === "preorder");
    const captureMethod = (paymentFlow === "deposit_and_save" || isInstantCaptureCart || chargeNow) ? "automatic" : "manual";

    // Everything below trusts client-supplied fields (name, price) with no
    // server-side check against the live menu_items row — for digital/
    // physical items that's the only gate before Stripe actually captures
    // money, so re-fetch every item here and reject anything the matching
    // finalize function would also reject, before the charge happens
    // instead of after. Without this, a listing that's been unpublished,
    // deleted, sold out, or had its file removed since the buyer loaded the
    // page still charges them in full, and they only find out once finalize
    // rejects it.
    if (hasDigital) {
      const supabase = getSupabaseClient();
      const digitalCartItems = items.filter((i) => i.listing_kind === "digital");
      const { data: digitalItems, error: digitalItemsErr } = await supabase
        .from("menu_items")
        .select(`id, name, listing_kind, is_listed_in_marketplace, digital_file_path, is_course, is_gift_card, has_variants, default_price, marketplace_price_from, ${PRESALE_COLS}`)
        .in("id", digitalCartItems.map((i) => i.listing_id));

      const itemsById = new Map((digitalItems ?? []).map((d) => [d.id, d]));
      const variantIds = digitalCartItems.filter((i) => i.variant_id).map((i) => i.listing_id);
      const { data: variantRows } = variantIds.length
        ? await supabase.from("listing_variants").select("id, menu_item_id, label, price")
            .in("menu_item_id", variantIds).is("deleted_at", null)
        : { data: [] };
      const variantsByItemId = new Map<string, { id: string; label: string; price: number }[]>();
      (variantRows ?? []).forEach((v) => {
        const list = variantsByItemId.get(v.menu_item_id) ?? [];
        list.push(v);
        variantsByItemId.set(v.menu_item_id, list);
      });

      // Iterates the full items array (not just digitalCartItems) so idx
      // stays aligned with authoritativePriceByIndex/items — a mixed
      // digital+physical cart interleaves both kinds in one array.
      items.forEach((cartItem, idx) => {
        if (cartItem.listing_kind !== "digital") return;
        const digitalItem = itemsById.get(cartItem.listing_id);
        if (digitalItemsErr || !digitalItem || digitalItem.listing_kind !== "digital") {
          throw new ValidationError("This item is no longer available.");
        }
        if (!digitalItem.is_listed_in_marketplace) {
          throw new ValidationError(`"${digitalItem.name}" is no longer available.`);
        }
        // Gift cards are bought on their own page (gift-card-purchase).
        if (digitalItem.is_gift_card) {
          throw new ValidationError(`"${digitalItem.name}" is a gift card — please buy it on its own from the shop.`);
        }
        const presaleErr = presaleCheckoutError(digitalItem, cartItem.quantity ?? 1);
        if (presaleErr) throw new ValidationError(presaleErr);
        // A pre-sale download can be sold before its file is up — it's sent on release.
        if (!digitalItem.digital_file_path && !digitalItem.is_course && !presaleRelease(digitalItem)) {
          throw new ValidationError(`"${digitalItem.name}" has no file attached yet — contact the baker.`);
        }
        if (cartItem.variant_id) {
          const variant = (variantsByItemId.get(cartItem.listing_id) ?? []).find((v) => v.id === cartItem.variant_id);
          if (!variant) {
            throw new ValidationError(`"${digitalItem.name}" — that option is no longer available.`);
          }
          authoritativePriceByIndex.set(idx, variant.price);
        } else {
          // Non-variant: use the live listing price, not the client's
          // price_from — promotions are then applied on top server-side.
          const base = ((digitalItem.marketplace_price_from ?? 0) > 0
            ? digitalItem.marketplace_price_from
            : digitalItem.default_price) ?? 0;
          authoritativePriceByIndex.set(idx, base);
        }
      });
    }

    if (hasPhysical) {
      const supabase = getSupabaseClient();
      const physicalCartItems = items.filter((i) => i.listing_kind === "physical");
      const { data: physicalItems, error: physicalItemsErr } = await supabase
        .from("menu_items")
        .select(`id, name, listing_kind, is_listed_in_marketplace, available_qty_today, has_variants, default_price, marketplace_price_from, ${PRESALE_COLS}`)
        .in("id", physicalCartItems.map((i) => i.listing_id));

      const itemsById = new Map((physicalItems ?? []).map((d) => [d.id, d]));
      const variantIds = physicalCartItems.filter((i) => i.variant_id).map((i) => i.listing_id);
      const { data: variantRows } = variantIds.length
        ? await supabase.from("listing_variants").select("id, menu_item_id, label, price, stock_qty")
            .in("menu_item_id", variantIds).is("deleted_at", null)
        : { data: [] };
      const variantsByItemId = new Map<string, { id: string; label: string; price: number; stock_qty: number }[]>();
      (variantRows ?? []).forEach((v) => {
        const list = variantsByItemId.get(v.menu_item_id) ?? [];
        list.push(v);
        variantsByItemId.set(v.menu_item_id, list);
      });

      items.forEach((cartItem, idx) => {
        if (cartItem.listing_kind !== "physical") return;
        const physicalItem = itemsById.get(cartItem.listing_id);
        if (physicalItemsErr || !physicalItem || physicalItem.listing_kind !== "physical") {
          throw new ValidationError("This item is no longer available.");
        }
        if (!physicalItem.is_listed_in_marketplace) {
          throw new ValidationError(`"${physicalItem.name}" is no longer available.`);
        }
        const presaleErr = presaleCheckoutError(physicalItem, cartItem.quantity ?? 1);
        if (presaleErr) throw new ValidationError(presaleErr);
        if (cartItem.variant_id) {
          const variant = (variantsByItemId.get(cartItem.listing_id) ?? []).find((v) => v.id === cartItem.variant_id);
          if (!variant) {
            throw new ValidationError(`"${physicalItem.name}" — that option is no longer available.`);
          }
          if ((variant.stock_qty ?? 0) < cartItem.quantity) {
            throw new ValidationError(`"${physicalItem.name} — ${variant.label}" doesn't have enough stock left.`);
          }
          authoritativePriceByIndex.set(idx, variant.price);
        } else {
          if ((physicalItem.available_qty_today ?? 0) < cartItem.quantity) {
            throw new ValidationError(`"${physicalItem.name}" doesn't have enough stock left.`);
          }
          const base = ((physicalItem.marketplace_price_from ?? 0) > 0
            ? physicalItem.marketplace_price_from
            : physicalItem.default_price) ?? 0;
          authoritativePriceByIndex.set(idx, base);
        }
      });
    }

    // Pickup/preorder/custom carts stay manual-capture (see the payment_flow
    // doc above) and go through a baker-accept before the hold is captured,
    // but the accept step just shows whatever price is already on the order
    // — nothing there catches a client that sent a fabricated price_from.
    // Re-fetch the live listing price the same way digital/physical do
    // above so the authorization (and the order row create-marketplace-
    // orders writes from it) can never be priced off anything but the
    // baker's actual listing.
    const hasPickupOrCustom = items.some(
      (i) => i.listing_kind === "ready_now" || i.listing_kind === "preorder" || i.listing_kind === "custom"
    );
    if (hasPickupOrCustom) {
      const supabase = getSupabaseClient();
      const pickupCartItems = items.filter(
        (i) => i.listing_kind === "ready_now" || i.listing_kind === "preorder" || i.listing_kind === "custom"
      );
      const { data: pickupItems, error: pickupItemsErr } = await supabase
        .from("menu_items")
        .select(`id, user_id, name, listing_kind, is_listed_in_marketplace, default_price, marketplace_price_from, ${PREORDER_COLS}`)
        .in("id", pickupCartItems.map((i) => i.listing_id));

      const itemsById = new Map((pickupItems ?? []).map((d) => [d.id, d]));
      const variantIds = pickupCartItems.filter((i) => i.variant_id).map((i) => i.listing_id);
      const { data: variantRows } = variantIds.length
        ? await supabase.from("listing_variants").select("id, menu_item_id, label, price")
            .in("menu_item_id", variantIds).is("deleted_at", null)
        : { data: [] };
      const variantsByItemId = new Map<string, { id: string; label: string; price: number }[]>();
      (variantRows ?? []).forEach((v) => {
        const list = variantsByItemId.get(v.menu_item_id) ?? [];
        list.push(v);
        variantsByItemId.set(v.menu_item_id, list);
      });
      // Pre-orders can't land on a day the vendor marked off.
      const preorderVendor = (pickupItems ?? []).find((d) => d.listing_kind === "preorder")?.user_id;
      const daysOff = preorderVendor ? await loadDaysOff(supabase, preorderVendor) : new Set<string>();
      // Assorted boxes are priced by the chosen size, not the listing's base price.
      const tierIds = pickupCartItems.map((i) => i.tier_id).filter(Boolean) as string[];
      const { data: tierRows } = tierIds.length
        ? await supabase.from("menu_item_size_tiers").select("id, menu_item_id, label, price").in("id", tierIds).is("deleted_at", null)
        : { data: [] };
      const tiersById = new Map((tierRows ?? []).map((t) => [t.id, t]));

      items.forEach((cartItem, idx) => {
        if (
          cartItem.listing_kind !== "ready_now" &&
          cartItem.listing_kind !== "preorder" &&
          cartItem.listing_kind !== "custom"
        ) return;
        const pickupItem = itemsById.get(cartItem.listing_id);
        if (pickupItemsErr || !pickupItem || pickupItem.listing_kind !== cartItem.listing_kind) {
          throw new ValidationError("This item is no longer available.");
        }
        if (!pickupItem.is_listed_in_marketplace) {
          throw new ValidationError(`"${pickupItem.name}" is no longer available.`);
        }
        if (pickupItem.listing_kind === "preorder") {
          const offErr = dayOffError(pickupItem, cartItem.chosen_preorder_date, daysOff);
          if (offErr) throw new ValidationError(offErr);
        }
        if (cartItem.tier_id) {
          const tier = tiersById.get(cartItem.tier_id);
          if (!tier || tier.menu_item_id !== cartItem.listing_id) {
            throw new ValidationError(`"${pickupItem.name}" — that size is no longer available.`);
          }
          authoritativePriceByIndex.set(idx, Number(tier.price));
        } else if (cartItem.variant_id) {
          const variant = (variantsByItemId.get(cartItem.listing_id) ?? []).find((v) => v.id === cartItem.variant_id);
          if (!variant) {
            throw new ValidationError(`"${pickupItem.name}" — that option is no longer available.`);
          }
          authoritativePriceByIndex.set(idx, variant.price);
        } else {
          const base = ((pickupItem.marketplace_price_from ?? 0) > 0
            ? pickupItem.marketplace_price_from
            : pickupItem.default_price) ?? 0;
          authoritativePriceByIndex.set(idx, base);
        }
      });
    }

    // ── Promotions ──
    // Apply active percent-off sales (+ a valid code) to the authoritative
    // per-line base prices. Every listing kind is now server-priced above;
    // the discount itself is always server-computed.
    const promoBaseLines: BaseLine[] = items.map((item, idx) => ({
      menu_item_id: item.listing_id,
      listing_kind: item.listing_kind,
      unit_price_cents: Math.round((authoritativePriceByIndex.get(idx) ?? item.price_from) * 100),
      quantity: item.quantity,
    }));
    const promo = await resolvePromotions(items[0]?.baker_id ?? "", promoBaseLines, promo_code);
    promo.lines.forEach((rl, idx) => {
      authoritativePriceByIndex.set(idx, rl.effective_unit_price_cents / 100);
    });
    // Add-ons at their offer price (digital lines only).
    (await addonPrices(getSupabaseClient(), items.map((i) => ({
      menu_item_id: i.listing_id, variant_id: i.variant_id ?? null, bump_of: i.listing_kind === "digital" ? (i.bump_of ?? null) : null,
    })))).forEach((cents, idx) => authoritativePriceByIndex.set(idx, cents / 100));

    const itemsTotalCents = Math.round(
      items.reduce((sum, item, idx) => sum + (authoritativePriceByIndex.get(idx) ?? item.price_from) * item.quantity, 0) * 100
    );
    // Shipping — computed here from the vendor's own fees and where it's
    // going (_shared/shipping.ts); refuses a country the shop doesn't ship
    // to. A pass-through the platform doesn't take a cut of, not part of
    // the service-charge base below. A ship cart is always single-vendor.
    let shippingCents = 0;
    let shipCountry: string | null = null;
    if (hasPhysical) {
      shipCountry = countryCode(shipping_address?.country);
      try {
        shippingCents = await shippingCentsFor(
          getSupabaseClient(),
          items.find((i) => i.listing_kind === "physical")!.baker_id,
          items.flatMap((item, idx) => item.listing_kind === "physical"
            ? [{ menuItemId: item.listing_id, lineTotalCents: Math.round((authoritativePriceByIndex.get(idx) ?? item.price_from) * item.quantity * 100) }]
            : []),
          shipping_address?.country,
        );
      } catch (e) {
        if (e instanceof ShippingError) throw new ValidationError(e.message);
        throw e;
      }
    }
    const fullTotalCents = itemsTotalCents + (tax_amount_cents ?? 0) + shippingCents;

    // For deposit flow: deposit is 50% of items total only (tax due at final payment)
    const depositAmountCents = paymentFlow === "deposit_and_save"
      ? Math.round(itemsTotalCents * DEPOSIT_FRACTION)
      : null;

    // Service charge — computed off the pre-tax item/deposit base (tax is a
    // pass-through, not something the platform takes a cut of).
    //
    // Guest/website checkout: NOT added to the customer's charge — the
    // customer pays exactly the item/deposit price, and Bakeri's one 5% cut
    // comes entirely out of the baker's side (applicationFeeCents below).
    //
    // App: added to what the customer pays AND taken from the baker's side
    // — both parties pay their own 5% (2026-08-02 decision), so Bakeri
    // collects platformFeeCents twice: once already embedded in chargeCents
    // via the customer's added fee, once more carved out of the baker's own
    // base price. See _shared/fees.ts.
    // Rate by the vendor's plan (Starter 5%, Pro 0%); multi-vendor carts
    // (dormant marketplace path) keep the standard rate.
    const feeVendorIDs = [...new Set(items.map((i) => i.baker_id))];
    const feeRate = feeVendorIDs.length === 1 ? await vendorFeeRate(getSupabaseClient(), feeVendorIDs[0]) : PLATFORM_FEE_RATE;
    let platformFeeCents = Math.round((depositAmountCents ?? itemsTotalCents) * feeRate);

    // Tip (storefront pickup carts only): the vendor keeps all of it — not in
    // the platform-fee base above, and Bakeri covers Stripe's % on it via a
    // smaller application fee. Only when the vendor has tips turned on.
    let tipCents = 0;
    if (rawTip) {
      const tipEligible = !isApp && paymentFlow === "immediate" && !isInstantCaptureCart
        && new Set(items.map((i) => i.baker_id)).size === 1;
      if (!tipEligible) throw new ValidationError("Tips can't be added to this order.");
      const { data: tipProfile } = await getSupabaseClient()
        .from("profiles").select("tips_enabled").eq("id", items[0].baker_id).single();
      if (tipProfile?.tips_enabled !== true) throw new ValidationError("This shop isn't accepting tips.");
      try {
        tipCents = parseTipCents(rawTip, itemsTotalCents);
      } catch (e) {
        throw new ValidationError((e as Error).message);
      }
    }

    let chargeCents = (depositAmountCents ?? fullTotalCents) + (isApp ? platformFeeCents : 0) + tipCents;

    // ── Gift card ──
    // Storefront downloads and shipped orders (charged in full right away,
    // one shop). The card pays as much as it can; Bakeri's fee is then only
    // on the part paid by bank card (_shared/giftCards.ts).
    let giftCents = 0;
    const giftCode = (gift_card_code ?? "").trim();
    if (giftCode && chargeCents > 0) {
      const giftShop = new Set(items.map((i) => i.baker_id));
      // Storefront checkouts of one shop; not custom-order deposits (a quote pays later).
      if (isApp || paymentFlow !== "immediate" || giftShop.size !== 1) {
        throw new ValidationError("Gift cards can't be used on this order.");
      }
      const held = await placeGiftHold(getSupabaseClient(), {
        bakerId: items[0].baker_id, code: giftCode, totalCents: chargeCents, itemsCents: itemsTotalCents, shippingCents,
        items: giftLines(items.map((i) => ({ id: i.listing_id, variant: i.variant_id ?? i.tier_id ?? null, qty: i.quantity, bump: i.listing_kind === "digital" ? (i.bump_of ?? null) : null }))),
      });
      if (held.status !== "ok" || !held.hold_id) {
        throw new ValidationError(GIFT_STATUS_MESSAGE[held.status] ?? "We couldn't apply that gift card — please try again.");
      }
      giftHoldId = held.hold_id;
      giftCents = held.amount_cents ?? 0;
      chargeCents -= giftCents;
      platformFeeCents = Math.round(feeBaseAfterGift(itemsTotalCents, giftCents) * feeRate);
    }
    const applicationFeeCents = Math.max(0, (isApp ? platformFeeCents * 2 : platformFeeCents) - tipStripeFeeCoverCents(tipCents));

    // A promo code can take the whole order to $0 (a giveaway "WINNER"
    // code). Stripe can't create a $0 PaymentIntent, and the rejection used
    // to surface as the generic "payment setup needs attention" error — the
    // vendor's setup was fine (cookiesbysteph, 2026-10-25). A free
    // download-only cart skips Stripe entirely: digital-checkout.html sends
    // it straight to finalize-guest-digital-order, which re-resolves the
    // promo itself and only records it if it's still $0. Anything that
    // needs a pickup/shipping handoff still goes through a card hold, so a
    // free one of those can't be placed online.
    if (chargeCents === 0 && !giftHoldId) {
      if (hasDigital && !hasPhysical && isInstantCaptureCart && promo.totalDiscountCents > 0) {
        return new Response(
          JSON.stringify({ free_order: true, amount_cents: 0, tax_cents: 0 }),
          { headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" } }
        );
      }
      throw new ValidationError("This discount covers the whole order, so it can't be paid online. Please contact the vendor directly to claim it.");
    }
    // Stripe's card minimum (50¢ in CAD/USD).
    if (chargeCents < 50 && !(giftHoldId && chargeCents === 0)) {
      throw new ValidationError("Card payments must be at least $0.50 — please contact the vendor directly to complete this order.");
    }

    const bakerIDs = [...new Set(items.map((i) => i.baker_id))];

    const bakerRows = await fetchBakerConnectRows(bakerIDs);
    if (!bakerRows || !allBakersStripeReady(bakerRows)) {
      // Named, not generic — a guest has no context for "this baker" when
      // they're mid-checkout on a specific storefront.
      const notReadyNames = (bakerRows ?? [])
        .filter((r) => !(r.stripe_connect_onboarding_complete && r.stripe_connect_account_id))
        .map((r) => r.business_name?.trim() || r.user_name?.trim() || "This baker");
      const bakerLabel = notReadyNames.length > 0 ? [...new Set(notReadyNames)].join(" and ") : "This baker";
      await releaseGiftHold(getSupabaseClient(), giftHoldId);
      return new Response(
        JSON.stringify({ error: `${bakerLabel} hasn't finished setting up payments yet. Check back soon!` }),
        { status: 400, headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" } }
      );
    }

    // A shop whose Bakeri plan has lapsed takes no new orders (its
    // storefront already shows ordering off). Checked before any card hold.
    for (const id of bakerIDs) {
      if (await vendorPlanPaused(getSupabaseClient(), id)) {
        const row = bakerRows.find((r) => r.id === id);
        const name = row?.business_name?.trim() || row?.user_name?.trim() || "This vendor";
        await releaseGiftHold(getSupabaseClient(), giftHoldId);
        return new Response(
          JSON.stringify({ error: `${name} isn't taking orders right now.` }),
          { status: 400, headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" } }
        );
      }
    }

    // A shop on the Basic plan takes no card payments through Bakeri: custom
    // requests reach it without checkout, and the vendor collects payment.
    for (const id of bakerIDs) {
      if (!(await vendorOnBasic(getSupabaseClient(), id))) continue;
      await releaseGiftHold(getSupabaseClient(), giftHoldId);
      return new Response(
        JSON.stringify({ error: "This shop takes payment directly, not by card through Bakeri. Please contact them to pay." }),
        { status: 400, headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" } }
      );
    }

    const metadata: Record<string, string> = {
      baker_ids: bakerIDs.join(","),
      item_count: String(items.length),
      payment_flow: paymentFlow,
      platform_fee_cents: String(platformFeeCents),
    };
    // So the matching finalize function discounts identically and can bump
    // a code's redemption count. Only set when a code was actually applied.
    if (promo.codeStatus === "valid" && promo.codePromotionId) {
      metadata.promo_code = (promo_code ?? "").trim().toUpperCase();
      metadata.promo_promotion_id = promo.codePromotionId;
    }
    if (promo.totalDiscountCents > 0) {
      metadata.promo_discount_cents = String(promo.totalDiscountCents);
    }
    // create-guest-marketplace-order records the tip from here, never from the client.
    if (tipCents > 0) metadata.tip_cents = String(tipCents);
    // The finalize functions record exactly this shipping, and refuse an
    // address in a different country from the one it was priced for.
    if (hasPhysical) {
      metadata.shipping_cents = String(shippingCents);
      if (shipCountry) metadata.ship_country = shipCountry;
    }

    if (giftHoldId) {
      metadata.gift_hold_id = giftHoldId;
      metadata.gift_cents = String(giftCents);
    }
    // The gift card covers the whole order — no card payment at all. The
    // page sends the hold straight to finalize, which records the order.
    if (giftHoldId && chargeCents === 0) {
      await finishGiftHold(getSupabaseClient(), giftHoldId, metadata, null);
      return new Response(
        JSON.stringify({ gift_covered: true, gift_hold_id: giftHoldId, gift_cents: giftCents, amount_cents: 0, shipping_cents: shippingCents }),
        { headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" } }
      );
    }

    const isSingleBaker = bakerIDs.length === 1;
    const paymentModel: "direct" | "platform_custody" = isSingleBaker ? "direct" : "platform_custody";
    // Direct charges must be in a currency the connected account's own
    // country supports — derive from the baker's real country rather than
    // trusting a client-supplied value. The multi-baker (dormant) platform-
    // custody path has no single connected account to match, so it keeps
    // the client-requested/default currency.
    const currency = isSingleBaker ? currencyForCountry(bakerRows[0].country) : requestedCurrency;

    const createParams: Record<string, unknown> = {
      amount: chargeCents,
      currency,
      capture_method: captureMethod,
      automatic_payment_methods: { enabled: true },
      metadata,
    };

    if (paymentFlow === "deposit_and_save") {
      createParams.setup_future_usage = "off_session";
    }

    let intent;
    let connectedAccountId: string | null = null;

    if (isSingleBaker) {
      // Direct charge: created on the baker's own connected account, so
      // funds settle instantly and Stripe's fee is deducted from the
      // baker's balance automatically. application_fee_amount is
      // applicationFeeCents (see above) — one 5% cut for a guest order,
      // taken entirely from the baker; two 5% cuts for an app order (the
      // customer's added fee plus a matching cut from the baker's own base).
      connectedAccountId = bakerRows[0].stripe_connect_account_id!;
      createParams.application_fee_amount = applicationFeeCents;
      intent = await stripe.paymentIntents.create(
        // deno-lint-ignore no-explicit-any
        createParams as any,
        { stripeAccount: connectedAccountId }
      );
    } else {
      // Multi-baker cart (dormant today — unreachable until the cross-baker
      // marketplace reopens): unchanged platform-custody model. Charge lands
      // in Bakeri's own balance; release-baker-payouts sweeps each baker's
      // cut out later.
      // deno-lint-ignore no-explicit-any
      intent = await stripe.paymentIntents.create(createParams as any);
    }
    if (giftHoldId) await finishGiftHold(getSupabaseClient(), giftHoldId, metadata, intent.id);

    return new Response(
      JSON.stringify({
        payment_intent_id: intent.id,
        client_secret: intent.client_secret,
        amount_cents: chargeCents,
        capture_method: captureMethod,
        payment_flow: paymentFlow,
        deposit_amount_cents: depositAmountCents,
        platform_fee_cents: platformFeeCents,
        tip_cents: tipCents,
        shipping_cents: shippingCents,
        payment_model: paymentModel,
        stripe_connect_account_id: connectedAccountId,
        gift_hold_id: giftHoldId,
        gift_cents: giftCents,
      }),
      {
        headers: {
          "Content-Type": "application/json",
          "Access-Control-Allow-Origin": "*",
        },
      }
    );
  } catch (err: unknown) {
    await releaseGiftHold(getSupabaseClient(), giftHoldId);
    if (err instanceof ValidationError) {
      return new Response(JSON.stringify({ error: err.message }), {
        status: 400,
        headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
      });
    }
    return new Response(JSON.stringify({ error: friendlyStripeError(err) }), {
      status: 500,
      headers: {
        "Content-Type": "application/json",
        "Access-Control-Allow-Origin": "*",
      },
    });
  }
});
