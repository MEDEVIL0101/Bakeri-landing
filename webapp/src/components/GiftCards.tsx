import { useState } from 'react';
import { Link } from 'react-router-dom';
import { Badge, Button, Card, ConfirmModal, EmptyState, ErrorBanner, Field, Input, Modal, Spinner, Textarea, Toggle, useLoad, useToast } from './ui';
import {
  GIFT_STATUS_LABEL, giftCardKind, giftCardStatus, issueGiftCard, listGiftCardHistory, listGiftCards, previewGiftCardEmail, resendGiftCard, voidGiftCard,
  type CreditType, type GiftCard, type GiftCardStatus,
} from '../lib/giftCards';
import { formatDate, formatMoney } from '../lib/format';

const TONE: Record<GiftCardStatus, 'green' | 'neutral' | 'gold' | 'red'> = { active: 'green', used: 'neutral', expired: 'gold', cancelled: 'red' };
const dollars = (cents: number) => formatMoney(cents / 100);

/** Promotions → Gift cards: every card this shop has issued or sold, and "Send a gift card". */
export function GiftCardsPanel({ userId, prefill }: { userId: string; prefill?: { name?: string; email?: string } | null }) {
  const cards = useLoad(() => listGiftCards(userId), [userId]);
  const [sending, setSending] = useState<{ name?: string; email?: string } | null>(prefill ?? null);
  const [open, setOpen] = useState<GiftCard | null>(null);
  const list = cards.data ?? [];
  const outstanding = list.filter((c) => giftCardStatus(c) === 'active').reduce((s, c) => s + c.balance_cents, 0);

  return (
    <div className="stack">
      <Card title="Gift cards & store credit" actions={<Button data-icon="plus" onClick={() => setSending({})}>Send a gift card or credit</Button>}>
        <p className="small muted" style={{ marginTop: 0 }}>
          Send credit to a giveaway winner or a customer you want to look after. They get an email with a code to spend in your shop —
          any balance left stays on the card.
        </p>
        <p className="small" style={{ marginTop: 0 }}>Want shoppers to buy gift cards too? <Link to="/menu/new?type=gift_card">Add a gift card to your shop</Link>.</p>
        {cards.error && <ErrorBanner message={cards.error} onRetry={cards.reload} />}
        {cards.loading && !cards.data ? <Spinner /> : !list.length ? (
          <EmptyState title="No gift cards yet" body="Send one and it shows up here, with what's been spent." />
        ) : (
          <>
            <div className="gc-summary">
              <div><strong>{list.length}</strong><span>gift card{list.length === 1 ? '' : 's'}</span></div>
              <div><strong>{dollars(outstanding)}</strong><span>left to spend</span></div>
            </div>
            <div className="table-scroll"><table className="table table-rows gc-table">
              <thead><tr><th>Code</th><th>For</th><th className="num">Balance</th><th className="hide-sm">Status</th><th className="hide-sm">Sent</th></tr></thead>
              <tbody>
                {list.map((c) => {
                  const st = giftCardStatus(c);
                  return (
                    <tr key={c.id} className="row-link" onClick={() => setOpen(c)}>
                      <td><span className="code-chip">{c.code}</span></td>
                      <td>
                        <span className="row-title">{c.recipient_name || c.recipient_email || c.purchaser_name || '—'}</span>
                        <span className="small muted">{giftCardKind(c)}</span>
                        {st !== 'active' && <span className="gc-st-sm"><Badge tone={TONE[st]}>{GIFT_STATUS_LABEL[st]}</Badge></span>}
                      </td>
                      <td className="num">{dollars(c.balance_cents)}<span className="small muted gc-of"> of {dollars(c.initial_cents)}</span></td>
                      <td className="hide-sm"><Badge tone={TONE[st]}>{GIFT_STATUS_LABEL[st]}</Badge></td>
                      <td className="hide-sm small muted">{formatDate(c.created_at)}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table></div>
          </>
        )}
      </Card>
      {sending && <SendGiftCardModal initial={sending} onClose={() => setSending(null)} onSent={() => cards.reload()} />}
      {open && <GiftCardModal card={open} onClose={() => setOpen(null)} onChanged={() => { cards.reload(); }} />}
    </div>
  );
}

const AMOUNTS = [10, 25, 50, 100];

/** Send a gift card or store credit and email it — with the exact email
 *  shown beside the form. Also opened from a customer's profile. */
export function SendGiftCardModal({ initial, onClose, onSent }: {
  initial: { name?: string; email?: string }; onClose: () => void; onSent?: (card: GiftCard) => void;
}) {
  const toast = useToast();
  const [type, setType] = useState<CreditType>('gift_card');
  const [amount, setAmount] = useState('25');
  const [name, setName] = useState(initial.name ?? '');
  const [email, setEmail] = useState(initial.email ?? '');
  const [message, setMessage] = useState('');
  const [hasExpiry, setHasExpiry] = useState(false);
  const [expiry, setExpiry] = useState(() => new Date(Date.now() + 90 * 86400_000).toISOString().slice(0, 10));
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [sent, setSent] = useState<{ card: GiftCard; emailed: boolean } | null>(null);
  // Two steps (Harvey 2026-12-29, same as the iPhone): fill in, then
  // "Preview & send" shows the exact email with the Send button under it.
  const [step, setStep] = useState<'edit' | 'preview'>('edit');
  const [preview, setPreview] = useState<{ subject: string; html: string; from: string } | null>(null);
  const [previewErr, setPreviewErr] = useState<string | null>(null);
  const cents = Math.round(Number(amount) * 100);
  const credit = type === 'store_credit';
  const noun = credit ? 'store credit' : 'gift card';
  const valid = Number.isFinite(cents) && cents >= 100 && cents <= 200000 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim());
  const expiresAt = credit && hasExpiry ? new Date(`${expiry}T23:59:59`).toISOString() : null;

  async function loadPreview() {
    setPreview(null); setPreviewErr(null);
    try {
      setPreview(await previewGiftCardEmail({ amount_cents: cents, credit_type: type, recipient_name: name.trim(), message: message.trim(), expires_at: expiresAt }));
    } catch (e: any) { setPreviewErr(e?.message || 'Something went wrong.'); }
  }
  function openPreview() { setErr(null); setStep('preview'); loadPreview(); }

  async function send() {
    setBusy(true); setErr(null);
    try {
      const r = await issueGiftCard({ amount_cents: cents, credit_type: type, recipient_name: name.trim(), recipient_email: email.trim(), message: message.trim(), expires_at: expiresAt });
      setSent({ card: r.gift_card, emailed: r.emailed });
      onSent?.(r.gift_card);
    } catch (e: any) { setErr(e.message); } finally { setBusy(false); }
  }

  if (sent) {
    return (
      <Modal title={credit ? 'Store credit sent' : 'Gift card sent'} onClose={onClose} footer={<Button onClick={onClose}>Done</Button>}>
        <div className="gc-sent">
          <span className="gc-code-big">{sent.card.code}</span>
          <p className="muted small">{dollars(sent.card.initial_cents)} {noun} for {sent.card.recipient_name || sent.card.recipient_email}</p>
        </div>
        {sent.emailed
          ? <p className="small">We emailed it to <strong>{sent.card.recipient_email}</strong> from your shop. Replies come to you.</p>
          : <p className="small warn-text">The {noun} was made, but the email didn't send. Open it from the list to send it again, or share the code yourself.</p>}
        <Button variant="secondary" className="btn-sm" onClick={() => { navigator.clipboard?.writeText(sent.card.code); toast('Code copied'); }}>Copy code</Button>
      </Modal>
    );
  }

  if (step === 'preview') {
    return (
      <Modal title="Preview" onClose={onClose} wide
        footer={<><Button variant="secondary" onClick={() => setStep('edit')} disabled={busy}>Back to edit</Button><Button onClick={send} loading={busy} disabled={!preview}>Send {dollars(cents)} {noun}</Button></>}>
        {preview ? (
          <div className="gc-send-preview">
            <div className="gc-preview-meta">
              <span><b>From</b> {preview.from.replace(/<.*>/, '').replace(/"/g, '').trim()}</span>
              <span><b>To</b> {email.trim()}</span>
              <span><b>Subject</b> {preview.subject}</span>
            </div>
            <iframe className="gc-preview-frame" title="Email preview" srcDoc={preview.html} sandbox="" />
            <p className="small muted">The real code goes where it says ABCD-EFGH-JKLM.</p>
          </div>
        ) : previewErr ? (
          <div className="gc-preview-error">
            <p><strong>Couldn't load the preview</strong></p>
            <p className="small muted">{previewErr}</p>
            <Button variant="secondary" className="btn-sm" onClick={loadPreview}>Try again</Button>
          </div>
        ) : <Spinner />}
        {err && <ErrorBanner message={err} />}
      </Modal>
    );
  }

  return (
    <Modal title="Send a gift card or store credit" onClose={onClose}
      footer={<><Button variant="secondary" onClick={onClose}>Cancel</Button><Button onClick={openPreview} disabled={!valid}>Preview &amp; send</Button></>}>
    <div className="gc-send-form">
        <Field label="What are you sending?">
          <div className="gc-type">
            <button type="button" className={!credit ? 'active' : ''} onClick={() => setType('gift_card')}>
              <strong>Gift card</strong><span>Never expires</span>
            </button>
            <button type="button" className={credit ? 'active' : ''} onClick={() => setType('store_credit')}>
              <strong>Store credit</strong><span>Can have a use-by date</span>
            </button>
          </div>
        </Field>
        <Field label="Amount">
          <div className="gc-amounts">
            {AMOUNTS.map((a) => (
              <button type="button" key={a} className={`gc-amount ${Number(amount) === a ? 'active' : ''}`} onClick={() => setAmount(String(a))}>${a}</button>
            ))}
            <span className="gc-amount-custom">$<Input type="number" min={1} max={2000} step="0.01" value={amount} onChange={(e) => setAmount(e.target.value)} aria-label="Custom amount" /></span>
          </div>
        </Field>
        <Field label="Their email" hint="Where it's sent, from your shop's name."><Input type="email" value={email} onChange={(e) => setEmail(e.target.value)} placeholder="jess@example.com" /></Field>
        <Field label="Their first name (optional)" hint={<>Only used to greet them: “Hi {name.trim() || 'Jess'},”</>}><Input value={name} onChange={(e) => setName(e.target.value)} placeholder="Jess" /></Field>
        <Field label="Your note (optional)" hint={`Shown in its own box headed “A note from your shop”.`}>
          <Textarea rows={3} maxLength={500} value={message} onChange={(e) => setMessage(e.target.value)} placeholder="Congrats on winning our giveaway! 🎉" />
        </Field>
        {credit && <Toggle checked={hasExpiry} onChange={setHasExpiry} label="Add a use-by date" hint="After it, the credit can't be spent." />}
        {credit && hasExpiry && <Field label="Use by"><Input type="date" value={expiry} min={new Date().toISOString().slice(0, 10)} onChange={(e) => setExpiry(e.target.value)} /></Field>}
      </div>
      <p className="small muted">You'll see the exact email before it's sent.</p>
    </Modal>
  );
}

const TX_LABEL = { issue: 'Sent', purchase: 'Bought', redeem: 'Spent', refund: 'Refunded onto card', void: 'Cancelled' } as const;

function GiftCardModal({ card, onClose, onChanged }: { card: GiftCard; onClose: () => void; onChanged: () => void }) {
  const toast = useToast();
  const history = useLoad(() => listGiftCardHistory(card.id), [card.id]);
  const [email, setEmail] = useState(card.recipient_email ?? card.purchaser_email ?? '');
  const [busy, setBusy] = useState(false);
  const [confirmVoid, setConfirmVoid] = useState(false);
  const st = giftCardStatus(card);

  async function resend() {
    setBusy(true);
    try { await resendGiftCard(card.id, email.trim()); toast(`Sent to ${email.trim()}`); onChanged(); }
    catch (e: any) { toast(e.message, 'error'); } finally { setBusy(false); }
  }

  return (
    <Modal title={card.credit_type === 'store_credit' ? 'Store credit' : 'Gift card'} onClose={onClose} wide>
      <div className="gc-sent">
        <span className="gc-code-big">{card.code}</span>
        <p className="muted small"><Badge tone={TONE[st]}>{GIFT_STATUS_LABEL[st]}</Badge> {dollars(card.balance_cents)} left of {dollars(card.initial_cents)}</p>
      </div>
      <dl className="kv">
        <dt>For</dt><dd>{[card.recipient_name, card.recipient_email].filter(Boolean).join(' · ') || '—'}</dd>
        <dt>Type</dt><dd>{giftCardKind(card)}{card.purchaser_email && card.source === 'purchased' ? ` · ${card.purchaser_email}` : ''}</dd>
        {card.message && <><dt>Message</dt><dd>“{card.message}”</dd></>}
        <dt>Expires</dt><dd>{card.expires_at ? formatDate(card.expires_at) : 'Never'}</dd>
        <dt>Last emailed</dt><dd>{card.last_emailed_at ? formatDate(card.last_emailed_at, { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' }) : 'Not sent'}</dd>
      </dl>
      <h3 className="h3" style={{ marginTop: 20 }}>History</h3>
      {history.loading && !history.data ? <Spinner /> : (
        <ul className="list">
          {(history.data ?? []).map((t) => (
            <li key={t.id} className="list-row">
              <span className="grow">
                <span className="row-title">{TX_LABEL[t.kind]}{t.order_id && <> · <Link to={`/orders/${t.order_id}`} onClick={onClose}>view order</Link></>}</span>
                <span className="row-sub">{formatDate(t.created_at, { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' })}{t.note ? ` · ${t.note}` : ''}</span>
              </span>
              <span className="row-end">
                {t.amount_cents !== 0 && <span className="row-amount">{t.amount_cents > 0 ? '+' : '−'}{dollars(Math.abs(t.amount_cents))}</span>}
                <span className="small muted">{dollars(t.balance_after)} left</span>
              </span>
            </li>
          ))}
        </ul>
      )}
      {st !== 'cancelled' && (
        <div className="stack" style={{ marginTop: 20 }}>
          <Field label="Email it again">
            <div className="row-gap">
              <Input type="email" value={email} onChange={(e) => setEmail(e.target.value)} />
              <Button variant="secondary" onClick={resend} loading={busy} disabled={!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim())}>Send</Button>
            </div>
          </Field>
          {card.balance_cents > 0 && <button type="button" className="link-btn small danger-text" onClick={() => setConfirmVoid(true)}>Cancel this gift card</button>}
        </div>
      )}
      {confirmVoid && (
        <ConfirmModal title="Cancel this gift card?" danger confirmLabel="Cancel gift card"
          body={`${card.code} stops working straight away — its ${dollars(card.balance_cents)} can't be spent. Orders it already paid for aren't affected.`}
          onClose={() => setConfirmVoid(false)}
          onConfirm={async () => { await voidGiftCard(card.id); toast('Gift card cancelled'); onChanged(); onClose(); }} />
      )}
    </Modal>
  );
}
