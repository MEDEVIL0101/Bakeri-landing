import { Link, Outlet } from 'react-router-dom';
import './site-skin.css';

/**
 * The marketing site's header and footer around the web app's public pages
 * (plans, trial, sign in / sign up, password reset, partner sign-in,
 * welcome), so they match bakeriapp.com. Mirrors the static site's
 * assets/site-v4/site-pages.css shell — change both together.
 * The vendor dashboard (AppShell) never uses this.
 */
const SITE = 'https://bakeriapp.com';

export function SiteChrome() {
  return (
    <div className="site-skin">
      <div className="ss-announce" role="note">
        <span className="ss-star">✦</span>The Holiday Edit<span className="ss-star">✦</span>
        <span className="ss-hide-sm">Open your storefront in time for the season. </span>14 days free
      </div>
      <header className="ss-nav">
        <div className="ss-nav-in">
          <nav className="ss-links" aria-label="Main">
            <a href={`${SITE}/#why`}>Why Bakerï</a>
            <a href={`${SITE}/#link`}>Link in bio</a>
            <a href={`${SITE}/#checkout`}>Checkout</a>
          </nav>
          <a className="ss-brand" href={`${SITE}/`} aria-label="Bakerï home">
            <img src="/assets/brand/bakeri-wordmark-filigree.png" alt="Bakerï" width={1100} height={582} />
          </a>
          <div className="ss-auth">
            <Link className="ss-signin" to="/login">Sign in</Link>
            <Link className="ss-signup" to="/plan?all">Sign up</Link>
          </div>
        </div>
      </header>
      <main className="ss-main">
        <Outlet />
      </main>
      <footer className="ss-foot">
        <div className="ss-foot-in">
          <a className="ss-foot-mark" href={`${SITE}/`} aria-label="Bakerï home" />
          <nav className="ss-foot-links" aria-label="Footer">
            <Link to="/login">Sign in</Link>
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
            <span>Happy holidays from all of us at Bakerï</span>
            <span>© 2026 Bakerï — All rights reserved</span>
          </div>
        </div>
      </footer>
    </div>
  );
}
