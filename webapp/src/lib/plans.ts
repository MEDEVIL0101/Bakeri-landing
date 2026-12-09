// Vendor plans as the web app shows them. Server-side source of truth (Stripe
// prices, fee rates) is supabase/functions/_shared/plans.ts — keep the fee
// numbers here in step with PLAN_FEE_RATE there.
//
// Names (Harvey 2026-11-15): Basic / Creator (tier 'starter') / Creator Pro
// (tier 'pro') — the tier codes stay as they are in the database and Stripe.
//
// Tiers (Harvey 2026-10-30): a free trial on the plan they pick, then
// Starter $10/mo + 5% Bakeri fee per sale (existing vendors are
// grandfathered onto Starter, so they keep paying the 5%), or Pro $30/mo with
// no Bakeri fee; yearly billing is 2 months free ($100 / $300); Stripe card fees are the vendor's on both. TRIAL_DAYS must match the
// PLAN_TRIAL_DAYS secret (14; Harvey 2026-11-13, was 7). Plans are bought here on the web
// only — the iOS app never shows prices or links to buy (App Store
// anti-steering rules).

import { trackSite } from './siteTrack';
import { callFunction } from './api';
import { supabase } from './supabase';
import { useEffect, useState } from 'react';

// Basic (Harvey 2026-11-15): $3/mo — custom orders + web links only, and no card
// payments through Bakeri (the vendor collects payment directly), so no Bakeri fee.
export type PlanTier = 'basic' | 'starter' | 'pro';
export type BillingInterval = 'month' | 'year';

export interface VendorPlan {
  tier: PlanTier | 'none';
  status: string;
  billing_interval: BillingInterval | null;
  current_period_end: string | null;
  trial_end: string | null;
  trial_used_at: string | null;
  cancel_at_period_end: boolean;
  stripe_customer_id: string | null;
  grandfathered_starter: boolean;
  /** Complimentary Pro set by hand (never by Stripe) — wins over everything. */
  lifetime_pro?: boolean;
}

export interface PlanDef {
  tier: PlanTier;
  name: string;
  blurb: string;
  /** One line under the plan name on the plan picker. */
  tagline: string;
  /** USD per month. */
  price: number;
  /** USD per year when billed yearly — 2 months free (10 × the monthly price). */
  yearPrice: number;
  /** Launch-sale price for the first saleMonths months (Starter only). */
  salePrice?: number;
  saleMonths?: number;
  feePct: number;
  perks: string[];
}

export const PLANS: PlanDef[] = [
  { tier: 'basic', name: 'Starter', tagline: 'The best order management for bakers', blurb: 'Everything you need to take custom orders.', price: 3, yearPrice: 0, feePct: 0, // monthly only
    perks: ['Your storefront with custom order forms', 'Orders, quotes and invoices', 'Get paid your way: cash, e-transfer, Venmo', 'iPhone and web app'] },
  { tier: 'starter', name: 'Creator', tagline: 'Our standard plan: great order management, plus the tools you need to grow online', blurb: 'Pay as you grow.', price: 10, yearPrice: 100, feePct: 5,
    perks: ['A menu with checkout and pre-orders', 'Card payments, deposits and Tap to Pay', 'Digital downloads, courses and clubs', 'Insights and tips'] },
  { tier: 'pro', name: 'Creator Pro', tagline: 'One fixed price for the best of Bakerï', blurb: 'Keep every dollar of your sales.', price: 30, yearPrice: 300, feePct: 0,
    perks: ['No Bakeri fee on any sale', 'Email campaigns to your customer list', 'Best value once you sell about $400 a month'] },
];

export const TRIAL_DAYS = 14;
/** Yearly billing = this many months free (shown as "2 months free!"). */
export const YEARLY_FREE_MONTHS = 2;

// The plan a vendor picked on the website before signing up (the site's
// "Try Pro free" button → /app/signup?plan=pro, or "Try Starter free" →
// ?plan=starter, which opens every plan to compare). Kept in this browser and in
// user_metadata.plan_intent, so it survives the confirmation-email round trip
// even when the link opens on another device.
const INTENT_KEY = 'bakeri.planIntent';
export function rememberPlanIntent(tier: string | null): void {
  try { if (tier === 'pro' || tier === 'starter' || tier === 'basic') localStorage.setItem(INTENT_KEY, tier); } catch { /* private mode */ }
}
export function storedPlanIntent(): PlanTier | null {
  try { const t = localStorage.getItem(INTENT_KEY); return t === 'pro' || t === 'starter' || t === 'basic' ? t : null; } catch { return null; }
}
const CYCLE_KEY = 'bakeri.cycleIntent';
export function rememberCycleIntent(cycle: BillingInterval): void {
  try { localStorage.setItem(CYCLE_KEY, cycle); } catch { /* private mode */ }
}
export function storedCycleIntent(): BillingInterval | null {
  try { const c = localStorage.getItem(CYCLE_KEY); return c === 'month' || c === 'year' ? c : null; } catch { return null; }
}
export function clearPlanIntent(): void {
  try { localStorage.removeItem(INTENT_KEY); } catch { /* private mode */ }
}

