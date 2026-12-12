-- iOS "Record a deposit" on a quote (MarketplaceOrderSheet.recordQuoteDeposit)
-- sets payment_status = 'deposit_paid' alongside deposit_paid_at. The guard
-- rejected it, so vendors couldn't record a deposit taken outside Bakeri.
-- Allow exactly that transition: a deposit recorded by hand (no Stripe
-- deposit charge) moving payment_status from empty to 'deposit_paid'.
-- RLS already limits the update to the order's own vendor.
CREATE OR REPLACE FUNCTION public.orders_guard_sensitive_columns()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
BEGIN
  IF current_user IN ('postgres', 'service_role') THEN
    RETURN NEW;
  END IF;

  IF NEW.payment_status IS DISTINCT FROM OLD.payment_status
     AND NOT (
       COALESCE(OLD.payment_status, '') IN ('', 'pending')
       AND NEW.payment_status = 'deposit_paid'
       AND NEW.deposit_paid_at IS NOT NULL
       AND NEW.deposit_payment_intent_id IS NULL
       AND OLD.payment_intent_id IS NULL
     )
  THEN
    RAISE EXCEPTION
      'Clients cannot modify protected order fields (payment_status, buyer_profile_id, payment_intent_id, order_source). Use the appropriate RPC or edge function.';
  END IF;

  IF NEW.buyer_profile_id  IS DISTINCT FROM OLD.buyer_profile_id
     OR NEW.payment_intent_id IS DISTINCT FROM OLD.payment_intent_id
     OR NEW.order_source      IS DISTINCT FROM OLD.order_source
  THEN
    RAISE EXCEPTION
      'Clients cannot modify protected order fields (payment_status, buyer_profile_id, payment_intent_id, order_source). Use the appropriate RPC or edge function.';
  END IF;

  RETURN NEW;
END;
$function$;
