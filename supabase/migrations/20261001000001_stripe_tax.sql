-- Stripe Tax (2026-10-01)
--
-- Sales tax is now calculated by Stripe Tax on each vendor's own connected
-- account, from the registrations the vendor sets up in their Stripe
-- dashboard (see supabase/functions/_shared/tax.ts). Bakeri no longer keeps
-- its own rate table or a manual GST/HST switch.

-- 1. profiles.is_gst_registered is kept (the storefront RPC already returns
--    it) but now means "this vendor collects sales tax" — true exactly when
--    their Stripe Tax settings are active. Synced automatically by
--    get-tax-status (app), create-payment-intent (checkout) and
--    stripe-connect-webhook (tax.settings.updated). The storefront only
--    mentions tax when it's true; vendors who don't collect tax stay silent.
--    Reset everyone: the old manual switch doesn't mean Stripe Tax is set up.
UPDATE profiles SET is_gst_registered = false WHERE is_gst_registered;

COMMENT ON COLUMN profiles.is_gst_registered IS
  'True when the vendor collects sales tax (their Stripe Tax settings are active). Synced from Stripe; not user-editable.';
COMMENT ON COLUMN profiles.gst_hst_number IS
  'Unused since Stripe Tax (2026-10-01) — registrations live in the vendor''s Stripe account.';

-- 2. Listing "What is this?" categories, mapped to Stripe product tax codes
--    in _shared/tax.ts. Rename the one legacy value; the others carry over.
UPDATE menu_items SET tax_category = 'sweet_single_serving'
  WHERE tax_category = 'sweetened_single_serving';

-- Shipped products default to general merchandise (they were defaulted to
-- the single-serving bakery category before, which never applied to them).
UPDATE menu_items SET tax_category = 'general_merchandise'
  WHERE listing_kind = 'physical' AND tax_category = 'sweet_single_serving';

ALTER TABLE menu_items ALTER COLUMN tax_category SET DEFAULT 'sweet_single_serving';
