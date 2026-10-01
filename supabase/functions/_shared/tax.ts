// Stripe Tax for vendor storefronts.
//
// Bakeri is a software platform: every vendor is the seller of record (direct
// charges on their own Standard connected account) and owns their own tax
// registrations, set up in their Stripe dashboard. Bakeri's job is only to:
//   1. say WHAT each line is (a Stripe product tax code — see taxCodeFor),
//      including quantity rules Stripe doesn't model (Canada's "6 or more
//      single servings" bakery rule), and
//   2. say WHERE the sale happens (pickup location, shipping address, or the
//      buyer's IP for downloads).
// Stripe works out jurisdiction, rate and taxability from the vendor's own
// registrations. A vendor with no active tax settings is charged no tax.
//
// Calls go straight to Stripe's REST API rather than the shared SDK client:
// the pinned SDK (stripe@13.11.0) predates the Tax Settings endpoint.
// Recording (tax transactions) + refund reversals happen in
// stripe-connect-webhook off payment_intent.succeeded / charge.refunded, so
// every charge path is covered without each one wiring it up separately.

const STRIPE_API = "https://api.stripe.com/v1";

// ── Product tax codes ──────────────────────────────────────────────────────
// What a vendor picks per listing ("What is this?" in the listing editor).
// Stored in menu_items.tax_category.
export type TaxCategory =
  | "sweet_single_serving" // cupcakes, muffins, tarts, brownies, donuts, pastries
  | "cookies"              // cookies/biscuits
  | "plain_bread"          // loaves, bagels, rolls, plain croissants
  | "specialty_bread"      // artisan/flavoured breads
  | "whole_item"           // whole cakes, pies, anything large/shareable
  | "candy"                // fudge, chocolates, confections (no flour)
  | "prepared_food"        // hot or ready-to-eat meals, sandwiches, drinks
  | "general_merchandise"; // non-food physical goods (merch, tools, gift items)

// Pre-2026-10 values, still present on older rows until the migration runs.
const LEGACY: Record<string, TaxCategory> = {
  sweetened_single_serving: "sweet_single_serving",
};

const CODES = {
  grocery: "txcd_40040000",        // Food for non-immediate consumption
  prepared: "txcd_40060003",       // Food for immediate consumption
  plainBread: "txcd_40040021",
  specialtyBread: "txcd_40040022",
  cookies: "txcd_40070006",        // Biscuits/Cookies - plain
  candy: "txcd_40100001",
  tangible: "txcd_99999999",       // General - tangible goods
  digital: "txcd_10302000",        // Digital books - downloaded, permanent rights
};

export function normalizeCategory(raw: string | null | undefined, listingKind: string): TaxCategory {
  const v = LEGACY[raw ?? ""] ?? raw;
  const known: TaxCategory[] = [
    "sweet_single_serving", "cookies", "plain_bread", "specialty_bread",
    "whole_item", "candy", "prepared_food", "general_merchandise",
  ];
  if (v && (known as string[]).includes(v)) return v as TaxCategory;
  // Physical (shipped) listings default to merchandise; everything else
  // defaults to the most common bakery item.
  return listingKind === "physical" ? "general_merchandise" : "sweet_single_serving";
}

export interface TaxableLine {
  listingKind: string;          // ready_now | preorder | custom | digital | physical | ...
  category: TaxCategory;
  quantity: number;
  unitWeightGrams?: number | null;
}

// Canada (GST/HST): single servings of sweet baked goods are taxable when
// sold in quantities of fewer than six, zero-rated (basic groceries) at six
// or more. A single serving is 230g or less. Counted across the whole order.
function isCanadianSingleServing(l: TaxableLine): boolean {
  if (l.category !== "sweet_single_serving" && l.category !== "cookies") return false;
  return l.unitWeightGrams == null || l.unitWeightGrams <= 230;
}

