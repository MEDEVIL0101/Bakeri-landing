import { useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { Button, ErrorBanner, Modal, Spinner } from './ui';
import { PreviewFrame } from '../pages/storefront/PreviewFrame';
import { supabase } from '../lib/supabase';

/**
 * "Preview listing" (2026-12-21): the listing's product page exactly as
 * shoppers will see it on the storefront — the real storefront page in
 * preview mode, fed by get_listing_preview (owner-only, works before the
 * listing is live). Checkout is switched off inside the preview.
 */
export function ListingPreviewModal({ listingId, live, onClose }: { listingId: string; live: boolean; onClose: () => void }) {
  const [res, setRes] = useState<any>(undefined);
  const [error, setError] = useState<string | null>(null);
  // Fresh copy of the storefront page each time (the site lets browsers cache it).
  const [src] = useState(() => `/baker/next.html?preview=1&v=${Date.now()}`);

  useEffect(() => {
    supabase.rpc('get_listing_preview', { p_menu_item_id: listingId }).then(({ data, error }) => {
      if (error || !data?.listing) setError('Couldn’t load the preview. Try again in a moment.');
      else setRes(data);
    });
  }, [listingId]);

  const payload = useMemo(() => res && ({
    profile: res.profile,
    listings: [{ ...res.listing, __preview_outline: res.outline ?? [] }],
    faqs: [],
    links: [],
    open_listing_id: res.listing.id,
  }), [res]);

  return (
    <Modal
      title="Preview listing"
      onClose={onClose}
      footer={
        <>
          <span className="muted small grow">{live ? 'This listing is live on your storefront.' : 'Not live yet — only you can see this.'}</span>
          <Link to={`/menu/${listingId}`} className="btn btn-secondary">Edit listing</Link>
          <Button onClick={onClose}>Done</Button>
        </>
      }
    >
      {error ? <ErrorBanner message={error} /> : !payload ? <Spinner label="Loading preview…" /> : (
        <PreviewFrame src={src} payload={payload} device="phone" onSelect={() => {}} />
      )}
    </Modal>
  );
}
