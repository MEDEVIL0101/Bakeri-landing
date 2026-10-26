-- Run ONCE, on the day the app release with the v2 storefront builder ships.
-- NOT a migration on purpose: `supabase db push` must never run it early.
-- Apply with: supabase db query --linked --file supabase/launch/storefront_v2_launch.sql
--
-- 2026-10-25 (Harvey): no 30-day window — every shop is hot-swapped to v2
-- on release day. v2 needs no data conversion: next.html renders a shop
-- that never opened the v2 builder from its existing content. No
-- storefront_v2_deadline is set, so the storefront-v2-auto-switch cron
-- (20261022000001) has nothing to do.
--
-- 1. New shops start on v2.
-- 2. Every existing shop switches to v2 now.
-- 3. Accounts created on older app builds since the setup flow was built
--    are marked as set up, so the new release doesn't push them through
--    VendorSetupFlow (same fixed marker as 20260923000002).

ALTER TABLE public.profiles ALTER COLUMN storefront_version SET DEFAULT 'v2';

UPDATE public.profiles
SET storefront_version = 'v2',
    storefront_switched_at = now()
WHERE storefront_version = 'v1';

UPDATE public.profiles
SET vendor_setup_completed_at = '2026-09-23 00:00:00+00'
WHERE vendor_setup_completed_at IS NULL;
