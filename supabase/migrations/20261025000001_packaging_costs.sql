-- Packaging costs — runs alongside ingredient_costs (dippedbyjuliannaa,
-- 2026-10-25: "how can I add my additional cost like packaging, cake
-- toppers...").
--
-- packaging_items: the vendor's own list (description, box/bag/custom, price).
-- order_packaging: packaging attached to one order. The name/kind/unit cost
-- are copied at attach time so changing a box's price later doesn't rewrite
-- the profit on orders that already went out.
--
-- Both are written by the iOS app's SyncService (upsert by id, soft delete
-- via deleted_at) exactly like ingredient_costs.

CREATE TABLE IF NOT EXISTS public.packaging_items (
    id          UUID PRIMARY KEY,
    user_id     UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    name        TEXT NOT NULL DEFAULT '',
    kind        TEXT NOT NULL DEFAULT 'box' CHECK (kind IN ('box', 'bag', 'custom')),
    custom_kind TEXT NOT NULL DEFAULT '',
    price       NUMERIC(10,2) NOT NULL DEFAULT 0 CHECK (price >= 0),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at  TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS packaging_items_user_updated_idx
    ON public.packaging_items (user_id, updated_at);

CREATE TABLE IF NOT EXISTS public.order_packaging (
    id                UUID PRIMARY KEY,
    user_id           UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    order_id          UUID NOT NULL,
    packaging_item_id UUID,
    name              TEXT NOT NULL DEFAULT '',
    kind_label        TEXT NOT NULL DEFAULT '',
    unit_cost         NUMERIC(10,2) NOT NULL DEFAULT 0 CHECK (unit_cost >= 0),
    quantity          INTEGER NOT NULL DEFAULT 1 CHECK (quantity > 0),
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at        TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS order_packaging_user_updated_idx
    ON public.order_packaging (user_id, updated_at);
CREATE INDEX IF NOT EXISTS order_packaging_order_idx
    ON public.order_packaging (order_id);

ALTER TABLE public.packaging_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_packaging ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS users_select_own_packaging_items ON public.packaging_items;
DROP POLICY IF EXISTS users_insert_own_packaging_items ON public.packaging_items;
DROP POLICY IF EXISTS users_update_own_packaging_items ON public.packaging_items;
DROP POLICY IF EXISTS users_delete_own_packaging_items ON public.packaging_items;
CREATE POLICY users_select_own_packaging_items ON public.packaging_items
    FOR SELECT USING (user_id = auth.uid());
CREATE POLICY users_insert_own_packaging_items ON public.packaging_items
    FOR INSERT WITH CHECK (user_id = auth.uid());
CREATE POLICY users_update_own_packaging_items ON public.packaging_items
    FOR UPDATE USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
CREATE POLICY users_delete_own_packaging_items ON public.packaging_items
    FOR DELETE USING (user_id = auth.uid());

DROP POLICY IF EXISTS users_select_own_order_packaging ON public.order_packaging;
DROP POLICY IF EXISTS users_insert_own_order_packaging ON public.order_packaging;
DROP POLICY IF EXISTS users_update_own_order_packaging ON public.order_packaging;
DROP POLICY IF EXISTS users_delete_own_order_packaging ON public.order_packaging;
CREATE POLICY users_select_own_order_packaging ON public.order_packaging
    FOR SELECT USING (user_id = auth.uid());
CREATE POLICY users_insert_own_order_packaging ON public.order_packaging
    FOR INSERT WITH CHECK (user_id = auth.uid());
CREATE POLICY users_update_own_order_packaging ON public.order_packaging
    FOR UPDATE USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
CREATE POLICY users_delete_own_order_packaging ON public.order_packaging
    FOR DELETE USING (user_id = auth.uid());
