-- menu_items.tax_category: accept the "What is this?" categories the app
-- has sent since the Stripe Tax work (2026-10-01), as well as the legacy
-- names. The CHECK only allowed the three legacy values, so every listing
-- an app built since then pushed with a new value ('sweet_single_serving',
-- 'general_merchandise', 'cookies', …) failed — and SyncService upserts all
-- listings in one batch, so one such row blocked EVERY listing change from
-- that phone (seen 2026-10-25: Sugarland's digital downloads never reached
-- the server). Loosening only: every existing row already satisfies it.
--
-- 20261001000001_stripe_tax.sql (not yet applied) renames
-- 'sweetened_single_serving' → 'sweet_single_serving'; both stay valid here
-- so it can run before or after this.

ALTER TABLE public.menu_items DROP CONSTRAINT IF EXISTS menu_items_tax_category_check;
ALTER TABLE public.menu_items ADD CONSTRAINT menu_items_tax_category_check CHECK (tax_category = ANY (ARRAY[
  -- legacy
  'sweetened_single_serving',
  -- current (Services/TaxCalculator.swift TaxCategory, _shared/tax.ts)
  'sweet_single_serving', 'cookies', 'plain_bread', 'specialty_bread', 'whole_item',
  'candy', 'prepared_food', 'general_merchandise'
]::text[]));