/** Stripe tax code for each line, in order. `country` is the vendor's. */
export function taxCodesFor(lines: TaxableLine[], country: string): string[] {
  const canadianServings = lines
    .filter(isCanadianSingleServing)
    .reduce((n, l) => n + l.quantity, 0);

  return lines.map((l) => {
    if (l.listingKind === "digital") return CODES.digital;

    if (country === "CA" && isCanadianSingleServing(l)) {
      return canadianServings >= 6 ? CODES.grocery : CODES.prepared;
    }

    switch (l.category) {
      case "cookies": return CODES.cookies;
      case "plain_bread": return CODES.plainBread;
      case "specialty_bread": return CODES.specialtyBread;
      case "candy": return CODES.candy;
      case "prepared_food": return CODES.prepared;
      case "general_merchandise": return CODES.tangible;
      case "sweet_single_serving":
      case "whole_item":
      default:
        return CODES.grocery;
    }
  });
}

// ── Stripe REST helpers ────────────────────────────────────────────────────

function encodeForm(obj: Record<string, unknown>, prefix = ""): string[] {
  const parts: string[] = [];
  for (const [k, v] of Object.entries(obj)) {
    if (v === undefined || v === null) continue;
    const key = prefix ? `${prefix}[${k}]` : k;
    if (Array.isArray(v)) {
      v.forEach((item, i) => {
        if (typeof item === "object") parts.push(...encodeForm(item as Record<string, unknown>, `${key}[${i}]`));
        else parts.push(`${encodeURIComponent(`${key}[${i}]`)}=${encodeURIComponent(String(item))}`);
      });
    } else if (typeof v === "object") {
      parts.push(...encodeForm(v as Record<string, unknown>, key));
    } else {
      parts.push(`${encodeURIComponent(key)}=${encodeURIComponent(String(v))}`);
    }
  }
  return parts;
}

export class TaxError extends Error {
  constructor(message: string, public code?: string) { super(message); }
}

async function stripeRequest(
  method: "GET" | "POST",
  path: string,
  account: string,
  body?: Record<string, unknown>,
  idempotencyKey?: string,
  // deno-lint-ignore no-explicit-any
): Promise<any> {
  const res = await fetch(`${STRIPE_API}${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${Deno.env.get("STRIPE_SECRET_KEY") ?? ""}`,
      "Stripe-Account": account,
      "Content-Type": "application/x-www-form-urlencoded",
      ...(idempotencyKey ? { "Idempotency-Key": idempotencyKey } : {}),
    },
    body: body ? encodeForm(body).join("&") : undefined,
  });
  const json = await res.json();
  if (!res.ok) {
    throw new TaxError(json?.error?.message ?? `Stripe ${res.status}`, json?.error?.code);
  }
  return json;
}

// ── Vendor tax settings ────────────────────────────────────────────────────

export interface TaxStatus {
  active: boolean;
  status: string;               // "active" | "pending"
  missingFields: string[];
  headOffice: TaxAddress | null;
  registrations: { country: string; state: string | null; status: string }[];
}

export async function getTaxStatus(account: string): Promise<TaxStatus> {
  const settings = await stripeRequest("GET", "/tax/settings", account);
  let registrations: TaxStatus["registrations"] = [];
  try {
    const regs = await stripeRequest("GET", "/tax/registrations?status=all&limit=100", account);
    // deno-lint-ignore no-explicit-any
    registrations = (regs.data ?? []).map((r: any) => ({
      country: r.country,
      state: r.country_options?.[r.country.toLowerCase()]?.province
        ?? r.country_options?.[r.country.toLowerCase()]?.state ?? null,
      status: r.status,
    }));
  } catch {
    // Registrations are informational for the app — never block on them.
  }
  return {
    active: settings.status === "active",
    status: settings.status,
    missingFields: settings.status_details?.pending?.missing_fields ?? [],
    headOffice: settings.head_office?.address ?? null,
    registrations,
  };
}

// ── Calculation ────────────────────────────────────────────────────────────

export interface TaxAddress {
  line1?: string | null;
  line2?: string | null;
  city?: string | null;
  state?: string | null;
  postal_code?: string | null;
  country: string;
}

