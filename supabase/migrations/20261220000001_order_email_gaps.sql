-- Harvey 2026-12-20.
-- 1. "Out for delivery" emails the customer.
-- 2. Club members get a receipt when their membership renews.
-- 3. The storefront's "Made with Bakeri" link carries the vendor's code.

-- ── 1. Out for delivery ─────────────────────────────────────────────────────
-- Its own trigger rather than another branch in trg_fn_marketplace_order_notify.
-- Not from 'completed': undo_order_completion puts a delivery back to
-- out_for_delivery, and the customer already had this email.
CREATE OR REPLACE FUNCTION public.trg_fn_guest_out_for_delivery_email()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    BEGIN
        PERFORM public.call_guest_order_webhook('send-guest-order-out-for-delivery-email', NEW.id);
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING 'out-for-delivery email failed for order %: %', NEW.id, SQLERRM;
    END;
    RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.trg_fn_guest_out_for_delivery_email() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_guest_out_for_delivery_email ON public.orders;
CREATE TRIGGER trg_guest_out_for_delivery_email
    AFTER UPDATE OF marketplace_status ON public.orders
    FOR EACH ROW
    WHEN (NEW.marketplace_status = 'out_for_delivery'
          AND OLD.marketplace_status IN ('pending', 'confirmed', 'ready_for_pickup')
          AND NEW.order_source = 'marketplace'
          AND NEW.buyer_profile_id IS NULL
          AND NEW.lead_channel = 'website')
    EXECUTE FUNCTION public.trg_fn_guest_out_for_delivery_email();

-- ── 2. Club renewals ────────────────────────────────────────────────────────
-- When to next ask Stripe about this membership. Separate from paid_through,
-- which course-player moves on by itself when a member visits.
ALTER TABLE public.course_enrollments ADD COLUMN IF NOT EXISTS renewal_check_after TIMESTAMPTZ;
UPDATE public.course_enrollments SET renewal_check_after = paid_through
 WHERE stripe_subscription_id IS NOT NULL AND renewal_check_after IS NULL;
CREATE INDEX IF NOT EXISTS course_enrollments_renewal_check
    ON public.course_enrollments (renewal_check_after) WHERE stripe_subscription_id IS NOT NULL;

SELECT cron.schedule('club-renewal-emails', '30 14 * * *', $cron$
    select net.http_post(
        url := 'https://aqhebjxaynvtvurwedrl.supabase.co/functions/v1/club-renewal-emails',
        headers := jsonb_build_object(
            'Content-Type', 'application/json',
            'x-webhook-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'bakeri_webhook_secret' limit 1)
        ),
        body := '{}'::jsonb
    );
$cron$);

-- ── 3. Footer link code ─────────────────────────────────────────────────────
-- Like storefront_referral_code, without needing the referral card: the code
-- only goes in the link, it isn't shown on the page.
CREATE OR REPLACE FUNCTION public.storefront_footer_code(p_profile_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_code     TEXT;
    v_disabled TIMESTAMPTZ;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_profile_id AND profile_slug IS NOT NULL)
       OR NOT public.referrer_has_active_plan(p_profile_id) THEN
        RETURN NULL;
    END IF;
    SELECT code, disabled_at INTO v_code, v_disabled
      FROM public.referral_codes WHERE user_id = p_profile_id;
    IF FOUND THEN
        RETURN CASE WHEN v_disabled IS NULL THEN v_code END;
    END IF;
    RETURN public.make_referral_code(p_profile_id);
END;
$$;
REVOKE ALL ON FUNCTION public.storefront_footer_code(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.storefront_footer_code(UUID) TO anon, authenticated, service_role;
