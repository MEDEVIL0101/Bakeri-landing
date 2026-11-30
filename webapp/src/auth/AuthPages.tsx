import { rememberedReferralCode } from '../lib/referralMemory';
import { LOGO } from '../lib/brand';
import { useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react';
import { trackSite } from '../lib/siteTrack';
import { Link, Navigate, useLocation, useNavigate, useSearchParams } from 'react-router-dom';
import { appURL, supabase } from '../lib/supabase';
import { promoLine, rememberPlanIntent, usePlanPromo } from '../lib/plans';
import { Button, ErrorBanner, Field, Input, Spinner } from '../components/ui';
import { useAuth } from './AuthProvider';

export function AuthLayout({ title, subtitle, children, footer }: { title: string; subtitle?: ReactNode; children: ReactNode; footer?: ReactNode }) {
  return (
    <div className="auth-page">
      <a href="/" className="auth-logo"><img src={LOGO} alt="Bakeri" /></a>
      <div className="auth-card">
        <h1>{title}</h1>
        {subtitle && <p className="muted">{subtitle}</p>}
        {children}
      </div>
      {footer && <div className="auth-footer">{footer}</div>}
    </div>
  );
}

// Same rules as the iOS sign-up form (AuthView.passwordRules) and the
// Supabase project's password policy.
export function passwordRules(pw: string) {
  return [
    { label: 'At least 12 characters', met: pw.length >= 12 },
    { label: 'An uppercase letter', met: /[A-Z]/.test(pw) },
    { label: 'A lowercase letter', met: /[a-z]/.test(pw) },
    { label: 'A number', met: /[0-9]/.test(pw) },
  ];
}

export function PasswordRules({ password }: { password: string }) {
  return (
    <ul className="pw-rules">
      {passwordRules(password).map((r) => (
        <li key={r.label} className={r.met ? 'met' : ''}>{r.met ? '✓' : '•'} {r.label}</li>
      ))}
    </ul>
  );
}

export function friendlyAuthError(message: string): string {
  const m = message.toLowerCase();
  if (m.includes('invalid login credentials')) return 'That email and password don’t match. Check them and try again.';
  if (m.includes('email not confirmed')) return 'Please confirm your email first — check your inbox for the link we sent.';
  if (m.includes('rate limit') || m.includes('too many')) return 'Too many attempts. Please wait a few minutes and try again.';
  if (m.includes('weak') || m.includes('password should')) return 'That password is too weak. Use at least 12 characters with upper and lowercase letters and a number.';
  return message;
}

function AlreadySignedIn({ email, continueTo }: { email: string; continueTo: string }) {
  const { signOut } = useAuth();
  const navigate = useNavigate();
  return (
    <AuthLayout title="You’re already signed in" subtitle={email ? <>Signed in as <strong>{email}</strong>.</> : undefined}>
      <div className="stack">
        <Button className="btn-block" onClick={() => navigate(continueTo, { replace: true })}>Continue</Button>
        <Button variant="secondary" className="btn-block" onClick={() => signOut()}>Use a different account</Button>
      </div>
    </AuthLayout>
  );
}

export function LoginPage() {
  const { session } = useAuth();
  const location = useLocation();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [justSignedIn, setJustSignedIn] = useState(false);
  const from = (location.state as { from?: string } | null)?.from ?? '/';

  if (session && justSignedIn) return <Navigate to={from} replace />;
  // Already signed in (e.g. the site's "Sign in" in a browser that still has
  // a session) — ask, rather than dropping them into that account's app.
  if (session) return <AlreadySignedIn email={session.user.email ?? ''} continueTo={from} />;

  async function submit(e: FormEvent) {
    e.preventDefault();
    setJustSignedIn(true);
    setBusy(true); setError(null);
    const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
    setBusy(false);
    if (error) setError(friendlyAuthError(error.message));
  }

  return (
    <AuthLayout
      title="Log in"
      subtitle="Manage your orders, menu and customers from your computer."
      footer={<div className="stack-sm center">
        <span>New to Bakeri? <Link to="/signup">Create an account</Link></span>
        <span>Community Growth Partner? <Link to="/partner/login" state={location.state}>Sign in here</Link></span>
      </div>}
    >
      <form onSubmit={submit} className="stack">
        <Field label="Email">
          <Input type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value)} />
        </Field>
        <Field label="Password">
          <Input type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
        </Field>
        {error && <ErrorBanner message={error} />}
        <Button type="submit" loading={busy} className="btn-block">Log in</Button>
        <Link to="/forgot-password" className="center small">Forgot your password?</Link>
      </form>
    </AuthLayout>
  );
}

