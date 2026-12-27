// Gift cards at checkout (2026-12-26) — see migration 20261226000001_gift_cards.sql.
//
// create-payment-intent places a hold for the part of the order the card
// covers (placeGiftHold) and charges the rest by card. When the card covers
// everything there is no PaymentIntent: the checkout page goes straight to
// finalize with the hold id, and the hold's stored metadata stands in for the
// PaymentIntent's. The finalize functions claim the hold (claimGiftHold),
// check the cart is the one that was priced (giftCartMatches), record the
// order, then commit it (commitGiftHold) — or release it on any failure.
//
// Bakeri's fee is only taken on what's paid by bank card: the gift card share
// was either free credit from the shop or already paid (and charged a fee)
// when the gift card was bought.

// deno-lint-ignore-file no-explicit-any

export interface GiftHold {
  hold_id: string;
  gift_card_id: string;
  code: string;
  source: "issued" | "purchased";
  amount_cents: number;
  items_cents: number;
  shipping_cents: number;
  items: GiftCartLine[];
  metadata: Record<string, string>;
}

export interface GiftCartLine { id: string; variant: string | null; qty: number; bump: string | null }

export const GIFT_STATUS_MESSAGE: Record<string, string> = {
  not_found: "That gift card code isn't valid for this shop.",
  void: "That gift card has been cancelled.",
  expired: "That gift card has expired.",
  empty: "That gift card has no balance left.",
  in_use: "That gift card is being used in another checkout right now — try again in a few minutes.",
  too_small: "This order is too small to split between a gift card and a card payment.",
  insufficient: "That gift card no longer has enough balance — please go back and try again.",
};

export function giftLines(lines: { id: string; variant?: string | null; qty?: number; bump?: string | null }[]): GiftCartLine[] {
  return lines.map((l) => ({ id: l.id, variant: l.variant ?? null, qty: l.qty ?? 1, bump: l.bump ?? null }));
}

function cartKey(lines: GiftCartLine[]): string {
  return lines.map((l) => `${l.id}|${l.variant ?? ""}|${l.qty}|${l.bump ?? ""}`).sort().join(",");
}

/** True when the cart being finalized is exactly the cart the hold was priced for. */
export function giftCartMatches(hold: GiftHold, lines: GiftCartLine[]): boolean {
  return cartKey(hold.items ?? []) === cartKey(lines);
}

/** Bakeri's fee base once a gift card has paid part of the order (it covers items first). */
export function feeBaseAfterGift(itemsCents: number, giftCents: number): number {
  return Math.max(0, itemsCents - Math.max(0, giftCents));
}

export async function placeGiftHold(db: any, p: {
  bakerId: string; code: string; totalCents: number; itemsCents: number; shippingCents: number; items: GiftCartLine[];
}): Promise<{ status: string; hold_id?: string; amount_cents?: number; code?: string; balance_cents?: number }> {
  const { data, error } = await db.rpc("gift_card_place_hold", {
    p_user: p.bakerId, p_code: p.code, p_total_cents: p.totalCents, p_items_cents: p.itemsCents,
    p_shipping_cents: p.shippingCents, p_items: p.items, p_metadata: {}, p_min_card_cents: 50,
  });
  if (error) { console.error("gift_card_place_hold:", error.message); return { status: "error" }; }
  return data;
}

/** Saves what the checkout's PaymentIntent carries (or would have) onto the hold. */
export async function finishGiftHold(db: any, holdId: string, metadata: Record<string, string>, paymentIntentId: string | null) {
  const { error } = await db.from("gift_card_holds")
    .update({ metadata, ...(paymentIntentId ? { payment_intent_id: paymentIntentId } : {}), updated_at: new Date().toISOString() })
    .eq("id", holdId).eq("status", "held");
  if (error) console.error("finishGiftHold:", error.message);
}

export async function claimGiftHold(db: any, holdId: string, bakerId: string, paymentIntentId: string | null):
  Promise<{ ok: true; hold: GiftHold } | { ok: false; error: string; status: string }> {
  const { data, error } = await db.rpc("gift_card_claim_hold", { p_hold: holdId, p_user: bakerId, p_payment_intent: paymentIntentId });
  if (error || !data) return { ok: false, status: "error", error: "We couldn't apply your gift card — please try again." };
  if (data.status !== "ok") {
    const msg = data.status === "committed" ? "This order has already been placed."
      : GIFT_STATUS_MESSAGE[data.status] ?? "We couldn't apply your gift card — please go back and try again.";
    return { ok: false, status: data.status, error: msg };
  }
  return { ok: true, hold: data as GiftHold };
}

export async function commitGiftHold(db: any, holdId: string, orderId: string): Promise<boolean> {
  const { error } = await db.rpc("gift_card_commit_hold", { p_hold: holdId, p_order: orderId });
  if (error) { console.error("gift_card_commit_hold:", error.message); return false; }
  return true;
}

/** Commits one hold split across several orders (a mixed checkout's download + shipped orders). */
export async function commitGiftHoldParts(db: any, holdId: string, parts: { order: string; cents: number }[]): Promise<boolean> {
  const { error } = await db.rpc("gift_card_commit_hold_parts", { p_hold: holdId, p_parts: parts.filter((p) => p.cents > 0) });
  if (error) { console.error("gift_card_commit_hold_parts:", error.message); return false; }
  return true;
}

export async function releaseGiftHold(db: any, holdId: string | null | undefined) {
  if (!holdId) return;
  const { error } = await db.rpc("gift_card_release_hold", { p_hold: holdId });
  if (error) console.error("gift_card_release_hold:", error.message);
}

/** Puts up to `cents` (all of it when omitted) of an order's gift card share back on the card. */
export async function restoreGiftCard(db: any, orderId: string, cents: number | null, note: string): Promise<number> {
  const { data, error } = await db.rpc("gift_card_restore", { p_order: orderId, p_cents: cents, p_note: note });
  if (error) { console.error("gift_card_restore:", error.message); return 0; }
  return Number(data) || 0;
}

export async function giftCardRefundable(db: any, orderId: string): Promise<number> {
  const { data, error } = await db.rpc("gift_card_order_refundable", { p_order: orderId });
  if (error) return 0;
  return Number(data) || 0;
}

export function giftPaymentNote(giftCents: number, cardCents: number, code: string): string {
  const m = (c: number) => `$${(c / 100).toFixed(2)}`;
  return `Gift card ${code} paid ${m(giftCents)}` + (cardCents > 0 ? `, card paid ${m(cardCents)}` : ", nothing charged to a card");
}
