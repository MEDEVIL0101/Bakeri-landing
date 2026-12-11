// Shipping for "ships to you" (physical) listings — the one authoritative
// calculation, used by create-payment-intent (what the buyer is charged) and
// as a fallback by the finalize functions (what the order records).
//
// Per order:
//   1. Item fees — each distinct listing's flat shipping_fee, combined: the
//      highest fee in full, every other listing at
//      shipping_additional_item_percent of its fee (unless that listing is
//      shipping_always_full_price). Waived when the physical item subtotal
//      reaches shipping_free_over_threshold (0 = never).
//   2. Country — profiles.shipping_countries (20261211000001). NULL ships
//      anywhere with no extra. Otherwise the destination must be listed, and
//      its extra_fee is added once per order (never waived by the threshold —
//      it's what international postage costs the vendor).

// deno-lint-ignore no-explicit-any
type Db = any;

// The checkout pages' country list — the names they send, mapped to codes.
// Codes are also accepted as-is.
export const SHIPPING_COUNTRIES: Record<string, string> = {
  US: "United States", CA: "Canada",
  AU: "Australia", AT: "Austria", BE: "Belgium", BR: "Brazil", DK: "Denmark", FI: "Finland", FR: "France",
  DE: "Germany", IE: "Ireland", IT: "Italy", JP: "Japan", MX: "Mexico", NL: "Netherlands", NZ: "New Zealand",
  NO: "Norway", PL: "Poland", PT: "Portugal", SG: "Singapore", KR: "South Korea", ES: "Spain", SE: "Sweden",
  CH: "Switzerland", AE: "United Arab Emirates", GB: "United Kingdom",
};
const CODE_BY_NAME = new Map(Object.entries(SHIPPING_COUNTRIES).map(([code, name]) => [name.toLowerCase(), code]));
CODE_BY_NAME.set("usa", "US");
CODE_BY_NAME.set("uk", "GB");

export function countryCode(raw: string | null | undefined): string | null {
  const v = (raw ?? "").trim();
  if (!v) return null;
  if (v.length === 2) return v.toUpperCase();
  return CODE_BY_NAME.get(v.toLowerCase()) ?? null;
}

export function countryName(code: string): string {
  return SHIPPING_COUNTRIES[code] ?? code;
}

export interface ShippingCountry { country: string; extra_fee: number }

export function parseShippingCountries(raw: unknown): ShippingCountry[] | null {
  if (!Array.isArray(raw)) return null;
  return raw
    .filter((r) => r && typeof r.country === "string")
    .map((r) => ({ country: String(r.country).toUpperCase(), extra_fee: Math.max(0, Number(r.extra_fee) || 0) }));
}

/** A buyer-facing reason checkout can't go ahead (wrong country, no address). */
export class ShippingError extends Error {}

export interface ShipLine {
  menuItemId: string;
  /** Post-discount line total (unit price × quantity), in cents. */
  lineTotalCents: number;
}

/**
 * Shipping in cents for one vendor's ship cart going to `country`.
 * Throws ShippingError when the shop doesn't ship there.
 */
export async function shippingCentsFor(db: Db, bakerId: string, lines: ShipLine[], country: string | null | undefined): Promise<number> {
  if (lines.length === 0) return 0;

  const { data: profile, error: profileErr } = await db
    .from("profiles")
    .select("business_name, user_name, shipping_free_over_threshold, shipping_additional_item_percent, shipping_countries")
    .eq("id", bakerId)
    .single();
  if (profileErr || !profile) throw new Error("shop not found");

  const code = countryCode(country);
  const allowed = parseShippingCountries(profile.shipping_countries);
  let extraCents = 0;
  if (allowed) {
    if (!code) throw new ShippingError("Please choose the country you're shipping to.");
    const match = allowed.find((c) => c.country === code);
    if (!match) {
      const shop = profile.business_name?.trim() || profile.user_name?.trim() || "This shop";
      const list = allowed.map((c) => countryName(c.country));
      const where = list.length === 0 ? "isn't shipping orders right now"
        : `only ships to ${list.length === 1 ? list[0] : list.slice(0, -1).join(", ") + " and " + list[list.length - 1]}`;
      throw new ShippingError(`Sorry — ${shop} ${where}.`);
    }
    extraCents = Math.round(match.extra_fee * 100);
  }

  const subtotalCents = lines.reduce((s, l) => s + l.lineTotalCents, 0);
  const thresholdCents = Math.round(Number(profile.shipping_free_over_threshold ?? 0) * 100);
  if (thresholdCents > 0 && subtotalCents >= thresholdCents) return extraCents;

  const ids = [...new Set(lines.map((l) => l.menuItemId))];
  const { data: rows, error: rowsErr } = await db
    .from("menu_items")
    .select("id, shipping_fee, shipping_always_full_price")
    .in("id", ids);
  if (rowsErr) throw new Error("couldn't load shipping fees");
  const byId = new Map((rows ?? []).map((r: { id: string }) => [r.id, r]));
  const pct = Number(profile.shipping_additional_item_percent ?? 100);
  const feeCents = (id: string) => Math.round(Number((byId.get(id) as { shipping_fee?: number })?.shipping_fee ?? 0) * 100);

  let highestId = ids[0];
  for (const id of ids) if (feeCents(id) > feeCents(highestId)) highestId = id;
  const itemCents = ids.reduce((sum, id) => {
    if (id === highestId) return sum + feeCents(id);
    if ((byId.get(id) as { shipping_always_full_price?: boolean })?.shipping_always_full_price) return sum + feeCents(id);
    return sum + Math.round(feeCents(id) * pct / 100);
  }, 0);
  return itemCents + extraCents;
}
