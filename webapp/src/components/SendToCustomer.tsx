import { useState } from 'react';
import { callFunction } from '../lib/api';
import { Button, ErrorBanner, Modal } from './ui';

// One pop-up for every quote / payment request sent from an order (mirrors
// iOS SendToCustomer.swift): the exact email first (rendered by the sending
// edge function in `preview` mode), then Send, then a "Sent" screen the baker
// clears. Every real send is kept in order_sent_messages and listed on the order
// under Quotes, invoices & payment records (OrderPayments.tsx).

export interface CustomerEmail { to: string; subject: string; html: string }

const ERRORS: Record<string, string> = {
  no_email_on_file: 'This order doesn’t have a customer email on file. Add one by editing the order.',
  generate_invoice_first: 'Create the payment link before emailing it.',
  no_amount_due: 'Add items with a price first.',
  send_failed: 'The email couldn’t be sent. Please try again.',
};

/** `extra` carries values not yet saved on the order (an unsent quote). */
export async function previewCustomerEmail(fn: string, orderId: string, extra: Record<string, unknown> = {}): Promise<CustomerEmail> {
  try {
    return await callFunction<CustomerEmail>(fn, { order_id: orderId, preview: true, ...extra });
  } catch (e: any) {
    throw new Error(ERRORS[e?.message] ?? 'Couldn’t load the email. Please try again.');
  }
}

/** The email as the customer sees it. Links are inert: it's a picture of the email. */
export function EmailFrame({ html }: { html: string }) {
  const doc = `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"><base target="_blank"><style>body{margin:0;background:#fff}a{pointer-events:none}</style></head><body>${html}</body></html>`;
  return <iframe className="email-frame" title="Email preview" sandbox="" srcDoc={doc} />;
}

export function EmailHeader({ email, caption }: { email: CustomerEmail; caption: string }) {
  return (
    <div className="email-head">
      <div className="small muted">{caption}</div>
      <div><span className="muted">To</span> {email.to}</div>
      <div><span className="muted">Subject</span> {email.subject}</div>
    </div>
  );
}

export function SendToCustomerModal({ email, sendLabel, sentTitle, onSend, onClose, onDone }: {
  email: CustomerEmail;
  sendLabel: string;
  sentTitle: string;
  onSend: () => Promise<void>;
  /** Cancel, before sending. */
  onClose: () => void;
  /** The baker cleared the "Sent" screen. */
  onDone: () => void;
}) {
  const [busy, setBusy] = useState(false);
  const [sent, setSent] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  if (sent) {
    return (
      <Modal title={sentTitle} onClose={onDone}
        footer={<Button onClick={onDone}>Done</Button>}>
        <div className="sent-done">
          <div className="sent-check" aria-hidden>✓</div>
          <h3>{sentTitle}</h3>
          <p>Emailed to <strong>{email.to}</strong></p>
          <p className="small muted">A copy is saved on this order under Quotes, invoices &amp; payment records.</p>
        </div>
      </Modal>
    );
  }

  return (
    <Modal wide title="Check before sending" onClose={() => { if (!busy) onClose(); }}
      footer={<>
        <Button variant="ghost" onClick={onClose} disabled={busy}>Cancel</Button>
        <Button loading={busy} onClick={async () => {
          setBusy(true); setErr(null);
          try {
            await onSend();
            window.dispatchEvent(new Event('bakeri:customer-email-sent'));
            setSent(true);
          } catch (e: any) {
            setErr(e?.message ?? 'Couldn’t send it. Please try again.');
          } finally { setBusy(false); }
        }}>{sendLabel}</Button>
      </>}>
      <EmailHeader email={email} caption="Your customer will get this email" />
      <EmailFrame html={email.html} />
      {err && <ErrorBanner message={err} />}
    </Modal>
  );
}

export interface SentMessage { id: string; kind: string; to_email: string; subject: string; html: string; amount_cents: number | null; sent_at: string }

export const KIND_TITLES: Record<string, string> = {
  quote: 'Quote', invoice_deposit: 'Deposit invoice', invoice_balance: 'Balance invoice', invoice_full: 'Invoice',
};
