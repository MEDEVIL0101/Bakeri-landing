-- Vendor's private notes on a storefront order (the "Your Notes" card in the
-- app's order sheet). Manual orders keep the vendor's notes in orders.notes,
-- but on a storefront order that column is the CUSTOMER's note, and a buyer
-- with an account can read their whole order row
-- (marketplace_buyer_read_own_orders). So the vendor's notes live here,
-- readable and writable only by the vendor who owns the order.

CREATE TABLE IF NOT EXISTS public.order_vendor_notes (
    order_id   UUID PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
    user_id    UUID NOT NULL DEFAULT auth.uid(),
    notes      TEXT NOT NULL DEFAULT '',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.order_vendor_notes ENABLE ROW LEVEL SECURITY;

CREATE POLICY order_vendor_notes_owner ON public.order_vendor_notes
    FOR ALL
    USING (
        user_id = auth.uid()
        AND EXISTS (SELECT 1 FROM public.orders o WHERE o.id = order_id AND o.user_id = auth.uid())
    )
    WITH CHECK (
        user_id = auth.uid()
        AND EXISTS (SELECT 1 FROM public.orders o WHERE o.id = order_id AND o.user_id = auth.uid())
    );

REVOKE ALL ON public.order_vendor_notes FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.order_vendor_notes TO authenticated;
