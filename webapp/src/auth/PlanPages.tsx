import { keepReferralCode, rememberedReferralCode } from '../lib/referralMemory';
import { useEffect, useState, type FormEvent } from 'react';
import { trackSite } from '../lib/siteTrack';
import { Link, Navigate, useNavigate, useSearchParams } from 'react-router-dom';
import { LOGO } from '../lib/brand';
import { Button, ErrorBanner, Field, Input, Spinner } from '../components/ui';
import { appURL, supabase } from '../lib/supabase';
import { PasswordRules, friendlyAuthError, passwordRules } from './AuthPages';
import { PLANS, TESTFLIGHT_URL, TRIAL_DAYS, YEARLY_FREE_MONTHS, clearPlanIntent, effectiveTier, rememberCycleIntent, rememberPlanIntent, storedCycleIntent, storedPlanIntent, hasSubscription, openBillingPortal, promoLine, saleEnds, saleForReferral, startCheckout, usePlanPromo, usePlanSale, withSale, type BillingInterval, type PlanDef, type PlanSale, type PlanTier } from '../lib/plans';
import { useAuth } from './AuthProvider';

/**
 * Plan picker ("Find the plan for you") — the step after creating an
 * account on the web, the page a vendor lands on when a trial or
 * subscription ends, and "Plan & billing" afterwards. Picking a plan with a
 * trial goes to the trial page (/plan/trial), then Stripe Checkout, and
 * back to /welcome. Web only: the iOS app never shows this.
 */
