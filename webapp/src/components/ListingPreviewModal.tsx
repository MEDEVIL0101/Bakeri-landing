import { useEffect, useRef } from 'react';
import { useAuth } from '../auth/AuthProvider';

/**
 * "Preview this listing" (2026-12-21): the listing pops up right over the
 * current screen exactly as it does when a visitor taps it on the storefront —
 * nothing else. It is the real storefront listing view (baker/index.html
 * ?preview_item=, owner-only via get_listing_preview, works before it's live)
 * in a transparent full-screen layer; that page shows only the listing sheet
 * and its dimmed backdrop. Its ✕, a backdrop click or Esc closes the preview.
 * Checkout and visit counting are off.
 */
export function ListingPreviewModal({ listingId, onClose }: { listingId: string; onClose: () => void }) {
  const { profile } = useAuth();
  const frame = useRef<HTMLIFrameElement>(null);
  const shop = profile?.profile_slug ? `/${encodeURIComponent(profile.profile_slug)}` : `/baker/index.html?id=${profile?.id ?? ''}`;
  const url = `${shop}${shop.includes('?') ? '&' : '?'}preview_item=${listingId}`;

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose(); };
    const onMsg = (e: MessageEvent) => {
      if (e.origin === window.location.origin && e.data?.type === 'bakeri-listing-preview-close') onClose();
    };
    document.addEventListener('keydown', onKey);
    window.addEventListener('message', onMsg);
    const prev = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.removeEventListener('keydown', onKey); window.removeEventListener('message', onMsg); document.body.style.overflow = prev; };
  }, [onClose]);

  return (
    <iframe
      ref={frame}
      src={url}
      title="Listing preview"
      className="lp-layer"
      onLoad={() => frame.current?.focus()}
    />
  );
}
