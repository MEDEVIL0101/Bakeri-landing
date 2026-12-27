import { supabase } from './supabase';
import { callFunction, check } from './api';

/**
 * Gift cards & store credit (2026-12-26). A code with a balance, held by this
 * shop: issued as credit (a giveaway prize, an apology) or bought by a shopper.
 * Spent at storefront checkout; refunds put the gift card share back.
 * Server: migration 20261226000001_gift_cards.sql, gift-cards edge function.
 */
export interface GiftCard {
  id: string;
  code: string;
  source: 'issued' | 'purchased';
  /** What the shop called it when sending: a gift card (never expires) or store credit (may expire). Bought ones are gift cards. */
  credit_type: 'gift_card' | 'store_credit';
  initial_cents: number;
  balance_cents: number;
  currency: string;
  recipient_name: string | null;
  recipient_email: string | null;
  message: string | null;
  purchaser_name: string | null;
  purchaser_email: string | null;
  expires_at: string | null;
  voided_at: string | null;
  last_emailed_at: string | null;
  created_at: string;
}

export interface GiftCardTx {
  id: string;
  kind: 'issue' | 'purchase' | 'redeem' | 'refund' | 'void';
  amount_cents: number;
  balance_after: number;
  order_id: string | null;
  note: string | null;
  created_at: string;
}

export type GiftCardStatus = 'active' | 'used' | 'expired' | 'cancelled';

export function giftCardStatus(c: GiftCard, now = Date.now()): GiftCardStatus {
  if (c.voided_at) return 'cancelled';
  if (c.expires_at && Date.parse(c.expires_at) <= now) return 'expired';
  if (c.balance_cents <= 0) return 'used';
  return 'active';
}

export const GIFT_STATUS_LABEL: Record<GiftCardStatus, string> = {
  active: 'Active', used: 'Used up', expired: 'Expired', cancelled: 'Cancelled',
};

export async function listGiftCards(userId: string): Promise<GiftCard[]> {
  return check(await supabase.from('gift_cards')
    .select('id, code, source, credit_type, initial_cents, balance_cents, currency, recipient_name, recipient_email, message, purchaser_name, purchaser_email, expires_at, voided_at, last_emailed_at, created_at')
    .eq('user_id', userId).order('created_at', { ascending: false })) as GiftCard[];
}

export async function listGiftCardHistory(cardId: string): Promise<GiftCardTx[]> {
  return check(await supabase.from('gift_card_transactions')
    .select('id, kind, amount_cents, balance_after, order_id, note, created_at')
    .eq('gift_card_id', cardId).order('created_at', { ascending: true })) as GiftCardTx[];
}

export type CreditType = 'gift_card' | 'store_credit';

export async function issueGiftCard(p: {
  amount_cents: number; credit_type: CreditType; recipient_name: string; recipient_email: string; message: string; expires_at: string | null;
}): Promise<{ gift_card: GiftCard; emailed: boolean }> {
  return callFunction('gift-cards', { action: 'issue', ...p });
}

/** The exact email "issue" would send — rendered by the same server code. */
export async function previewGiftCardEmail(p: {
  amount_cents: number; credit_type: CreditType; recipient_name: string; message: string; expires_at: string | null;
}): Promise<{ subject: string; html: string; from: string; reply_to: string | null }> {
  return callFunction('gift-cards', { action: 'preview', ...p });
}

/** How a card is described to the shop. */
export function giftCardKind(c: Pick<GiftCard, 'source' | 'credit_type' | 'purchaser_name' | 'purchaser_email'>): string {
  if (c.source === 'purchased') return `Gift card bought by ${c.purchaser_name || c.purchaser_email || 'a shopper'}`;
  return c.credit_type === 'store_credit' ? 'Store credit you sent' : 'Gift card you sent';
}

export async function resendGiftCard(id: string, email?: string): Promise<void> {
  await callFunction('gift-cards', { action: 'resend', gift_card_id: id, ...(email ? { email } : {}) });
}

export async function voidGiftCard(id: string): Promise<void> {
  const { error } = await supabase.rpc('gift_card_void', { p_card: id });
  if (error) throw new Error(error.message);
}
