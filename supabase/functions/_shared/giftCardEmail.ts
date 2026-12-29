// The email a gift card or store credit arrives in — sent by the shop (From:
// the shop's name, Reply-To: the vendor) whether the shop sent it or a
// shopper bought it. Built on bakeriEmailHtml like every Bakerï email.
//
// The same function renders the preview the shop sees before sending
// (gift-cards → action "preview"), so what they see is what goes out.
// Layout, top to bottom (Harvey 2026-12-26 — every part labelled, nothing
// floating): eyebrow (Gift card / Store credit) · heading with the amount ·
// "Hi <name>," (only the name field) · the note under "A note from <sender>"
// in its own panel · what it's worth and how to use it · the code · button ·
// expiry.

import { bakeriEmailHtml, escapeHtml } from "./emailBase.ts";

export type CreditType = "gift_card" | "store_credit";

export interface GiftCardEmailInput {
  shopName: string;
  shopUrl: string;
  code: string;
  balanceCents: number;
  initialCents: number;
  currency: string;
  creditType?: CreditType;
  recipientName?: string | null;
  message?: string | null;
  fromName?: string | null;     // a shopper who bought it for someone
  expiresAt?: string | null;
}

function money(cents: number): string {
  return `$${(cents / 100).toFixed(2)}`;
}

export function giftCardEmail(g: GiftCardEmailInput): { subject: string; html: string } {
  const credit = g.creditType === "store_credit";
  const thing = credit ? "store credit" : "gift card";
  const amount = money(g.balanceCents);
  const cur = g.currency.toUpperCase();
  const heading = credit
    ? `You've got ${money(g.initialCents)} in store credit`
    : g.fromName ? `${g.fromName} sent you a ${money(g.initialCents)} gift card` : `You've got a ${money(g.initialCents)} gift card`;
  const noteFrom = g.fromName || g.shopName;

  const paragraphs: string[] = [];
  if (g.message) {
    const note = escapeHtml(g.message).replace(/\r?\n/g, "<br />");
    paragraphs.push(
      `<span style="display:block;border:1px solid #EBCDD3;border-radius:14px;overflow:hidden;">` +
        `<span style="display:block;padding:10px 18px;background:#FBF1F1;font-size:12px;font-weight:700;letter-spacing:.06em;text-transform:uppercase;color:#6F4C5A;">A note from ${escapeHtml(noteFrom)}</span>` +
        `<span style="display:block;padding:14px 18px;color:#14110e;font-size:16px;line-height:1.6;">${note}</span>` +
      `</span>`,
    );
  }
  paragraphs.push(
    `Your ${thing} is worth <strong style="color:#14110e;">${amount} ${cur}</strong>${g.balanceCents < g.initialCents ? " (what's left on it)" : ""} at <strong style="color:#14110e;">${escapeHtml(g.shopName)}</strong>${/[.!?]$/.test(g.shopName.trim()) ? "" : "."} ` +
    `Enter this code at checkout — anything you don't spend stays on it for next time.`,
  );
  paragraphs.push(
    `<span style="display:block;margin:0 0 4px;font-size:12px;font-weight:700;letter-spacing:.06em;text-transform:uppercase;color:#6F4C5A;text-align:center;">Your code</span>` +
    `<span style="display:block;text-align:center;padding:18px 12px;border:2px dashed #14110e;border-radius:14px;font-family:'SFMono-Regular',Menlo,Consolas,monospace;font-size:26px;font-weight:800;letter-spacing:.12em;color:#14110e;">${escapeHtml(g.code)}</span>`,
  );
  const expiry = g.expiresAt
    ? `Use it by ${new Date(g.expiresAt).toLocaleDateString("en-US", { month: "long", day: "numeric", year: "numeric" })}. `
    : "It never expires. ";
  return {
    subject: `${heading} from ${g.shopName}`,
    html: bakeriEmailHtml({
      eyebrow: credit ? "Store credit" : "Gift card",
      heading: `${heading} ${credit ? "✨" : "🎁"}`,
      greeting: g.recipientName ? `Hi ${escapeHtml(g.recipientName)},` : undefined,
      paragraphs,
      button: { label: `Shop ${g.shopName}`, url: g.shopUrl },
      footnote: `${expiry}Keep this email — it's your ${thing}. Questions? Just reply; it goes straight to ${escapeHtml(g.shopName)}.`,
      preheader: `${amount} to spend at ${g.shopName} — your code is ${g.code}`,
      signoffName: g.shopName,
    }),
  };
}
