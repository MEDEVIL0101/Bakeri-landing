// Pre-order ready dates, and the days a vendor has marked off on their
// Schedule (baker_unavailable_dates). Used by create-payment-intent (so a
// day-off date is refused before any charge) and create-guest-marketplace-order.
// Mirrors baker/index.html: futurePreorderDates / resolvePreorderDate /
// isPreorderClosed — keep in step.
//
// A pre-order date is stored as an instant and shops have no time zone on
// file, so near midnight it can read as either of two days. The storefront
// hides whatever the buyer sees as a day off; here a date is only *refused*
// when it's that day across North America, so a real sale is never turned
// away by mistake.

export interface PreorderListing {
  name?: string | null;
  preorder_schedule_mode?: string | null;
  preorder_dates?: string[] | null;
  preorder_drop_date?: string | null;
  preorder_weekday?: number | null;
  preorder_order_cutoff_date?: string | null;
  lead_days?: number | null;
}

export const PREORDER_COLS =
  "preorder_schedule_mode, preorder_dates, preorder_drop_date, preorder_weekday, preorder_order_cutoff_date, lead_days";

const DAY_MS = 86400000;
const dayIn = (ms: number, timeZone: string) => new Date(ms).toLocaleDateString("en-CA", { timeZone });
const dayKeys = (iso: string) => {
  const ms = new Date(iso).getTime();
  return isNaN(ms) ? [] : [dayIn(ms, "America/Toronto"), dayIn(ms, "America/Los_Angeles")];
};

/** It's a day off whichever side of the continent the shop is on. */
export function isDayOff(iso: string, off: Set<string>): boolean {
  const keys = dayKeys(iso);
  return keys.length > 0 && keys.every((k) => off.has(k));
}

/** The vendor's days off, from yesterday on. Empty if they can't be read: never blocks a sale. */
// deno-lint-ignore no-explicit-any
export async function loadDaysOff(db: any, vendorId: string): Promise<Set<string>> {
  const { data, error } = await db.from("baker_unavailable_dates").select("date")
    .eq("user_id", vendorId).gte("date", new Date(Date.now() - DAY_MS).toISOString().slice(0, 10)).limit(1000);
  if (error) console.error("days off lookup failed:", error.message);
  return new Set(((data ?? []) as { date: string }[]).map((r) => r.date));
}

/** First date strictly after the cutoff on the chosen weekday (1 = Sunday … 7 = Saturday). */
export function computeWeekdayReadyDate(weekday: number, cutoffISO: string): string | null {
  const cutoff = new Date(cutoffISO);
  if (isNaN(cutoff.getTime())) return null;
  let date = new Date(cutoff.getTime() + DAY_MS);
  for (let i = 0; i < 7; i++) {
    // JS Date#getDay(): 0=Sunday...6=Saturday; Swift Calendar .weekday: 1=Sunday...7=Saturday.
    if (date.getDay() + 1 === weekday) return date.toISOString();
    date = new Date(date.getTime() + DAY_MS);
  }
  return null;
}

// Matches by timestamp, not exact string equality — the client re-derives
// its chosen date via JS `Date#toISOString()` (always ".000Z", 3-digit ms)
// while preorder_dates as stored/returned by Postgres often has no
// milliseconds component at all (e.g. "2026-08-06T06:55:45Z"). Those two
// strings represent the identical instant but never string-match, so the
// old `dates.includes(chosenPreorderDate)` check failed every multi-date
// preorder checkout — confirmed live 2026-08-05 (Sweet Southern, "Dutch
// crunch Bread"): payment succeeded, this rejected it, failAndRelease
// correctly refunded/canceled the hold, but the baker never got an order.
// Returns the original stored string (not the client's) so callers keep
// getting the canonical value.
export function matchingStoredDate(dates: string[], chosen: string | null | undefined): string | undefined {
  if (!chosen) return undefined;
  const chosenTime = new Date(chosen).getTime();
  if (isNaN(chosenTime)) return undefined;
  return dates.find((d) => new Date(d).getTime() === chosenTime);
}

/** "Ready in N days", moved on to the next day the vendor is working. */
export function leadTimeReadyDate(days: number, off: Set<string>, now = Date.now()): string {
  const start = now + days * DAY_MS;
  for (let i = 0; i < 60; i++) {
    const iso = new Date(start + i * DAY_MS).toISOString();
    if (!dayKeys(iso).some((k) => off.has(k))) return iso;
  }
  return new Date(start).toISOString();
}

/** Why this pre-order can't be bought because of a day off, or null when it can. */
export function dayOffError(item: PreorderListing, chosen: string | null | undefined, off: Set<string>, now = Date.now()): string | null {
  if (!off.size) return null;
  const closed = `"${item.name}" isn't available for pre-order right now — the shop is off that day.`;
  const mode = item.preorder_schedule_mode || "fixed_dates";
  if (mode === "lead_time") return null;   // moves to the next open day instead
  if (mode === "weekday") {
    const ready = item.preorder_weekday != null && item.preorder_order_cutoff_date
      ? computeWeekdayReadyDate(item.preorder_weekday, item.preorder_order_cutoff_date) : null;
    return ready && isDayOff(ready, off) ? closed : null;
  }
  const dates = item.preorder_dates?.length ? item.preorder_dates : item.preorder_drop_date ? [item.preorder_drop_date] : [];
  const picked = dates.length > 1 ? matchingStoredDate(dates, chosen) : undefined;
  if (picked) return isDayOff(picked, off) ? `The shop is off on that date for "${item.name}" — please refresh and pick another.` : null;
  const future = dates.filter((d) => new Date(d).getTime() > now);
  return future.length > 0 && future.every((d) => isDayOff(d, off)) ? closed : null;
}
