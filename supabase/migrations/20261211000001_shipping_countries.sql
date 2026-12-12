-- "Where you ship" — a shop can limit shipped (physical) orders to chosen
-- countries, each with an optional extra charge per order on top of the
-- listings' own shipping fees.
--
--   NULL                         → ships anywhere (unchanged behaviour)
--   [{"country":"US","extra_fee":0},
--    {"country":"CA","extra_fee":15}]  → only these ISO-3166 alpha-2 codes
--
-- Enforced server-side by create-payment-intent (_shared/shipping.ts); the
-- checkout pages read it through get_shop_shipping_countries to show only
-- the countries the shop ships to.

ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS shipping_countries JSONB;

ALTER TABLE public.profiles
    DROP CONSTRAINT IF EXISTS profiles_shipping_countries_check;
ALTER TABLE public.profiles
    ADD CONSTRAINT profiles_shipping_countries_check
    CHECK (shipping_countries IS NULL OR jsonb_typeof(shipping_countries) = 'array');

CREATE OR REPLACE FUNCTION public.get_shop_shipping_countries(p_user_id UUID)
RETURNS JSONB
LANGUAGE sql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
    SELECT shipping_countries FROM public.profiles WHERE id = p_user_id;
$$;

REVOKE ALL ON FUNCTION public.get_shop_shipping_countries(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_shop_shipping_countries(UUID) TO anon, authenticated;
