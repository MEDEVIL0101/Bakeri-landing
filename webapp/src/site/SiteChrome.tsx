import type { ReactNode } from 'react';
import { Link, Outlet } from 'react-router-dom';
import { useAuth } from '../auth/AuthProvider';
import './site-skin.css';

/**
 * The marketing site's header and footer around the web app's public pages
 * (plans, trial, sign in / sign up, password reset, partner sign-in,
 * welcome), so they match bakeriapp.com. Mirrors the static site's
 * assets/site-v7/pages.css shell — change both together.
 * Signed-in vendors (welcome, shop setup, 2FA) don't see the trial strip or
 * the Sign in / Sign up buttons. The vendor dashboard (AppShell) never uses this.
 */
const SITE = 'https://bakeriapp.com';

export function SiteChrome({ children }: { children?: ReactNode }) {
  const { session } = useAuth();
  return (
    <div className="site-skin">
      {!session && (
        <div className="ss-announce" role="note">
          <span className="ss-hide-sm">New year, new shop. </span>Your first 14 days are free.
        </div>
      )}
      <header className="ss-nav">
        <div className="ss-nav-in">
          <nav className="ss-links" aria-label="Main">
            <a href={`${SITE}/#why`}>Why Bakerï</a>
            <a href={`${SITE}/#link`}>Link in bio</a>
            <a href={`${SITE}/#checkout`}>Checkout</a>
          </nav>
          <a className="ss-brand" href={`${SITE}/`} aria-label="Bakerï home">
            <img src="/assets/brand/bakeri-wordmark-2027-pink.svg" alt="Bakerï" width={134} height={34} />
          </a>
          <div className="ss-auth">
            {!session && <Link className="ss-signin" to="/login">Sign in</Link>}
            {!session && <Link className="ss-signup" to="/plan?all">Sign up</Link>}
          </div>
        </div>
      </header>
      <main className="ss-main">
        {children ?? <Outlet />}
      </main>
      <footer className="ss-foot">
        <div className="ss-foot-in">
          <a className="ss-foot-mark" href={`${SITE}/`} aria-label="Bakerï home">
            <img src="/assets/brand/bakeri-wordmark-2027-pink.svg" alt="" width={228} height={58} />
          </a>
          <nav className="ss-foot-links" aria-label="Footer">
            {!session && <Link to="/login">Sign in</Link>}
            <a href={`${SITE}/referral-program.html`}>Referral program</a>
            <a href={`${SITE}/community-growth-partners.html`}>Growth partners</a>
            <Link to="/partner/login">Partner login</Link>
            <a href={`${SITE}/blog/`}>Blog</a>
            <a href="mailto:hello@bakeriapp.com">Help</a>
            <a href={`${SITE}/privacy-policy.html`}>Privacy policy</a>
            <a href={`${SITE}/terms-of-service.html`}>Terms and conditions</a>
            <a href={`${SITE}/vendor-terms.html`}>Vendor terms</a>
            <a href={`${SITE}/accessibility.html`}>Accessibility</a>
          </nav>
          <div className="ss-foot-bot">
            <span>© 2026 Bakerï. All rights reserved.</span>
          </div>
        </div>
      </footer>
    </div>
  );
}