/** One line for Settings: "Pro · trial ends Nov 22" etc. */
export function planSummary(plan: VendorPlan | null | undefined): string {
  const tier = effectiveTier(plan);
  if (tier === 'none' || !plan) return 'Choose a plan';
  const name = PLANS.find((p) => p.tier === tier)?.name ?? tier;
  const date = (iso: string | null) => (iso ? new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric' }) : '');
  if (!hasSubscription(plan)) return `${name} · free for you, forever`;
  if (plan.status === 'trialing' && plan.trial_end) return `${name} · free trial until ${date(plan.trial_end)}`;
  if (plan.status === 'past_due') return `${name} · payment failed — update your card`;
  if (plan.cancel_at_period_end && plan.current_period_end) return `${name} · ends ${date(plan.current_period_end)}`;
  return `${name} plan`;
}

export const TESTFLIGHT_URL = 'https://testflight.apple.com/join/Vbvma852';

const LIVE = ['trialing', 'active', 'past_due'];

/** A live Stripe subscription (trial included). */
export function hasSubscription(plan: VendorPlan | null | undefined): boolean {
  return !!plan && plan.tier !== 'none' && LIVE.includes(plan.status);
}

/** The tier the vendor actually has now, or 'none' (mirrors SQL effective_plan_tier). */
export function effectiveTier(plan: VendorPlan | null | undefined): PlanTier | 'none' {
  if (plan?.lifetime_pro) return 'pro';
  if (plan && hasSubscription(plan)) return plan.tier as PlanTier;
  return plan?.grandfathered_starter ? 'starter' : 'none';
}

/** Bakeri's fee on this vendor's storefront sales: none on Basic or Pro, 5% on Starter (mirrors _shared/plans.ts PLAN_FEE_RATE). */
export function planFeeRate(plan: VendorPlan | null | undefined): number {
  const t = effectiveTier(plan);
  return t === 'pro' || t === 'basic' ? 0 : 0.05;
}

/** Basic shops take custom orders only; menu checkout, products, courses, clubs, tips, campaigns and lead magnets need Starter or Pro. */
export function isBasic(plan: VendorPlan | null | undefined): boolean {
  return effectiveTier(plan) === 'basic';
}

/** "5% of each sale" / "nothing on Pro" style copy for the vendor's own plan. */
export function feeDescription(plan: VendorPlan | null | undefined): string {
  return planFeeRate(plan) === 0
    ? `Your ${effectiveTier(plan) === 'basic' ? 'Starter' : 'Creator Pro'} plan has no Bakeri service fee`
    : 'Bakeri’s service fee is 5% of each sale';
}

/**
 * The signed-in vendor's plan row. null = no row yet (never subscribed);
 * undefined = couldn't tell (e.g. the table isn't there yet) — callers
 * must not block the vendor on that.
 */
export async function loadPlan(userId: string): Promise<VendorPlan | null | undefined> {
  const { data, error } = await supabase.from('vendor_plans')
    .select('tier, status, billing_interval, current_period_end, trial_end, trial_used_at, cancel_at_period_end, stripe_customer_id, grandfathered_starter, lifetime_pro')
    .eq('user_id', userId).maybeSingle();
  if (error) return undefined;
  return (data as VendorPlan | null) ?? null;
}

/** Starts Stripe Checkout (or opens the billing portal for an existing subscriber) and leaves the page. */
export async function startCheckout(tier: PlanTier, interval: BillingInterval): Promise<void> {
  trackSite('checkout_start', `${tier}-${interval}`);
  const { url } = await callFunction<{ url: string }>('create-plan-checkout', { tier, interval });
  window.location.assign(url);
}

export async function openBillingPortal(): Promise<void> {
  const { url } = await callFunction<{ url: string }>('create-billing-portal-session', {});
  window.location.assign(url);
}

/** A plan promo code (plan_promo_codes): a longer free trial on one plan. */
export interface PlanPromo { code: string; tier: PlanTier; trial_days: number }

/** What a sign-up / referral code gives as a promo, or null (it may be a referral code). */
export function usePlanPromo(code: string | null | undefined): PlanPromo | null {
  const [promo, setPromo] = useState<PlanPromo | null>(null);
  useEffect(() => {
    const c = (code ?? '').trim();
    if (!c) { setPromo(null); return; }
    let live = true;
    supabase.rpc('resolve_plan_promo', { p_code: c }).then(({ data }) => { if (live) setPromo((data as PlanPromo | null) ?? null); });
    return () => { live = false; };
  }, [code]);
  return promo;
}

const TIER_NAME: Record<PlanTier, string> = { basic: 'Starter', starter: 'Creator', pro: 'Creator Pro' };
export function promoLine(p: PlanPromo): string {
  return `${p.trial_days} days free on ${TIER_NAME[p.tier]}`;
}

/** A live plan sale (plan_sales, e.g. Black Friday): percent off the first months of a monthly plan. */
export interface PlanSale { id: string; label: string; percent_off: number; months: number; ends_at: string | null; referral_percent_off?: number | null }

/** The sale as a referred vendor gets it: the referral 10% stacks on top (e.g. 50% → 60%). */
export function saleForReferral(sale: PlanSale | null, referred: boolean): PlanSale | null {
  if (!sale || !referred || !sale.referral_percent_off) return sale;
  return { ...sale, percent_off: sale.referral_percent_off };
}

export function usePlanSale(): PlanSale | null {
  const [sale, setSale] = useState<PlanSale | null>(null);
  useEffect(() => {
    let live = true;
    supabase.rpc('active_plan_sale').then(({ data }) => { if (live) setSale((data as PlanSale | null) ?? null); });
    return () => { live = false; };
  }, []);
  return sale;
}

/** The plan with the sale as its monthly sale price (create-plan-checkout applies the coupon). */
export function withSale(p: PlanDef, sale: PlanSale | null): PlanDef {
  if (!sale) return p;
  return { ...p, salePrice: Math.round(p.price * (100 - sale.percent_off)) / 100, saleMonths: sale.months };
}

/** "Ends Dec 1" for a sale's last day (Eastern). */
export function saleEnds(sale: PlanSale): string | null {
  if (!sale.ends_at) return null;
  const last = new Date(new Date(sale.ends_at).getTime() - 1000);
  return `Ends ${last.toLocaleDateString('en-US', { month: 'short', day: 'numeric', timeZone: 'America/Toronto' })}`;
}
