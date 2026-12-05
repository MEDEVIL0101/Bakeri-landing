import { Fragment, useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { formatMoney, formatDate, parseNumber } from '../lib/format';
import {
  createInvoice, effectiveTotal, emailInvoice, invoiceURL, markManualPaidInFull, markQuotePaidManually,
  recordManualDeposit, recordQuoteDeposit,
} from '../lib/orders';
import type { Order } from '../lib/types';
import { Button, Card, ErrorBanner, Field, Input, Modal, useToast } from './ui';
import {
  EmailFrame, EmailHeader, KIND_TITLES, SendToCustomerModal, previewCustomerEmail,
  type CustomerEmail, type SentMessage,
} from './SendToCustomer';

// Order payments (mirrors iOS OrderPayments.swift). Three rows:
//   1. Record manual payment   → Record a deposit / Mark this order as paid in full
//   2. Invoice this customer   → full / deposit (or the balance once a deposit
//                                is in) → the exact email → Send
//   3. Quotes, invoices & payment records → every quote/invoice emailed (open to
//      see it as sent) + every payment received (open for a receipt)

type InvoiceKind = 'full' | 'deposit' | 'balance';

interface PaymentRecord { key: string; title: string; amount: number; date: string | null; method: string; deposit: boolean }

/** No payments table: an order carries at most a deposit and a final payment. */
function paymentRecords(o: Order): PaymentRecord[] {
  const out: PaymentRecord[] = [];
  const online = !!o.payment_intent_id;
  const method = (note: string | null | undefined, isOnline: boolean) =>
    note?.trim() || (isOnline ? 'Paid online by card' : 'Recorded by hand');
  const deposit = o.deposit_amount_cents ? o.deposit_amount_cents / 100 : Number(o.deposit_amount || 0);
  if (deposit > 0 && o.deposit_paid_at) {
    out.push({ key: 'deposit', title: 'Deposit received', amount: deposit, date: o.deposit_paid_at,
      method: method(o.deposit_note, online && !o.deposit_note), deposit: true });
  }
  if (o.is_paid) {
    out.push({ key: 'full', title: 'Paid in full', amount: Math.max(effectiveTotal(o) - (out.length ? deposit : 0), 0),
      date: o.paid_at, method: method(o.payment_note, online && !o.payment_note), deposit: false });
  }
  return out;
}

function useSentMessages(orderId: string) {
  const [rows, setRows] = useState<SentMessage[]>([]);
  const [loading, setLoading] = useState(true);
  useEffect(() => {
    let live = true;
    const load = async () => {
      const { data } = await supabase.from('order_sent_messages')
        .select('id, kind, to_email, subject, html, amount_cents, sent_at')
        .eq('order_id', orderId).order('sent_at', { ascending: false });
      if (live) { if (data) setRows(data as SentMessage[]); setLoading(false); }
    };
    load();
    // A quote's email is sent by a database trigger a moment after it's saved.
    const onSent = () => { [1500, 4000, 8000].forEach((ms) => setTimeout(load, ms)); load(); };
    window.addEventListener('bakeri:customer-email-sent', onSent);
    return () => { live = false; window.removeEventListener('bakeri:customer-email-sent', onSent); };
  }, [orderId]);
  return { rows, loading };
}

const when = (iso: string) => new Date(iso).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' });

export function OrderPaymentsCard({ order, onChanged, kind, canInvoice = true, businessName }: {
  order: Order;
  onChanged: () => void;
  /** manual: record + invoice; quote: record + balance invoice; records: just the records row. */
  kind: 'manual' | 'quote' | 'records';
  /** False for shops that take no card payments (Basic). */
  canInvoice?: boolean;
  businessName?: string;
}) {
  const toast = useToast();
  const sent = useSentMessages(order.id);
  const [dialog, setDialog] = useState<null | 'manual' | 'invoice' | 'deposit' | 'paid' | 'invoice-deposit' | 'records'>(null);
  const [amountStr, setAmountStr] = useState('');
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [email, setEmail] = useState<{ email: CustomerEmail; kind: InvoiceKind } | null>(null);
  const [linkOnly, setLinkOnly] = useState<string | null>(null);

  const total = effectiveTotal(order);
  const depositCents = order.deposit_amount_cents || Math.round(Number(order.deposit_amount || 0) * 100);
  const depositOnFile = depositCents > 0 && !!order.deposit_paid_at;
  const balance = Math.max(total - depositCents / 100, 0);
  const open = !order.is_paid && kind !== 'records';
  const canRecordDeposit = open && !(kind === 'quote' && depositOnFile);
  // Once a deposit is in only the balance is left (a full invoice would
  // charge the deposit twice); a quote is only ever invoiced for its balance.
  const invoiceKinds: InvoiceKind[] = depositOnFile ? ['balance'] : kind === 'manual' ? ['full', 'deposit'] : [];
  const showInvoice = open && canInvoice && total > 0 && invoiceKinds.length > 0;
  const records = paymentRecords(order);
  const recordCount = sent.rows.length + records.length;

  const close = () => { setDialog(null); setErr(null); };
  async function run(fn: () => Promise<void>) {
    setBusy(true); setErr(null);
    try { await fn(); } catch (e: any) { setErr(e?.message ?? 'Something went wrong. Please try again.'); } finally { setBusy(false); }
  }

  /** Make the link, then straight into "check before sending" (or just the link, with no email on file). */
  const invoice = (k: InvoiceKind, cents?: number) => run(async () => {
    const code = await createInvoice(order, k, cents);
    if (!order.customer_email?.trim()) { close(); setLinkOnly(invoiceURL(code)); onChanged(); return; }
    const e = await previewCustomerEmail('send-invoice-email', order.id);
    close();
    setEmail({ email: e, kind: k });
  });

  const row = (title: string, subtitle: string, onClick: () => void) => (
    <button className="pay-row" onClick={onClick}>
      <span className="pay-row-text"><strong>{title}</strong><span className="small muted">{subtitle}</span></span>
      <span className="pay-row-chev" aria-hidden>›</span>
    </button>
  );

  return (
    <Card title="Payments">
      <div className="pay-rows">
        {open && row('Record manual payment', 'Cash, e-transfer or anything paid outside the app', () => setDialog('manual'))}
        {showInvoice && row('Invoice this customer', 'Email a payment link they can pay by card', () => setDialog('invoice'))}
        {row('Quotes, invoices & payment records',
          recordCount ? `${recordCount} record${recordCount === 1 ? '' : 's'}` : 'Nothing sent or received yet',
          () => setDialog('records'))}
      </div>

      {dialog === 'manual' && (
        <Modal title="Record manual payment" onClose={close}>
          <div className="pay-choices">
            {canRecordDeposit && (
              <Button variant="secondary" onClick={() => {
                setAmountStr(depositOnFile ? (depositCents / 100).toFixed(2) : ''); setNote(order.deposit_note ?? ''); setErr(null); setDialog('deposit');
              }}>{depositOnFile ? 'Update the deposit' : 'Record a deposit'}</Button>
            )}
            <Button onClick={() => { setNote(order.payment_note ?? ''); setErr(null); setDialog('paid'); }}>Mark this order as paid in full</Button>
          </div>
        </Modal>
      )}

      {dialog === 'deposit' && (
        <Modal title={depositOnFile ? 'Update the deposit' : 'Record a deposit'} onClose={close}
          footer={<>
            <Button variant="ghost" onClick={close} disabled={busy}>Cancel</Button>
            <Button loading={busy} onClick={() => run(async () => {
              const cents = Math.round(parseNumber(amountStr) * 100);
              if (cents <= 0 || cents > Math.round(total * 100)) throw new Error(`Enter a deposit between $0 and ${formatMoney(total)}.`);
              if (kind === 'quote') await recordQuoteDeposit(order, cents, note.trim());
              else await recordManualDeposit(order, cents / 100, note.trim());
              close(); toast('Deposit recorded'); onChanged();
            })}>Record deposit</Button>
          </>}>
          <p className="small muted">A deposit you’ve already collected outside the app. The order total is {formatMoney(total)}.</p>
          <Field label="Deposit amount"><Input inputMode="decimal" placeholder="0.00" value={amountStr} onChange={(e) => setAmountStr(e.target.value)} autoFocus /></Field>
          <Field label="Note (optional)"><Input placeholder="e.g. e-transfer" value={note} onChange={(e) => setNote(e.target.value)} /></Field>
          {err && <ErrorBanner message={err} />}
        </Modal>
      )}

      {dialog === 'paid' && (
        <Modal title="Mark as paid in full" onClose={close}
          footer={<>
            <Button variant="ghost" onClick={close} disabled={busy}>Cancel</Button>
            <Button loading={busy} onClick={() => run(async () => {
              if (kind === 'quote') await markQuotePaidManually(order);
              else await markManualPaidInFull(order, note.trim());
              close(); toast('Marked paid'); onChanged();
            })}>Mark paid</Button>
          </>}>
          <p className="small muted">Only do this once you’ve collected the money outside the app (cash, e-transfer…). Nothing is charged to the customer’s card.</p>
          {kind !== 'quote' && <Field label="Note (optional)"><Input placeholder="e.g. Cash" value={note} onChange={(e) => setNote(e.target.value)} /></Field>}
          {err && <ErrorBanner message={err} />}
        </Modal>
      )}

      {dialog === 'invoice' && (
        <Modal title="Invoice this customer" onClose={close}>
          {depositOnFile && <p className="small muted">{formatMoney(depositCents / 100)} deposit already received.</p>}
          <div className="pay-choices">
            {invoiceKinds.includes('full') && <Button loading={busy} onClick={() => invoice('full')}>Invoice for full amount ({formatMoney(total)})</Button>}
            {invoiceKinds.includes('deposit') && <Button variant="secondary" disabled={busy} onClick={() => { setAmountStr(''); setErr(null); setDialog('invoice-deposit'); }}>Invoice for deposit</Button>}
            {invoiceKinds.includes('balance') && <Button loading={busy} onClick={() => invoice('balance')}>Invoice for the balance ({formatMoney(balance)})</Button>}
          </div>
          {err && <ErrorBanner message={err} />}
        </Modal>
      )}

      {dialog === 'invoice-deposit' && (
        <Modal title="Invoice for deposit" onClose={close}
          footer={<>
            <Button variant="ghost" onClick={close} disabled={busy}>Cancel</Button>
            <Button loading={busy} onClick={() => {
              const cents = Math.round(parseNumber(amountStr) * 100);
              if (cents <= 0 || cents > Math.round(total * 100)) { setErr(`Enter a deposit between $0 and ${formatMoney(total)}.`); return; }
              invoice('deposit', cents);
            }}>Continue</Button>
          </>}>
          <p className="small muted">How much should the customer pay now? The order total is {formatMoney(total)}.</p>
          <Field label="Deposit amount"><Input inputMode="decimal" placeholder="0.00" value={amountStr} onChange={(e) => setAmountStr(e.target.value)} autoFocus /></Field>
          {err && <ErrorBanner message={err} />}
        </Modal>
      )}

      {email && (
        <SendToCustomerModal email={email.email}
          sendLabel={email.kind === 'deposit' ? 'Send deposit invoice' : email.kind === 'balance' ? 'Send balance invoice' : 'Send invoice'}
          sentTitle={email.kind === 'deposit' ? 'Deposit invoice sent' : email.kind === 'balance' ? 'Balance invoice sent' : 'Invoice sent'}
          onSend={() => emailInvoice(order)}
          onClose={() => { setEmail(null); onChanged(); }}
          onDone={() => { setEmail(null); onChanged(); }} />
      )}

      {linkOnly && (
        <Modal title="Payment link ready" onClose={() => setLinkOnly(null)}
          footer={<Button onClick={() => setLinkOnly(null)}>Done</Button>}>
          <p className="small muted">This order has no customer email, so send them the link yourself. Add their email by editing the order to email invoices next time.</p>
          <div className="copy-row">
            <code className="ellipsis">{linkOnly}</code>
            <Button variant="secondary" onClick={() => { navigator.clipboard.writeText(linkOnly); toast('Link copied'); }}>Copy</Button>
          </div>
        </Modal>
      )}

      {dialog === 'records' && (
        <RecordsModal order={order} sent={sent.rows} loading={sent.loading} records={records}
          businessName={businessName} onClose={close} />
      )}
    </Card>
  );
}

function RecordsModal({ order, sent, loading, records, businessName, onClose }: {
  order: Order; sent: SentMessage[]; loading: boolean; records: PaymentRecord[]; businessName?: string; onClose: () => void;
}) {
  const toast = useToast();
  const [openEmail, setOpenEmail] = useState<SentMessage | null>(null);
  const [openReceipt, setOpenReceipt] = useState<PaymentRecord | null>(null);

  if (openEmail) {
    return (
      <Modal wide title={KIND_TITLES[openEmail.kind] ?? 'Email'} onClose={() => setOpenEmail(null)}
        footer={<Button variant="secondary" onClick={() => setOpenEmail(null)}>Back</Button>}>
        <EmailHeader email={{ to: openEmail.to_email, subject: openEmail.subject, html: openEmail.html }} caption={`Sent ${when(openEmail.sent_at)}`} />
        <EmailFrame html={openEmail.html} />
      </Modal>
    );
  }

  if (openReceipt) {
    const r = openReceipt;
    const total = effectiveTotal(order);
    const lines: [string, string][] = [
      ['Order', order.order_name || 'Order'],
      ['Customer', order.customer_name || order.buyer_display_name || '—'],
      [r.deposit ? 'Deposit paid' : 'Amount paid', formatMoney(r.amount)],
      ...(r.date ? [['Date', formatDate(r.date)] as [string, string]] : []),
      ['Payment', r.method],
      ['Order total', formatMoney(total)],
      ...(r.deposit && !order.is_paid ? [['Balance due', formatMoney(Math.max(total - r.amount, 0))] as [string, string]] : []),
    ];
    const heading = r.deposit ? 'Deposit receipt' : 'Payment receipt';
    const text = [`${businessName || 'Receipt'} — ${heading}`, '', ...lines.map(([k, v]) => `${k}: ${v}`), '', 'Thank you!'].join('\n');
    return (
      <Modal title={r.title} onClose={() => setOpenReceipt(null)}
        footer={<>
          <Button variant="ghost" onClick={() => setOpenReceipt(null)}>Back</Button>
          <Button onClick={async () => {
            if (navigator.share) { try { await navigator.share({ text }); } catch { /* cancelled */ } }
            else { await navigator.clipboard.writeText(text); toast('Receipt copied — paste it to your customer'); }
          }}>Send to customer</Button>
        </>}>
        <div className="receipt">
          <h3>{businessName || 'Receipt'}</h3>
          <p className="muted">{heading}</p>
          <dl className="kv">{lines.map(([k, v]) => <Fragment key={k}><dt>{k}</dt><dd>{v}</dd></Fragment>)}</dl>
        </div>
      </Modal>
    );
  }

  const link = order.invoice_code && !order.is_paid ? invoiceURL(order.invoice_code) : null;
  return (
    <Modal wide title="Quotes, invoices & payment records" onClose={onClose}
      footer={<Button variant="secondary" onClick={onClose}>Done</Button>}>
      {link && (
        <section className="records-section">
          <h4 className="records-head">Current payment link</h4>
          <div className="copy-row">
            <code className="ellipsis">{link}</code>
            <Button variant="secondary" onClick={() => { navigator.clipboard.writeText(link); toast('Link copied'); }}>Copy</Button>
          </div>
        </section>
      )}
      <section className="records-section">
        <h4 className="records-head">Quotes &amp; invoices sent</h4>
        {!sent.length && <p className="small muted">{loading ? 'Loading…' : 'No quotes or invoices emailed yet.'}</p>}
        <ul className="sent-list">
          {sent.map((m) => (
            <li key={m.id}>
              <button className="sent-row" onClick={() => setOpenEmail(m)}>
                <span><strong>{KIND_TITLES[m.kind] ?? 'Email'}</strong>{m.amount_cents != null && <> · {formatMoney(m.amount_cents / 100)}</>}</span>
                <span className="small muted">Sent {when(m.sent_at)} · {m.to_email}</span>
              </button>
            </li>
          ))}
        </ul>
      </section>
      <section className="records-section">
        <h4 className="records-head">Payments received</h4>
        {!records.length && <p className="small muted">No payments received yet.</p>}
        <ul className="sent-list">
          {records.map((r) => (
            <li key={r.key}>
              <button className="sent-row" onClick={() => setOpenReceipt(r)}>
                <span><strong>{r.title}</strong> · {formatMoney(r.amount)}</span>
                <span className="small muted">{[r.date ? `Received ${formatDate(r.date)}` : null, r.method].filter(Boolean).join(' · ')}</span>
              </button>
            </li>
          ))}
        </ul>
      </section>
    </Modal>
  );
}