export function PlanPage() {
  const { plan, planLoading, signOut, session } = useAuth();
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const [busy, setBusy] = useState<PlanTier | 'portal' | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [cycle, setCycle] = useState<BillingInterval>('month');
  const current = effectiveTier(plan);
  useEffect(() => { trackSite('plan_view'); }, []);
  // A live Stripe subscription — switching plans then happens in Stripe's
  // billing portal, so there's only ever one per vendor. Grandfathered
  // accounts have free Starter with no subscription.
  const subscribed = hasSubscription(plan);
  // Lifetime Pro (set by hand): nothing to buy or switch.
  const lifetime = !!plan?.lifetime_pro;
  const grandfathered = !lifetime && !!plan?.grandfathered_starter;
  const trial = !plan?.trial_used_at && TRIAL_DAYS > 0;
  const lapsed = current === 'none' && !!plan?.stripe_customer_id;
  // Signed up with a referral code and hasn't had a plan yet → 10% off at checkout.
  // Visitors (the homepage sends them here first) bring their code in the link or from the homepage.
  const referred = !subscribed && !lifetime && !plan?.trial_used_at
    ? String(session ? (session.user.user_metadata?.referral_code ?? '') : (params.get('ref') || rememberedReferralCode())).trim().toUpperCase() || null
    : null;
  const promo = usePlanPromo(referred);
  // A live sale (Black Friday) for anyone choosing a first plan; it replaces the referral 10% on monthly.
  const liveSale = usePlanSale();
  const baseSale = current === 'none' && !subscribed && !lifetime && !grandfathered ? liveSale : null;
  // A referral code stacks its 10% on the sale (Black Friday 50% → 60%).
  const sale = saleForReferral(baseSale, !!referred && !promo);
  // New vendors see Pro first (the site's sign-up funnel); Skip → /plan?all shows every plan.
  // Starting from "Try Starter free" opens every plan straight away, so Pro sits beside it.
  // The account's own sign-up choice wins over this browser's, which can be left over from another sign-up.
  // Back from confirming their email: straight to the plan and billing cycle
  // they picked before creating the account (pricing comes first now).
  const intent = (session?.user.user_metadata?.plan_intent ?? storedPlanIntent()) as string | null;
  const cycleIntent = (session?.user.user_metadata?.plan_cycle ?? storedCycleIntent()) as string | null;
  // Signed in but the plan hasn't loaded yet: wait. Deciding now would treat
  // every existing vendor (e.g. free grandfathered Starter) as plan-less and
  // send them to a trial page with no way back into the app.
  if (session && plan === undefined && planLoading) return <div className="full-center"><Spinner /></div>;
  // Only someone who already picked a plan (before creating their account)
  // skips straight to its trial page; everyone else sees all three plans.
  if (trial && current === 'none' && !subscribed && !grandfathered && !params.has('all') && (intent === 'starter' || intent === 'basic' || intent === 'pro')) {
    const tier = intent;
    return <Navigate to={`/plan/trial?tier=${tier}${cycleIntent === 'month' || cycleIntent === 'year' ? `&cycle=${cycleIntent}` : ''}`} replace />;
  }

  function pick(tier: PlanTier) {
    clearPlanIntent();
    if (!session && referred) keepReferralCode(referred); // the trial page picks it up
    navigate(`/plan/trial?tier=${tier}&cycle=${cycle}&picked`);
  }

  async function manage() {
    setBusy('portal'); setError(null);
    try { await openBillingPortal(); } catch (e: any) { setError(e?.message ?? 'Something went wrong.'); setBusy(null); }
  }

  return (
    <div className="auth-page plan-page">
      {current !== 'none' && <Link to="/" className="plan-back" aria-label="Back to Bakerï">‹</Link>}
      <div className="plan-top">
      <div className="plan-head">
        <h1>{current !== 'none' ? 'Your plan' : lapsed ? 'Pick a plan to keep going' : trial ? `Sign up and get ${TRIAL_DAYS} days free` : 'Find the plan for you'}</h1>
        <p className="muted">
          {lifetime ? 'Creator Pro is free for you, for life. Nothing to pay and no Bakerï fee on your sales.'
            : grandfathered && !subscribed ? 'As one of our first vendors, Creator is free for you forever. Upgrade to Creator Pro any time to drop the 5% fee.'
            : current !== 'none' ? 'Switch plans any time.'
            : trial ? `Try any plan free for ${TRIAL_DAYS} days. You can cancel at any time.`
            : 'Your shop is paused until you pick a plan. Everything you set up is still here.'}
        </p>
      </div>
      {sale && <SaleBanner sale={sale} />}
      {sale && baseSale && sale.percent_off !== baseSale.percent_off && cycle === 'month' && (
        <p className="ref-note plan-ref">Referral code <b>{referred}</b>: an extra <b>{sale.percent_off - baseSale.percent_off}% off</b> on top of {baseSale.label}.</p>)}
      {referred && !(sale && cycle === 'month' && !promo) && (promo
        ? <p className="ref-note plan-ref">Promo code <b>{promo.code}</b>: <b>{promoLine(promo)}</b>.</p>
        : <p className="ref-note plan-ref">Your referral code <b>{referred}</b> is applied: <b>10% off your first 3 months</b>, taken off at checkout.</p>)}
      {!referred && current === 'none' && !subscribed && !lifetime && !grandfathered && !plan?.trial_used_at && <CodeEntry />}
      {error && <div className="plan-error"><ErrorBanner message={error} /></div>}
      {!lifetime && !grandfathered && !subscribed && (
        <div className="pk-cycle" role="tablist" aria-label="Billing cycle">
          <button type="button" role="tab" aria-selected={cycle === 'month'} className={cycle === 'month' ? 'on' : ''} onClick={() => setCycle('month')}>Monthly</button>
          <button type="button" role="tab" aria-selected={cycle === 'year'} className={cycle === 'year' ? 'on' : ''} onClick={() => setCycle('year')}>Annually <span className="pk-save">{YEARLY_FREE_MONTHS} months free!</span></button>
        </div>
      )}
      </div>
      <div className="plan-body">
      <div className={`pk-grid ${cycle === 'year' ? 'pk-two' : ''}`}>
        {PLANS.filter((p) => cycle === 'month' || p.tier !== 'basic').map((p) => {
          const isCurrent = current === p.tier;
          const pro = p.tier === 'pro';
          return (
            <section key={p.tier} className={`pk pk-${p.tier} ${isCurrent ? 'current' : ''}`}>
              {pro && <span className="pk-badge">Recommended</span>}
              <header className="pk-head"><h2>{p.name}</h2><p>{p.tagline}</p></header>
              <div className="pk-body">
                <PlanPrice p={cycle === 'month' && p.tier !== 'basic' ? withSale(p, sale) : p} grandfathered={grandfathered} lifetime={lifetime} cycle={cycle} />
                <p className="pk-sub">{p.tier === 'starter' && <b>Pay as you grow</b>}{p.tier === 'basic' ? 'Customers pay you directly' : p.feePct ? `${p.feePct}% Bakerï fee per sale` : 'No Bakerï fee on any sale'}</p>
                {isCurrent ? (
                  <Button variant="secondary" className="pk-btn" disabled>Current plan</Button>
                ) : lifetime ? (
                  <Button variant="secondary" className="pk-btn" disabled>Included in Creator Pro</Button>
                ) : grandfathered && p.tier === 'starter' ? (
                  // Back to free Starter = cancel Pro in the billing portal.
                  <Button variant="secondary" className="pk-btn" loading={busy === 'portal'} disabled={!!busy} onClick={manage}>Go back to free Creator</Button>
                ) : subscribed ? (
                  <Button variant={pro ? 'primary' : 'secondary'} className="pk-btn" loading={busy === 'portal'} disabled={!!busy} onClick={manage}>Switch to {p.name}</Button>
                ) : (
                  <Button variant={pro ? 'primary' : 'secondary'} className="pk-btn" loading={busy === p.tier} disabled={!!busy} onClick={() => pick(p.tier)}>
                    {trial ? `Try free for ${promo?.tier === p.tier ? promo.trial_days : TRIAL_DAYS} days` : `Choose ${p.name}`}
                  </Button>
                )}
                <p className="pk-lead">{p.tier === 'pro' ? 'All features in Creator, and' : p.tier === 'starter' ? 'All features in Starter, and' : 'Standout features:'}</p>
                <ul className="pk-perks">{p.perks.map((x) => <li key={x}>{x}</li>)}</ul>
              </div>
            </section>
          );
        })}
      </div>
      {current === 'none' && <AllInOne sale={sale} />}
      <p className="small muted plan-note">Prices in USD. Stripe card fees apply on every plan. Creator Pro costs $20 more a month than Creator and saves you 5% on every sale — so it pays for itself once you sell about $400 a month.</p>
      <div className="auth-footer plan-footer">
        {subscribed && <><button type="button" className="link-btn" onClick={manage} disabled={!!busy}>Manage billing &amp; invoices</button> · </>}
        {!session ? <>Already have an account? <Link to="/login">Log in</Link></>
          : current !== 'none' ? <Link to="/">Back to Bakerï</Link> : <button type="button" className="link-btn" onClick={signOut}>Sign out</button>}
      </div>
      </div>
    </div>
  );
}