export function SignupPage() {
  const { session } = useAuth();
  const [params] = useSearchParams();
  // Email-only sign-up: name and business are asked on SetupPage after confirming.
  const firstName = '', lastName = '', business = '';
  // The invite email links here with the applicant's email (and referral
  // code) filled in; invite = their vendor_applications id.
  const [email, setEmail] = useState(params.get('email') ?? '');
  const [password, setPassword] = useState('');
  // A referral link lands on the homepage, which remembers the code for the
  // visit; its sign-up buttons don't always pass it on, so fall back to that
  // (like PlanPages does) or the referral is lost.
  const referral = params.get('ref') || rememberedReferral();
  const promo = usePlanPromo(referral);
  // From the site's "Try Pro free" / "Try Starter free" buttons.
  const planParam = params.get('plan');
  const intent = planParam === 'pro' || planParam === 'starter' ? planParam : null;
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sentTo, setSentTo] = useState<string | null>(null);
  useEffect(() => { if (!session) trackSite('signup_view', intent ?? undefined); }, []); // eslint-disable-line react-hooks/exhaustive-deps

  if (session) return <AlreadySignedIn email={session.user.email ?? ''} continueTo="/" />;

  const rulesMet = passwordRules(password).every((r) => r.met);

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!rulesMet) { setError('Please choose a stronger password.'); return; }
    setBusy(true); setError(null);
    const fullName = `${firstName.trim()} ${lastName.trim()}`.trim();
    // Same user_metadata keys as iOS AuthService.signUp — the confirmation
    // email template reads first_name, and the profile/referral setup reads
    // full_name, bakery_name and referral_code after confirmation.
    // signup_source: the before-user-created hook (20261031000005) only lets
    // accounts be made here on the web — the iPhone app is sign-in only.
    const data: Record<string, string> = { signup_source: 'web' };
    if (fullName) data.full_name = fullName;
    if (business.trim()) data.bakery_name = business.trim();
    if (firstName.trim()) data.first_name = firstName.trim();
    if (lastName.trim()) data.last_name = lastName.trim();
    if (referral.trim()) data.referral_code = referral.trim().toUpperCase();
    if (intent) { data.plan_intent = intent; rememberPlanIntent(intent); }
    const invite = params.get('invite');
    if (invite) data.vendor_application_id = invite;
    const { data: res, error } = await supabase.auth.signUp({
      email: email.trim(),
      password,
      options: { data, emailRedirectTo: appURL('auth/callback') },
    });
    setBusy(false);
    if (error) {
      const m = error.message.toLowerCase();
      setError(m.includes('already') ? 'An account with this email already exists. Please log in, or reset your password.' : friendlyAuthError(error.message));
      return;
    }
    // Supabase's anti-enumeration response for an existing confirmed
    // account: no session and an empty identities array.
    if (!res.session && res.user && res.user.identities?.length === 0) {
      setError('An account with this email already exists. Please log in, or reset your password.');
      return;
    }
    trackSite('signup_done', intent ?? undefined);
    if (!res.session) setSentTo(email.trim());
  }

  if (sentTo) {
    return (
      <AuthLayout title="Check your email" footer={<Link to="/login">Back to log in</Link>}>
        <p>We sent a confirmation link to <strong>{sentTo}</strong>. Open it to finish creating your account.</p>
        <p className="muted small">Can’t find it? Check your spam or promotions folder.</p>
      </AuthLayout>
    );
  }

  return (
    <AuthLayout
      title="Create your Bakerï account"
      footer={<>Already have an account? <Link to="/login">Log in</Link></>}
    >
      {referral.trim() && (promo
        ? <p className="ref-note">Promo code <b>{promo.code}</b>: <b>{promoLine(promo)}</b> when you pick it.</p>
        : <p className="ref-note">Referral code <b>{referral.trim().toUpperCase()}</b>: you’ll get <b>10% off your first 3 months</b> when you pick a plan.</p>
      )}
      <form onSubmit={submit} className="stack">
        <Field label="Email">
          <Input type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value)} />
        </Field>
        <Field label="Password">
          <Input type="password" autoComplete="new-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
        </Field>
        {password && <PasswordRules password={password} />}
        {error && <ErrorBanner message={error} />}
        <Button type="submit" loading={busy} className="btn-block">Create account</Button>
        <p className="muted small center">
          By creating an account you agree to the <a href="/terms-of-service.html" target="_blank" rel="noreferrer">Terms</a> and{' '}
          <a href="/privacy-policy.html" target="_blank" rel="noreferrer">Privacy Policy</a>.
        </p>
      </form>
    </AuthLayout>
  );
}