export interface CalcLine {
  amountCents: number;          // line total (unit price × quantity), pre-tax
  quantity: number;
  reference: string;
  taxCode: string;
}

export interface TaxResult {
  taxCents: number;
  calculationId: string | null;
  // Whether the vendor's Stripe Tax settings are active — callers sync this
  // to profiles.is_gst_registered so the storefront knows to mention tax.
  collectsTax: boolean;
}

/**
 * Tax for one charge on a vendor's account. Returns zero (and no
 * calculation) when the vendor hasn't set up Stripe Tax — they aren't
 * collecting tax. Throws TaxError when the vendor IS set up but Stripe
 * can't place the customer (bad/missing address), so checkout stops
 * instead of under-collecting.
 */
export async function calculateTax(opts: {
  account: string;
  currency: string;
  lines: CalcLine[];
  shippingCents?: number;
  address?: TaxAddress | null;   // where the sale happens
  ipAddress?: string | null;     // fallback for downloads
}): Promise<TaxResult> {
  const settings = await stripeRequest("GET", "/tax/settings", opts.account);
  if (settings.status !== "active") return { taxCents: 0, calculationId: null, collectsTax: false };

  const lines = opts.lines.filter((l) => l.amountCents > 0);
  if (lines.length === 0) return { taxCents: 0, calculationId: null, collectsTax: true };

  let customerDetails: Record<string, unknown>;
  if (opts.address?.country) {
    customerDetails = { address: opts.address, address_source: "shipping" };
  } else if (opts.ipAddress) {
    customerDetails = { ip_address: opts.ipAddress };
  } else {
    throw new TaxError("We couldn't work out sales tax for this order. Please check the address and try again.");
  }

  try {
    const calc = await stripeRequest("POST", "/tax/calculations", opts.account, {
      currency: opts.currency,
      customer_details: customerDetails,
      line_items: lines.map((l) => ({
        amount: l.amountCents,
        quantity: l.quantity,
        reference: l.reference,
        tax_code: l.taxCode,
        tax_behavior: "exclusive",
      })),
      shipping_cost: opts.shippingCents && opts.shippingCents > 0
        ? { amount: opts.shippingCents, tax_behavior: "exclusive" }
        : undefined,
    });
    return { taxCents: calc.tax_amount_exclusive ?? 0, calculationId: calc.id, collectsTax: true };
  } catch (err) {
    if (err instanceof TaxError && err.code === "customer_tax_location_invalid") {
      throw new TaxError("We couldn't work out sales tax for that address. Please check it and try again.", err.code);
    }
    throw err;
  }
}

/** Address a pickup sale is taxed at: the vendor's pickup address, else their Stripe head office. */
export async function pickupTaxAddress(
  account: string,
  profile: { pickup_address?: string | null; pickup_city?: string | null; pickup_province?: string | null; pickup_postal_code?: string | null; country?: string | null },
): Promise<TaxAddress | null> {
  const country = (profile.country ?? "").toUpperCase();
  if (profile.pickup_postal_code && country) {
    return {
      line1: profile.pickup_address || null,
      city: profile.pickup_city || null,
      state: profile.pickup_province || null,
      postal_code: profile.pickup_postal_code,
      country,
    };
  }
  try {
    const settings = await stripeRequest("GET", "/tax/settings", account);
    return settings.head_office?.address ?? null;
  } catch {
    return null;
  }
}

// ── Recording (called from stripe-connect-webhook) ─────────────────────────

/**
 * Records a calculation as a tax transaction (what shows up in the vendor's
 * Stripe tax reports). Idempotent per `reference` so webhook retries are safe.
 */
export async function recordTaxTransaction(account: string, calculationId: string, reference: string): Promise<string> {
  const tx = await stripeRequest("POST", "/tax/transactions/create_from_calculation", account, {
    calculation: calculationId,
    reference,
  }, `taxtx-${reference}`);
  return tx.id;
}