function PlanPrice({ p, grandfathered, lifetime, cycle }: { p: PlanDef; grandfathered: boolean; lifetime: boolean; cycle: BillingInterval }) {
  if (lifetime && p.tier === 'pro') return <div className="pk-price"><b>$0</b><span>/month</span><small>Free for you, for life</small></div>;
  const m = (n: number) => `$${n % 1 ? n.toFixed(2) : n}`;
  if (grandfathered && p.tier === 'starter') return <div className="pk-price"><b>$0</b><span>/month</span><small>Free for you, forever</small></div>;
  if (cycle === 'year') {
    return (
      <div className="pk-price">
        <s>{m(p.price)}</s><b>{m(Math.round((p.yearPrice / 12) * 100) / 100)}</b><span>/mo</span>
        <small>{m(p.yearPrice)} billed annually</small>
      </div>
    );
  }
  if (p.salePrice) {
    return (
      <div className="pk-price">
        <s>{m(p.price)}</s><b>{m(p.salePrice)}</b><span>/month</span>
        <small>For your first {p.saleMonths} months, then {m(p.price)}/month · <em className="pk-saving">You save {m((p.price - p.salePrice) * (p.saleMonths ?? 1))}</em></small>
      </div>
    );
  }
  return <div className="pk-price"><b>{m(p.price)}</b><span>/month</span><small>Billed monthly</small></div>;
}

