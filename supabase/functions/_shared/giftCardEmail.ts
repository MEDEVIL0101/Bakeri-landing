// The email a gift card arrives in — sent by the shop (From: the shop's
// name, Reply-To: the vendor) whether the shop issued it as credit or a
// shopper bought it. Built on bakeriEmailHtml like every Bakerï email.

import { bakeriEmailHtml, escapeHtml } from "./emailBase.ts";

export interface GiftCardEmailInput {
  shopName: string;
  shopUrl: string;
  code: string;
  balanceCents: number;
  initialCents: number;
  currency: string;
  recipientName?: string | null;
  message?: string | null;
  fromName?: string | null;     // a shopper who bought it for someone
  expiresAt?: string | null;
}

function money(cents: number): string {
  return `$${(cents / 100).toFixed(2)}`;
}

export function giftCardEmail(g: GiftCardEmailInput): { subject: string; html: string } {
  const amount = money(g.balanceCents);
  const cur = g.currency.toUpperCase();
  const who = g.fromName ? `${g.fromName} sent you` : "You've got";
  const heading = `${who} a ${money(g.initialCents)} gift card`;
  const codeBox = `<span style="display:block;text-align:center;margin:4px 0 0;padding:18px 12px;border:2px dashed #14110e;border-radius:14px;font-family:'SFMono-Regular',Menlo,Consolas,monospace;font-size:26px;font-weight:800;letter-spacing:.12em;color:#14110e;">${escapeHtml(g.code)}</span>`;
  const paragraphs: string[] = [];
  if (g.message) {
    paragraphs.push(`<span style="display:block;padding:14px 18px;background:#f6f1e7;border-radius:12px;font-style:italic;color:#14110e;">“${escapeHtml(g.message)}”</span>`);
  }
  paragraphs.push(`Use this code at checkout on <strong style="color:#14110e;">${escapeHtml(g.shopName)}</strong>'s shop. It's worth <strong style="color:#14110e;">${amount} ${cur}</strong>${g.balanceCents < g.initialCents ? " (what's left on it)" : ""}, and anything you don't spend stays on the card for next time.`);
  paragraphs.push(codeBox);
  const expiry = g.expiresAt
    ? `Use it by ${new Date(g.expiresAt).toLocaleDateString("en-US", { month: "long", day: "numeric", year: "numeric" })}. `
    : "It never expires. ";
  return {
    subject: `${heading} from ${g.shopName}`,
    html: bakeriEmailHtml({
      eyebrow: "Gift card",
      heading: `${heading} 🎁`,
      greeting: g.recipientName ? `Hi ${escapeHtml(g.recipientName)},` : undefined,
      paragraphs,
      button: { label: `Shop ${g.shopName}`, url: g.shopUrl },
      footnote: `${expiry}Keep this email — it's your gift card. Questions? Just reply; it goes straight to ${escapeHtml(g.shopName)}.`,
      preheader: `${amount} to spend at ${g.shopName} — your code is ${g.code}`,
      signoffName: g.shopName,
    }),
  };
}
