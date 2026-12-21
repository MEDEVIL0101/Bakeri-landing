import { useEffect, useState } from 'react';
import { useAuth } from '../auth/AuthProvider';

/**
 * "Preview this listing" (2026-12-21): pops up the vendor's REAL storefront —
 * loaded exactly as a visitor gets it — with this listing opened on top as if
 * it had been tapped, live or not yet live (baker/index.html ?preview_item=,
 * owner-only via get_listing_preview). Checkout and visit counting are off.
 */
export function ListingPreviewModal({ listingId, onClose }: { listingId: string; onClose: () => void }) {
  const { profile } = useAuth();
  const [device, setDevice] = useState<'desktop' | 'phone'>(() => (window.innerWidth < 720 ? 'phone' : 'desktop'));
  const shop = profile?.profile_slug ? `/${encodeURIComponent(profile.profile_slug)}` : `/baker/index.html?id=${profile?.id ?? ''}`;
  const url = `${shop}${shop.includes('?') ? '&' : '?'}preview_item=${listingId}`;

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose(); };
    document.addEventListener('keydown', onKey);
    const prev = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.removeEventListener('keydown', onKey); document.body.style.overflow = prev; };
  }, [onClose]);

  return (
    <div className="lp-overlay" role="dialog" aria-modal="true" aria-label="Preview this listing">
      <header className="lp-bar">
        <strong>Preview this listing</strong>
        <span className="muted small lp-hint">Exactly what a visitor to your storefront sees.</span>
        <div className="seg lp-seg">
          <button type="button" className={device === 'desktop' ? 'active' : ''} onClick={() => setDevice('desktop')}>Desktop</button>
          <button type="button" className={device === 'phone' ? 'active' : ''} onClick={() => setDevice('phone')}>Phone</button>
        </div>
        <a className="btn btn-ghost" href={url} target="_blank" rel="noreferrer">Open in new tab ↗</a>
        <button type="button" className="btn btn-primary" onClick={onClose}>Close</button>
      </header>
      <div className={`lp-stage ${device}`}>
        <iframe key={device} src={url} title="Storefront preview" className="lp-frame" />
      </div>
    </div>
  );
}