/**
 * "Claim a free 14-day trial" — between picking a plan and Stripe Checkout:
 * the billing cycle (yearly = 2 months free), what happens today and when the plan
 * starts. New vendors land here on Pro first; Skip opens every plan.
 */
export function TrialPage() {
  const { plan, session } = useAuth();
  const [params] = useSearchParams();
  const [cycleChoice, setCycle] = useState<BillingInterval>(params.get('cycle') === 'year' ? 'year' : 'month');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const p = PLANS.find((x) => x.tier === params.get('tier')) ?? PLANS.find((x) => x.tier === 'pro')!;
  // Basic is billed monthly only (Harvey 2026-11-15).
  const interval: BillingInterval = p.tier === 'basic' ? 'month' : cycleChoice;
  const trial = !plan?.trial_used_at && TRIAL_DAYS > 0;
  const fromPicker = params.has('picked');
  // A visitor's referral code: from the link, or the one the homepage kept.
  const visitorRef = (() => {
    let r = params.get('ref') ?? '';
    if (r) keepReferralCode(r); else r = rememberedReferralCode();
    return r.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 16);
  })();
  // Signed up with a referral code → 10% off the first 3 months at checkout.
  const referred = !plan?.trial_used_at && !plan?.lifetime_pro
    ? String(session?.user.user_metadata?.referral_code ?? (session ? '' : visitorRef)).trim().toUpperCase() || null
    : null;
  // A promo code for this plan lengthens the trial (create-plan-checkout applies it).
  const promo = usePlanPromo(referred);
  const trialDays = trial && promo?.tier === p.tier ? promo.trial_days : TRIAL_DAYS;
  const liveSale = usePlanSale();
  // A referral code stacks its 10% on the sale (Black Friday 50% → 60%).
  // Basic is already the lowest price — plan sales don't apply to it (create-plan-checkout agrees).
  const sale = p.tier === 'basic' ? null : saleForReferral(liveSale, !!referred && !promo);
  const pm = withSale(p, sale); // the monthly option, at the sale price while a sale is live
  // Visitors create their account here, after seeing the plan.
  const [showAccount, setShowAccount] = useState(false);
  useEffect(() => { if (!session) trackSite('plan_view', `${p.tier}-visitor`); }, []); // eslint-disable-line react-hooks/exhaustive-deps
  // Anyone who already has a plan (incl. free grandfathered Starter or
  // lifetime Pro) never sees a trial offer — their plan page has the way back.
  if (hasSubscription(plan) || (session && effectiveTier(plan) !== 'none')) return <Navigate to="/plan" replace />;

  const starts = new Date(Date.now() + trialDays * 86400000).toLocaleDateString(undefined, { month: 'short', day: 'numeric' });
  const money = (n: number) => `$${n % 1 ? n.toFixed(2) : n}`;
  const monthly = pm.salePrice ? `${money(pm.salePrice)}/month for your first ${pm.saleMonths} months, then ${money(pm.price)}/month` : `${money(pm.price)}/month`;
  const then = interval === 'year' ? `${money(p.yearPrice)}/year` : monthly;

  async function go() {
    if (!session) { setShowAccount(true); trackSite('signup_view', p.tier); return; }
    setBusy(true); setError(null);
    clearPlanIntent();
    try { await startCheckout(p.tier, interval); } catch (e: any) { setError(e?.message ?? 'Something went wrong. Please try again.'); setBusy(false); }
  }

  return (
    <div className="auth-page trial-page">
      <div className="plan-top">
      {fromPicker ? <Link to="/plan?all" className="trial-back">‹ Back to plans</Link> : <Link to="/plan?all" className="trial-skip">See all plans</Link>}
      <h1 className="trial-title">{trial ? <>Claim a free<br />{trialDays}-day {p.name} trial</> : <>Start {p.name}</>}</h1>
      <p className="trial-sub">{p.tier === 'pro' ? 'One fixed price for the best of Bakerï, with no Bakerï fee on any sale.' : p.tier === 'basic' ? 'The best order management for bakers. Customers pay you directly.' : 'Great order management, plus the tools you need to grow online. Pay as you grow: 5% per sale.'}</p>
      {sale && <SaleBanner sale={sale} />}
      {sale && liveSale && sale.percent_off !== liveSale.percent_off && interval === 'month' && (
        <p className="ref-note plan-ref">Referral code <b>{referred}</b>: an extra <b>{sale.percent_off - liveSale.percent_off}% off</b> on top of {liveSale.label}.</p>)}
      {referred && !(sale && interval === 'month' && !promo) && (promo
        ? <p className="ref-note plan-ref">Promo code <b>{promo.code}</b>: <b>{promoLine(promo)}</b>{promo.tier !== p.tier ? ' (pick that plan to use it)' : ''}.</p>
        : <p className="ref-note plan-ref">Referral code <b>{referred}</b>: <b>10% off your first 3 months</b>{interval === 'year' ? ' (10% off your first year)' : ''}, taken off at checkout.</p>)}
      {!referred && !plan?.trial_used_at && !plan?.lifetime_pro && <CodeEntry />}
      {error && <div className="plan-error"><ErrorBanner message={error} /></div>}
      </div>
      <div className="trial-cols">
      <div className="trial-left">
      {/* Basic has one price (monthly), so no billing picker — the steps below say it. */}
      {p.tier !== 'basic' && (
      <div className="cycle" role="radiogroup" aria-label="Billing cycle">
        <button type="button" role="radio" aria-checked={interval === 'month'} className={`cycle-opt ${interval === 'month' ? 'on' : ''}`} onClick={() => setCycle('month')}>
          {sale && <span className="cycle-save">{sale.percent_off}% off</span>}
          <b>{pm.salePrice ? <s>{money(pm.price)}</s> : null}{money(pm.salePrice ?? pm.price)}<small>/mo</small></b>
          <span>Monthly</span>
          <small>{pm.salePrice ? `For ${pm.saleMonths} months, then ${money(pm.price)}/month` : `${money(pm.price)}/month${trial ? ' after trial' : ''}`}</small>
        </button>
        <button type="button" role="radio" aria-checked={interval === 'year'} className={`cycle-opt ${interval === 'year' ? 'on' : ''}`} onClick={() => setCycle('year')}>
          <span className="cycle-save">{YEARLY_FREE_MONTHS} months free</span>
          <b>{money(Math.round((p.yearPrice / 12) * 100) / 100)}<small>/mo</small></b>
          <span>Yearly</span>
          <small>{money(p.yearPrice)}/year{trial ? ' after trial' : ''}</small>
        </button>
      </div>
      )}
      <ol className="trial-steps">
        <li><span className="ts-dot hot"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 8h12l1 12H5L6 8Z"/><path d="M9 10V7a3 3 0 0 1 6 0v3"/></svg></span><div><b>Today</b><p>Your shop is ready to go — take orders and get paid. Cancel any time.</p></div></li>
        {trial && <li><span className="ts-dot"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="4" y="6" width="16" height="12" rx="2"/><path d="m5 8 7 5 7-5"/></svg></span><div><b>Any time before {starts}</b><p>Cancel in two clicks from Settings → Plan &amp; billing and you won’t be charged. We’ll email you a reminder 3 days before your trial ends.</p></div></li>}
        <li><span className="ts-dot"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="4" y="5.5" width="16" height="14" rx="2"/><path d="M4 10h16M8.5 3.5v4M15.5 3.5v4"/></svg></span><div><b>{trial ? `First charge on ${starts}` : 'Then'}</b><p>{trial ? `${then}, unless you cancel during the trial.` : `${then}. Cancel any time.`}</p></div></li>
      </ol>
      </div>
      {/* The checkout summary: what they picked, when it's charged, what's due now. */}
      <section className="trial-sum" aria-label="Summary">
        <h2>{p.name}</h2>
        <dl>
          <div><dt>{interval === 'year' ? 'Yearly plan' : 'Monthly plan'}</dt><dd>{interval === 'year' ? `${money(p.yearPrice)}/year` : `${money(pm.salePrice ?? pm.price)}/month`}
            {interval === 'month' && pm.salePrice ? <small>for {pm.saleMonths} months, then {money(pm.price)}/month</small> : null}</dd></div>
          {trial && <div><dt>Free trial</dt><dd>{trialDays} days</dd></div>}
          {trial && <div><dt>First charge</dt><dd>{starts}</dd></div>}
          <div className="due"><dt>Due today</dt><dd>{trial ? '$0.00' : interval === 'year' ? money(p.yearPrice) : money(pm.salePrice ?? pm.price)}</dd></div>
        </dl>
        {!showAccount && <Button className="trial-btn" loading={busy} onClick={go}>{trial ? 'Continue with free trial' : 'Continue to payment'}</Button>}
        {showAccount && !session && <TrialAccountForm tier={p.tier} interval={interval} planName={p.name} referral={visitorRef} />}
        {trial && <p className="trial-note">Reminder email 3 days before your trial ends. Cancel in two clicks.</p>}
        <p className="trial-note">Prices in USD. Stripe card fees apply.</p>
        {!session && <p className="trial-note">Already have an account? <Link to="/login">Log in</Link></p>}
      </section>
      </div>
      <div className="trial-more">
      <AllInOne sale={sale} />
      </div>
    </div>
  );
}