export function ForgotPasswordPage() {
  const [email, setEmail] = useState('');
  const [busy, setBusy] = useState(false);
  const [sent, setSent] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit(e: FormEvent) {
    e.preventDefault();
    setBusy(true); setError(null);
    const { error } = await supabase.auth.resetPasswordForEmail(email.trim(), { redirectTo: appURL('reset-password') });
    setBusy(false);
    if (error) setError(friendlyAuthError(error.message));
    else setSent(true);
  }

  return (
    <AuthLayout title="Reset your password" footer={<Link to="/login">Back to log in</Link>}>
      {sent ? (
        <p>If an account exists for <strong>{email}</strong>, we’ve emailed a link to reset the password. Open it on this device.</p>
      ) : (
        <form onSubmit={submit} className="stack">
          <Field label="Email">
            <Input type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value)} />
          </Field>
          {error && <ErrorBanner message={error} />}
          <Button type="submit" loading={busy} className="btn-block">Send reset link</Button>
        </form>
      )}
    </AuthLayout>
  );
}

export function ResetPasswordPage() {
  const { session, setRecovering } = useAuth();
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(params.get('error_description'));
  const [waited, setWaited] = useState(false);
  // ?token_hash= links are made by the team (admin generate_link) — e.g. a
  // "set your password" email for a shop we built for someone. Unlike the
  // ?code= links from Forgot password, they work on any device or browser.
  const tokenHash = params.get('token_hash');
  const welcome = params.get('welcome') === '1';
  const [verifying, setVerifying] = useState(!!tokenHash);
  const verifyStarted = useRef(false);

  useEffect(() => {
    if (!tokenHash || verifyStarted.current) return;
    verifyStarted.current = true; // the token works once — never verify twice
    supabase.auth.verifyOtp({ token_hash: tokenHash, type: 'recovery' }).then(({ error }) => {
      if (error) setError('This link has expired or was already used.');
      navigate(welcome ? '/reset-password?welcome=1' : '/reset-password', { replace: true });
      setVerifying(false);
    });
  }, [tokenHash, welcome, navigate]);

  // detectSessionInUrl exchanges ?code= in the background; give it a moment
  // before deciding the link didn't work.
  useEffect(() => { const t = setTimeout(() => setWaited(true), 2500); return () => clearTimeout(t); }, []);

  if (verifying || session === undefined || (!session && !waited && !error)) {
    return <AuthLayout title={welcome ? 'Set your password' : 'Reset your password'}><Spinner label="Checking your link…" /></AuthLayout>;
  }

  if (!session) {
    return (
      <AuthLayout title="Link expired" footer={<Link to="/login">Back to log in</Link>}>
        <p>This reset link has expired or was opened on a different device or browser. Request a new one and open it here.</p>
        <Link to="/forgot-password" className="btn btn-primary btn-block">Send a new link</Link>
      </AuthLayout>
    );
  }

  const rulesMet = passwordRules(password).every((r) => r.met);

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!rulesMet) return;
    setBusy(true); setError(null);
    const { error } = await supabase.auth.updateUser({ password });
    setBusy(false);
    if (error) { setError(friendlyAuthError(error.message)); return; }
    setRecovering(false);
    navigate('/', { replace: true });
  }

  return (
    <AuthLayout title={welcome ? 'Set your password' : 'Choose a new password'}>
      <form onSubmit={submit} className="stack">
        {welcome && <p className="muted">Signing in as {session.user.email}</p>}
        <Field label={welcome ? 'Password' : 'New password'}>
          <Input type="password" autoComplete="new-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
        </Field>
        <PasswordRules password={password} />
        {error && <ErrorBanner message={error} />}
        <Button type="submit" loading={busy} disabled={!rulesMet} className="btn-block">Save password</Button>
      </form>
    </AuthLayout>
  );
}

/** Landing page for the sign-up confirmation email link. */
export function AuthCallbackPage() {
  const { session } = useAuth();
  const [params] = useSearchParams();
  const [waited, setWaited] = useState(false);
  useEffect(() => { const t = setTimeout(() => setWaited(true), 2500); return () => clearTimeout(t); }, []);

  const err = params.get('error_description');
  if (session) return <Navigate to="/" replace />;
  if (!waited && !err) return <AuthLayout title="Confirming…"><Spinner /></AuthLayout>;
  // The confirmation itself happens on Supabase's side before this redirect,
  // so even when the browser can't finish signing in (link opened in a
  // different browser than the sign-up — PKCE needs the original one), the
  // account is confirmed and a normal log-in works.
  return (
    <AuthLayout title={err ? 'That link didn’t work' : 'Email confirmed'} footer={<Link to="/signup">Create an account</Link>}>
      <p>{err ? `${err}. ` : 'Your email is confirmed. '}Log in to continue.</p>
      <Link to="/login" className="btn btn-primary btn-block">Log in</Link>
    </AuthLayout>
  );
}

/** The referral code the site remembered (this visit, or the last 30 days). */
function rememberedReferral(): string {
  return rememberedReferralCode();
}
