-- Partial refunds (2026-11-28). A vendor can give a customer back part of
-- what they paid (e.g. they ordered something twice) without cancelling the
-- order. Each refund is one row here; the order itself keeps its status.
-- Rows are written only by the refund-order-partial edge function
-- (service role). The order's vendor can read them.

CREATE TABLE IF NOT EXISTS public.order_refunds (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id         uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  vendor_id        uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  amount_cents     integer NOT NULL CHECK (amount_cents > 0),
  reason           text,
  stripe_refund_ids text[] NOT NULL DEFAULT '{}',
  created_at       timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS order_refunds_order_id_idx ON public.order_refunds(order_id);

ALTER TABLE public.order_refunds ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS order_refunds_vendor_select ON public.order_refunds;
CREATE POLICY order_refunds_vendor_select ON public.order_refunds
  FOR SELECT TO authenticated
  USING (vendor_id = auth.uid());

REVOKE INSERT, UPDATE, DELETE ON public.order_refunds FROM anon, authenticated;
GRANT SELECT ON public.order_refunds TO authenticated;