/**
 * "Have a referral or promo code?" — for people who were told a code instead
 * of tapping the link. A visitor's code goes in the link (?ref=) and is kept
 * like a link's; a signed-in vendor's goes in user_metadata.referral_code,
 * where create-plan-checkout reads it, and a referral is recorded right away
 * (attribute_referral) in case their profile already exists.
 */
function CodeEntry() {
  const { session } = useAuth();
  const [, setParams] = useSearchParams();
  const [open, setOpen] = useState(false);
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function apply(e: FormEvent) {
    e.preventDefault();
    const c = code.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 16);
    if (!c) return;
    setBusy(true); setError(null);
    const [{ data: promo }, { data: ref }] = await Promise.all([
      supabase.rpc('resolve_plan_promo', { p_code: c }),
      supabase.rpc('resolve_referral_code', { p_code: c }),
    ]);
    const isReferral = (ref as { status?: string } | null)?.status === 'valid';
    if (!promo && !isReferral) { setBusy(false); setError('We couldn’t find that code. Check the spelling and try again.'); return; }
    if (session) {
      const { error: err } = await supabase.auth.updateUser({ data: { referral_code: c } });
      if (err) { setBusy(false); setError('Couldn’t add your code. Please try again.'); return; }
      if (isReferral && !promo) await supabase.rpc('attribute_referral', { p_code: c });
    } else {
      keepReferralCode(c);
      setParams((prev) => { const next = new URLSearchParams(prev); next.set('ref', c); return next; }, { replace: true });
    }
    setBusy(false);
  }

  if (!open) {
    return <p className="code-entry-link"><button type="button" onClick={() => setOpen(true)}>Have a referral or promo code?</button></p>;
  }
  return (
    <form className="code-entry" onSubmit={apply}>
      <div className="code-entry-row">
        <Input value={code} onChange={(e) => setCode(e.target.value)} placeholder="Enter your code" aria-label="Referral or promo code"
          autoFocus autoCapitalize="characters" autoComplete="off" maxLength={24} />
        <Button type="submit" variant="secondary" loading={busy} disabled={!code.trim()}>Apply</Button>
      </div>
      {error && <p className="code-entry-error">{error}</p>}
    </form>
  );
}

