import { useEffect, useState } from 'react';
import { useAuth } from '../auth/AuthProvider';

/**
 * "Preview this listing" (2026-12-21): pops up the listing exactly as a
 * visitor sees it when they open it — the real storefront listing page
 * (baker/index.html ?preview_item=, owner-only via get_listing_preview), shown
 * on its own with nothing of the storefront around it. Live or not yet live.
 * Checkout and visit counting are off.
 */
export function ListingPreviewModal({ listingId, onClose }: { listingId: string; onClose: () => void }) {
  const { profile } = useAuth();
  const [live, setLive] = useState<boolean | null>(null);
  const [device, setDevice] = useState<'desktop' | 'phone'>(() => (window.innerWidth < 720 ? 'phone' : 'desktop'));
  const shop = profile?.profile_slug ? `/${encodeURIComponent(profile.profile_slug)}` : `/baker/index.html?id=${profile?.id ?? ''}`;
  const url = `${shop}${shop.includes('?') ? '&' : '?'}preview_item=${listingId}`;

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose(); };
    const onMsg = (e: MessageEvent) => {
      if (e.origin === window.location.origin && e.data?.type === 'bakeri-listing-preview') setLive(!!e.data.live);
    };
    document.addEventListener('keydown', onKey);
    window.addEventListener('message', onMsg);
    const prev = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.removeEventListener('keydown', onKey); window.removeEventListener('message', onMsg); document.body.style.overflow = prev; };
  }, [onClose]);

  return (
    <div className="lp-overlay" role="dialog" aria-modal="true" aria-label="Preview this listing">
      <header className="lp-bar">
        <strong>Preview this listing</strong>
        <span className="muted small lp-hint">
          {live === null ? 'Exactly what a visitor sees when they open this listing.'
            : live ? 'Live on your storefront · exactly what a visitor sees.'
            : 'Not live yet · only you can see this. Exactly what a visitor will see.'}
        </span>
        <div className="seg lp-seg">
          <button type="button" className={device === 'desktop' ? 'active' : ''} onClick={() => setDevice('desktop')}>Desktop</button>
          <button type="button" className={device === 'phone' ? 'active' : ''} onClick={() => setDevice('phone')}>Phone</button>
        </div>
        <a className="btn btn-ghost" href={url} target="_blank" rel="noreferrer">Open in new tab ↗</a>
        <button type="button" className="btn btn-primary" onClick={onClose}>Close</button>
      </header>
      <div className={`lp-stage ${device}`}>
        <iframe key={device} src={url} title="Listing preview" className="lp-frame" />
      </div>
    </div>
  );
}
