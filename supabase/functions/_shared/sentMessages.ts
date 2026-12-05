// Keeps a copy of a customer email sent from an order (order_sent_messages),
// so the baker can open exactly what went out later. Never throws: a failed
// record must not turn a sent email into an error.

export type SentMessageKind = "quote" | "invoice_full" | "invoice_deposit" | "invoice_balance";

// deno-lint-ignore no-explicit-any
export async function recordSentMessage(db: any, m: {
  orderId: string;
  userId: string;
  kind: SentMessageKind;
  toEmail: string;
  subject: string;
  html: string;
  amountCents: number;
}): Promise<void> {
  const { error } = await db.from("order_sent_messages").insert({
    order_id: m.orderId,
    user_id: m.userId,
    kind: m.kind,
    to_email: m.toEmail,
    subject: m.subject,
    html: m.html,
    amount_cents: m.amountCents,
  });
  if (error) console.error(`order_sent_messages insert failed for ${m.orderId}:`, error.message);
}