function SaleBanner({ sale }: { sale: PlanSale }) {
  const ends = saleEnds(sale);
  return (
    <div className="sale-banner" role="note">
      <span className="ps-tag">{sale.label}</span>
      <b>{sale.percent_off}% off your first {sale.months} months*</b>
      <span>on monthly plans{ends ? ` · ${ends}` : ''}</span>
      <small className="sale-foot">*Discount applies to Creator and Creator Pro plans only. Not available on Starter.</small>
    </div>
  );
}

/** What the same tools cost separately — typical starting prices, monthly billing, USD (checked Nov 2026). */
const SEPARATE: [string, string, number][] = [
  ['Link in bio', 'Linktree Pro', 15],
  ['Online store & checkout', 'Shopify Basic', 39],
  ['Custom order forms', 'Jotform Bronze', 39],
  ['Mailing list & campaigns', 'Mailchimp Essentials', 13],
  ['Courses', 'Teachable Starter', 39],
];

function AllInOne({ sale }: { sale: PlanSale | null }) {
  const pro = withSale(PLANS.find((x) => x.tier === 'pro')!, sale);
  const total = SEPARATE.reduce((n, [, , price]) => n + price, 0);
  const ours = pro.salePrice ?? pro.price;
  return (
    <section className="aio" aria-label="Bakerï compared with separate tools">
      <h2>Everything in one place</h2>
      <p className="aio-sub">What it costs to piece the same thing together</p>
      <div className="aio-in">
        <table>
          <tbody>
            {SEPARATE.map(([what, tool, price]) => (
              <tr key={what}><th scope="row">{what}<small>{tool}</small></th><td>${price}/mo</td></tr>
            ))}
          </tbody>
        </table>
        <div className="aio-us">
          <p>Separately <s>${total}/mo</s></p>
          <h3>Bakerï Creator Pro</h3>
          <div className="aio-price"><b>${ours}</b>/mo</div>
          <p>All of it, no Bakerï fee on sales</p>
          <p className="aio-save">Save ${total - ours} a month{pro.salePrice ? ` for your first ${pro.saleMonths} months, then $${total - pro.price} a month` : ''}.</p>
        </div>
      </div>
      <p className="aio-fine">Typical starting prices on monthly billing, in USD, November 2026. Card processing fees apply everywhere; Teachable Starter also takes 7.5% of each sale.</p>
    </section>
  );
}