/** Reverses a recorded transaction for a refund — full, or by the refunded total (tax included). */
export async function reverseTaxTransaction(opts: {
  account: string;
  transactionId: string;
  reference: string;            // unique per refund
  refundedCents: number;
  chargedCents: number;
}): Promise<void> {
  const full = opts.refundedCents >= opts.chargedCents;
  await stripeRequest("POST", "/tax/transactions/create_reversal", opts.account, full
    ? { mode: "full", original_transaction: opts.transactionId, reference: opts.reference }
    : {
      mode: "partial",
      original_transaction: opts.transactionId,
      reference: opts.reference,
      flat_amount: -opts.refundedCents,
    }, `taxrev-${opts.reference}`);
}

// ── Payments against an existing order (balances, quotes, invoices) ────────

/**
 * Tax for one payment toward an existing order, taxed at the vendor's pickup
 * location. The payment is spread across the order's items by value so each
 * gets its own tax code; items with no listing (typed into a manual order)
 * fall back to the default category. `db` is a service-role Supabase client.
 */
export async function calculateOrderPaymentTax(opts: {
  // deno-lint-ignore no-explicit-any
  db: any;
  orderId: string;
  account: string;
  currency: string;
  amountCents: number;
  profile: Parameters<typeof pickupTaxAddress>[1];
}): Promise<TaxResult> {
  if (opts.amountCents <= 0) return { taxCents: 0, calculationId: null, collectsTax: false };

  const { data: rows } = await opts.db
    .from("order_items")
    .select("quantity, price_per_unit, menu_items(listing_kind, tax_category, unit_weight_grams)")
    .eq("order_id", opts.orderId);

  // deno-lint-ignore no-explicit-any
  const items = ((rows ?? []) as any[]).map((r) => {
    const mi = Array.isArray(r.menu_items) ? r.menu_items[0] : r.menu_items;
    const kind = mi?.listing_kind ?? "custom";
    return {
      quantity: Math.max(1, Number(r.quantity) || 1),
      valueCents: Math.round((Number(r.price_per_unit) || 0) * (Number(r.quantity) || 1) * 100),
      line: {
        listingKind: kind,
        category: normalizeCategory(mi?.tax_category, kind),
        quantity: Math.max(1, Number(r.quantity) || 1),
        unitWeightGrams: mi?.unit_weight_grams ?? null,
      } as TaxableLine,
    };
  });
  if (items.length === 0) {
    items.push({
      quantity: 1,
      valueCents: opts.amountCents,
      line: { listingKind: "custom", category: normalizeCategory(null, "custom"), quantity: 1 },
    });
  }

  const country = (opts.profile.country ?? "CA").toUpperCase();
  const codes = taxCodesFor(items.map((i) => i.line), country);

  // Spread the payment across items by value; the last line takes the
  // rounding remainder so the lines sum exactly to amountCents.
  const totalValue = items.reduce((n, i) => n + i.valueCents, 0);
  let allocated = 0;
  const lines: CalcLine[] = items.map((item, idx) => {
    const isLast = idx === items.length - 1;
    const share = totalValue > 0 ? item.valueCents / totalValue : 1 / items.length;
    const amount = isLast ? opts.amountCents - allocated : Math.round(opts.amountCents * share);
    allocated += amount;
    return { amountCents: amount, quantity: item.quantity, reference: `${opts.orderId}:${idx}`, taxCode: codes[idx] };
  });

  return calculateTax({
    account: opts.account,
    currency: opts.currency,
    lines,
    address: await pickupTaxAddress(opts.account, opts.profile),
  });
}

/**
 * Keeps profiles.is_gst_registered ("collects sales tax") in step with the
 * vendor's live Stripe Tax status. Best-effort; only writes on a change.
 */
// deno-lint-ignore no-explicit-any
export async function syncCollectsTax(db: any, account: string, collectsTax: boolean, current?: boolean | null): Promise<void> {
  if (current === collectsTax) return;
  try {
    await db.from("profiles").update({ is_gst_registered: collectsTax }).eq("stripe_connect_account_id", account);
  } catch (err) {
    console.error("syncCollectsTax failed", account, err);
  }
}