/**
 * The account, made last: email + password on the trial page, with the
 * plan, billing cycle and any referral code kept in user_metadata so the
 * confirmation link brings them straight back to this trial (PlanPage).
 */
function TrialAccountForm({ tier, interval, planName, referral }: { tier: PlanTier; interval: BillingInterval; planName: string; referral: string }) {
  const [params] = useSearchParams();
  const [email, setEmail] = useState(params.get('email') ?? '');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sentTo, setSentTo] = useState<string | null>(null);
  const rulesMet = passwordRules(password).every((r) => r.met);

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!rulesMet) { setError('Please choose a stronger password.'); return; }
    setBusy(true); setError(null);
    // signup_source: the before-user-created hook only allows web sign-ups.
    const data: Record<string, string> = { signup_source: 'web', plan_intent: tier, plan_cycle: interval };
    if (referral) data.referral_code = referral;
    rememberPlanIntent(tier);
    rememberCycleIntent(interval);
    const { data: res, error } = await supabase.auth.signUp({
      email: email.trim(), password, options: { data, emailRedirectTo: appURL('auth/callback') },
    });
    setBusy(false);
    const exists = 'An account with this email already exists. Log in to continue, or reset your password.';
    if (error) { setError(error.message.toLowerCase().includes('already') ? exists : friendlyAuthError(error.message)); return; }
    if (!res.session && res.user && res.user.identities?.length === 0) { setError(exists); return; }
    trackSite('signup_done', tier);
    if (!res.session) setSentTo(email.trim());
  }

  if (sentTo) {
    return (
      <div className="trial-account">
        <h2>Check your email</h2>
        <p>We sent a link to <b>{sentTo}</b>. Open it and you’ll come straight back here to start your {planName} trial.</p>
        <p className="muted small">Can’t find it? Check your spam or promotions folder.</p>
      </div>
    );
  }

  return (
    <form className="trial-account stack" onSubmit={submit}>
      <h2>Create your Bakerï account</h2>
      <Field label="Email"><Input type="email" autoComplete="email" required autoFocus value={email} onChange={(e) => setEmail(e.target.value)} /></Field>
      <Field label="Password"><Input type="password" autoComplete="new-password" required value={password} onChange={(e) => setPassword(e.target.value)} /></Field>
      {password && <PasswordRules password={password} />}
      {error && <ErrorBanner message={error} />}
      <Button type="submit" loading={busy} className="btn-block">Create account &amp; continue</Button>
      <p className="muted small center">
        By creating an account you agree to the <a href="/terms-of-service.html" target="_blank" rel="noreferrer">Terms</a> and{' '}
        <a href="/privacy-policy.html" target="_blank" rel="noreferrer">Privacy Policy</a>.
      </p>
    </form>
  );
}

/**
 * Back from Stripe Checkout: confirms the plan (or trial) and
 * offers the iPhone app. Stripe's webhook can land a moment after the
 * redirect, so a checkout return polls the plan briefly.
 */
export function WelcomePage() {
  const { plan, refreshPlan, profile } = useAuth();
  const [params] = useSearchParams();
  const fromCheckout = params.has('checkout');
  const [waiting, setWaiting] = useState(fromCheckout && effectiveTier(plan) === 'none');

  useEffect(() => {
    if (!waiting) return;
    let alive = true;
    (async () => {
      for (let i = 0; i < 10 && alive; i++) {
        const p = await refreshPlan();
        if (effectiveTier(p) !== 'none') break;
        await new Promise((r) => setTimeout(r, 1500));
      }
      if (alive) setWaiting(false);
    })();
    return () => { alive = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const tier = effectiveTier(plan);
  const name = PLANS.find((p) => p.tier === tier)?.name ?? '';
  const trialEnds = plan?.status === 'trialing' && plan.trial_end
    ? new Date(plan.trial_end).toLocaleDateString(undefined, { month: 'long', day: 'numeric' }) : null;
  const setUp = !!profile?.business_name?.trim();

  return (
    <div className="auth-page">
      <a href="/" className="auth-logo"><img src={LOGO} alt="Bakeri" /></a>
      <div className="auth-card">
        {waiting ? (
          <Spinner label="Confirming your plan…" />
        ) : (
          <>
            <h1>{tier === 'none' ? 'Almost there' : trialEnds ? `Your ${name} trial has started` : `You’re on ${name}`}</h1>
            {tier === 'none' ? (
              <p className="muted">Your payment is still being confirmed. It can take a minute — refresh this page, or carry on and it’ll catch up.</p>
            ) : (
              <p className="muted">
                {trialEnds ? `It’s free until ${trialEnds} — we’ll email you before your first charge. ` : ''}
                {setUp ? 'You’re all set.' : 'Next, set up your shop — on the web here, or in the iPhone app.'}
              </p>
            )}
            <div className="welcome-app">
              <strong>Get the iPhone app</strong>
              <p className="small muted">Bakerï for iPhone is in beta on TestFlight. Install TestFlight, open this link on your iPhone, and sign in with the account you just made.</p>
              <a className="btn btn-primary" href={TESTFLIGHT_URL} target="_blank" rel="noopener noreferrer"><span>Get it on TestFlight</span></a>
            </div>
            <p className="small muted">On Android or a computer? Bakerï works right here in your browser — add it to your home screen for one-tap access.</p>
            <Link to="/" className="btn btn-secondary"><span>{setUp ? 'Go to Bakerï' : 'Set up my shop on the web'}</span></Link>
          </>
        )}
      </div>
    </div>
  );
}
