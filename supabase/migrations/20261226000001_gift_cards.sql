-- Gift cards & store credit (2026-12-26).
--
-- One object for both: a code with a balance, held by one shop.
--   source 'issued'    — the vendor sends credit (a giveaway prize, an apology);
--                        nothing is charged. May carry an expiry date.
--   source 'purchased' — a shopper bought it (the Gift card listing, phase 2).
--                        Never expires.
--
-- Spending at checkout is two-step so the same balance can't be spent twice
-- at once:
--   create-payment-intent → gift_card_place_hold   (reserves the amount for 1h)
--   finalize-*            → gift_card_claim_hold   (locks it for this finalize)
--                         → gift_card_commit_hold  (deducts it, ties it to the order)
--                         or gift_card_release_hold on any failure.
-- Refunds/cancellations put the gift card share back (gift_card_restore).
--
-- Every balance change is a gift_card_transactions row. All writes go through
-- the SECURITY DEFINER functions below (service role / edge functions); the
-- vendor can read their own cards, holds and history.

CREATE TABLE IF NOT EXISTS public.gift_cards (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id           uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  code              text NOT NULL,
  code_norm         text GENERATED ALWAYS AS (upper(regexp_replace(code, '[^A-Za-z0-9]', '', 'g'))) STORED,
  source            text NOT NULL CHECK (source IN ('issued', 'purchased')),
  initial_cents     integer NOT NULL CHECK (initial_cents > 0),
  balance_cents     integer NOT NULL CHECK (balance_cents >= 0),
  currency          text NOT NULL DEFAULT 'cad',
  recipient_name    text,
  recipient_email   text,
  message           text,
  purchaser_name    text,
  purchaser_email   text,
  purchase_order_id uuid REFERENCES public.orders(id) ON DELETE SET NULL,
  expires_at        timestamptz,
  voided_at         timestamptz,
  last_emailed_at   timestamptz,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT gift_cards_purchased_never_expire CHECK (source = 'issued' OR expires_at IS NULL)
);
CREATE UNIQUE INDEX IF NOT EXISTS gift_cards_user_code_uidx ON public.gift_cards(user_id, code_norm);
CREATE INDEX IF NOT EXISTS gift_cards_user_created_idx ON public.gift_cards(user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.gift_card_holds (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  gift_card_id      uuid NOT NULL REFERENCES public.gift_cards(id) ON DELETE CASCADE,
  user_id           uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  amount_cents      integer NOT NULL CHECK (amount_cents > 0),
  -- What the checkout was priced at, so finalize can refuse a different cart.
  items_cents       integer NOT NULL,
  shipping_cents    integer NOT NULL DEFAULT 0,
  items             jsonb NOT NULL DEFAULT '[]',
  -- The PaymentIntent metadata the checkout would carry (promo, shipping…);
  -- stands in for it when the gift card covers the whole order.
  metadata          jsonb NOT NULL DEFAULT '{}',
  payment_intent_id text,
  status            text NOT NULL DEFAULT 'held' CHECK (status IN ('held', 'claimed', 'committed', 'released')),
  order_id          uuid REFERENCES public.orders(id) ON DELETE SET NULL,
  expires_at        timestamptz NOT NULL,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS gift_card_holds_card_idx ON public.gift_card_holds(gift_card_id) WHERE status IN ('held', 'claimed');

CREATE TABLE IF NOT EXISTS public.gift_card_transactions (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  gift_card_id   uuid NOT NULL REFERENCES public.gift_cards(id) ON DELETE CASCADE,
  user_id        uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  kind           text NOT NULL CHECK (kind IN ('issue', 'purchase', 'redeem', 'refund', 'void')),
  -- Signed: + adds to the balance, − takes from it.
  amount_cents   integer NOT NULL,
  balance_after  integer NOT NULL,
  order_id       uuid REFERENCES public.orders(id) ON DELETE SET NULL,
  hold_id        uuid REFERENCES public.gift_card_holds(id) ON DELETE SET NULL,
  note           text,
  created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS gift_card_tx_card_idx ON public.gift_card_transactions(gift_card_id, created_at);
CREATE INDEX IF NOT EXISTS gift_card_tx_order_idx ON public.gift_card_transactions(order_id) WHERE order_id IS NOT NULL;

-- What part of an order a gift card paid, and which card.
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS gift_card_id uuid REFERENCES public.gift_cards(id) ON DELETE SET NULL;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS gift_card_cents integer NOT NULL DEFAULT 0;
-- A partial refund's share that went back onto the gift card (the rest went to the bank card).
ALTER TABLE public.order_refunds ADD COLUMN IF NOT EXISTS gift_card_cents integer NOT NULL DEFAULT 0;

ALTER TABLE public.gift_cards ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gift_card_holds ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gift_card_transactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS gift_cards_vendor_select ON public.gift_cards;
CREATE POLICY gift_cards_vendor_select ON public.gift_cards FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS gift_card_tx_vendor_select ON public.gift_card_transactions;
CREATE POLICY gift_card_tx_vendor_select ON public.gift_card_transactions FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS gift_card_holds_vendor_select ON public.gift_card_holds;
CREATE POLICY gift_card_holds_vendor_select ON public.gift_card_holds FOR SELECT TO authenticated USING (user_id = auth.uid());

REVOKE ALL ON public.gift_cards, public.gift_card_holds, public.gift_card_transactions FROM anon;
REVOKE INSERT, UPDATE, DELETE ON public.gift_cards, public.gift_card_holds, public.gift_card_transactions FROM authenticated;
GRANT SELECT ON public.gift_cards, public.gift_card_holds, public.gift_card_transactions TO authenticated;

-- ── Helpers ──────────────────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION public.gift_card_norm(p_code text)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'))
$$;

-- Balance not tied up in another checkout right now.
CREATE OR REPLACE FUNCTION public.gift_card_available(p_card uuid, p_except_hold uuid DEFAULT NULL)
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT greatest(0, c.balance_cents - coalesce((
    SELECT sum(h.amount_cents) FROM gift_card_holds h
    WHERE h.gift_card_id = c.id
      AND (p_except_hold IS NULL OR h.id <> p_except_hold)
      AND (h.status = 'claimed' OR (h.status = 'held' AND h.expires_at > now()))
  ), 0))::integer
  FROM gift_cards c WHERE c.id = p_card
$$;

-- ── Issue ────────────────────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION public.gift_card_issue(
  p_user uuid, p_cents integer, p_source text, p_currency text,
  p_recipient_name text, p_recipient_email text, p_message text,
  p_expires_at timestamptz DEFAULT NULL,
  p_purchaser_name text DEFAULT NULL, p_purchaser_email text DEFAULT NULL, p_purchase_order uuid DEFAULT NULL
) RETURNS public.gift_cards LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';  -- no 0/O/1/I
  raw text; card gift_cards; tries int := 0;
BEGIN
  IF p_cents IS NULL OR p_cents < 100 OR p_cents > 200000 THEN
    RAISE EXCEPTION 'Gift cards can be $1 to $2,000.';
  END IF;
  IF p_source NOT IN ('issued', 'purchased') THEN RAISE EXCEPTION 'bad source'; END IF;
  LOOP
    raw := '';
    FOR i IN 1..12 LOOP
      raw := raw || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
    END LOOP;
    BEGIN
      INSERT INTO gift_cards (user_id, code, source, initial_cents, balance_cents, currency,
        recipient_name, recipient_email, message, expires_at, purchaser_name, purchaser_email, purchase_order_id)
      VALUES (p_user, substr(raw, 1, 4) || '-' || substr(raw, 5, 4) || '-' || substr(raw, 9, 4), p_source, p_cents, p_cents,
        lower(coalesce(nullif(p_currency, ''), 'cad')),
        nullif(trim(p_recipient_name), ''), nullif(lower(trim(p_recipient_email)), ''), nullif(trim(p_message), ''),
        CASE WHEN p_source = 'issued' THEN p_expires_at END,
        nullif(trim(p_purchaser_name), ''), nullif(lower(trim(p_purchaser_email)), ''), p_purchase_order)
      RETURNING * INTO card;
      EXIT;
    EXCEPTION WHEN unique_violation THEN
      tries := tries + 1;
      IF tries > 8 THEN RAISE; END IF;
    END;
  END LOOP;
  INSERT INTO gift_card_transactions (gift_card_id, user_id, kind, amount_cents, balance_after, order_id, note)
  VALUES (card.id, p_user, CASE WHEN p_source = 'issued' THEN 'issue' ELSE 'purchase' END, p_cents, p_cents, p_purchase_order, NULL);
  RETURN card;
END $$;

-- ── Look up (storefront "check balance" / applying a code) ───────────────

CREATE OR REPLACE FUNCTION public.gift_card_lookup(p_user uuid, p_code text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE c gift_cards;
BEGIN
  IF length(gift_card_norm(p_code)) <> 12 THEN RETURN jsonb_build_object('status', 'not_found'); END IF;
  SELECT * INTO c FROM gift_cards WHERE user_id = p_user AND code_norm = gift_card_norm(p_code);
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'not_found'); END IF;
  IF c.voided_at IS NOT NULL THEN RETURN jsonb_build_object('status', 'void'); END IF;
  IF c.expires_at IS NOT NULL AND c.expires_at <= now() THEN RETURN jsonb_build_object('status', 'expired'); END IF;
  RETURN jsonb_build_object(
    'status', CASE WHEN c.balance_cents > 0 THEN 'ok' ELSE 'empty' END,
    'code', c.code, 'balance_cents', c.balance_cents,
    'available_cents', gift_card_available(c.id), 'currency', c.currency, 'expires_at', c.expires_at);
END $$;

-- ── Hold at checkout ─────────────────────────────────────────────────────
-- Applies as much of the card as it can to p_total_cents. If that would
-- leave a card payment below Stripe's minimum (p_min_card_cents), the card
-- takes a little less so the rest can still be paid by card.
CREATE OR REPLACE FUNCTION public.gift_card_place_hold(
  p_user uuid, p_code text, p_total_cents integer, p_items_cents integer, p_shipping_cents integer,
  p_items jsonb, p_metadata jsonb, p_min_card_cents integer DEFAULT 50
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE c gift_cards; avail int; amt int; rest int; h uuid;
BEGIN
  SELECT * INTO c FROM gift_cards WHERE user_id = p_user AND code_norm = gift_card_norm(p_code) FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'not_found'); END IF;
  IF c.voided_at IS NOT NULL THEN RETURN jsonb_build_object('status', 'void'); END IF;
  IF c.expires_at IS NOT NULL AND c.expires_at <= now() THEN RETURN jsonb_build_object('status', 'expired'); END IF;
  avail := gift_card_available(c.id);
  IF avail <= 0 THEN RETURN jsonb_build_object('status', CASE WHEN c.balance_cents > 0 THEN 'in_use' ELSE 'empty' END); END IF;
  amt := least(avail, p_total_cents);
  rest := p_total_cents - amt;
  IF rest > 0 AND rest < p_min_card_cents THEN amt := p_total_cents - p_min_card_cents; END IF;
  IF amt <= 0 THEN RETURN jsonb_build_object('status', 'too_small'); END IF;
  INSERT INTO gift_card_holds (gift_card_id, user_id, amount_cents, items_cents, shipping_cents, items, metadata, expires_at)
  VALUES (c.id, p_user, amt, p_items_cents, coalesce(p_shipping_cents, 0), coalesce(p_items, '[]'), coalesce(p_metadata, '{}'), now() + interval '1 hour')
  RETURNING id INTO h;
  RETURN jsonb_build_object('status', 'ok', 'hold_id', h, 'gift_card_id', c.id, 'code', c.code,
    'amount_cents', amt, 'balance_cents', c.balance_cents, 'source', c.source);
END $$;

CREATE OR REPLACE FUNCTION public.gift_card_set_hold_intent(p_hold uuid, p_payment_intent text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  UPDATE gift_card_holds SET payment_intent_id = p_payment_intent, updated_at = now()
  WHERE id = p_hold AND status = 'held' AND payment_intent_id IS NULL
$$;

-- Locks a hold for one finalize call. p_payment_intent must match the hold's
-- (NULL for an order the card covers in full). A hold that timed out is still
-- honoured if the balance is free — the shopper may simply have been slow.
CREATE OR REPLACE FUNCTION public.gift_card_claim_hold(p_hold uuid, p_user uuid, p_payment_intent text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE h gift_card_holds; c gift_cards;
BEGIN
  SELECT * INTO h FROM gift_card_holds WHERE id = p_hold FOR UPDATE;
  IF NOT FOUND OR h.user_id <> p_user THEN RETURN jsonb_build_object('status', 'not_found'); END IF;
  IF h.payment_intent_id IS DISTINCT FROM nullif(p_payment_intent, '') THEN RETURN jsonb_build_object('status', 'mismatch'); END IF;
  IF h.status <> 'held' THEN RETURN jsonb_build_object('status', h.status); END IF;
  SELECT * INTO c FROM gift_cards WHERE id = h.gift_card_id FOR UPDATE;
  IF c.voided_at IS NOT NULL THEN RETURN jsonb_build_object('status', 'void'); END IF;
  IF h.expires_at <= now() AND gift_card_available(c.id, h.id) < h.amount_cents THEN
    UPDATE gift_card_holds SET status = 'released', updated_at = now() WHERE id = h.id;
    RETURN jsonb_build_object('status', 'insufficient');
  END IF;
  UPDATE gift_card_holds SET status = 'claimed', updated_at = now() WHERE id = h.id;
  RETURN jsonb_build_object('status', 'ok', 'hold_id', h.id, 'gift_card_id', h.gift_card_id, 'code', c.code, 'source', c.source,
    'amount_cents', h.amount_cents, 'items_cents', h.items_cents, 'shipping_cents', h.shipping_cents,
    'items', h.items, 'metadata', h.metadata);
END $$;

CREATE OR REPLACE FUNCTION public.gift_card_commit_hold(p_hold uuid, p_order uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE h gift_card_holds; nb int;
BEGIN
  SELECT * INTO h FROM gift_card_holds WHERE id = p_hold FOR UPDATE;
  IF NOT FOUND OR h.status <> 'claimed' THEN RAISE EXCEPTION 'gift card hold not claimed'; END IF;
  UPDATE gift_cards SET balance_cents = balance_cents - h.amount_cents, updated_at = now()
  WHERE id = h.gift_card_id RETURNING balance_cents INTO nb;   -- CHECK (>= 0) refuses an overdraw
  UPDATE gift_card_holds SET status = 'committed', order_id = p_order, updated_at = now() WHERE id = h.id;
  INSERT INTO gift_card_transactions (gift_card_id, user_id, kind, amount_cents, balance_after, order_id, hold_id)
  VALUES (h.gift_card_id, h.user_id, 'redeem', -h.amount_cents, nb, p_order, h.id);
  RETURN nb;
END $$;

CREATE OR REPLACE FUNCTION public.gift_card_release_hold(p_hold uuid)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  UPDATE gift_card_holds SET status = 'released', updated_at = now()
  WHERE id = p_hold AND status IN ('held', 'claimed')
$$;

-- ── Refunds ──────────────────────────────────────────────────────────────
-- Puts up to p_cents of what an order took from its gift card back on the
-- card (NULL = all that's left). Returns what was put back.
CREATE OR REPLACE FUNCTION public.gift_card_restore(p_order uuid, p_cents integer DEFAULT NULL, p_note text DEFAULT NULL)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE o record; taken int; back int; amt int; nb int;
BEGIN
  SELECT id, gift_card_id, user_id INTO o FROM orders WHERE id = p_order;
  IF NOT FOUND OR o.gift_card_id IS NULL THEN RETURN 0; END IF;
  PERFORM 1 FROM gift_cards WHERE id = o.gift_card_id FOR UPDATE;
  SELECT coalesce(-sum(amount_cents) FILTER (WHERE kind = 'redeem'), 0),
         coalesce(sum(amount_cents) FILTER (WHERE kind = 'refund'), 0)
    INTO taken, back
  FROM gift_card_transactions WHERE gift_card_id = o.gift_card_id AND order_id = p_order;
  amt := greatest(0, taken - back);
  IF p_cents IS NOT NULL THEN amt := least(amt, greatest(0, p_cents)); END IF;
  IF amt = 0 THEN RETURN 0; END IF;
  UPDATE gift_cards SET balance_cents = balance_cents + amt, updated_at = now()
  WHERE id = o.gift_card_id RETURNING balance_cents INTO nb;
  INSERT INTO gift_card_transactions (gift_card_id, user_id, kind, amount_cents, balance_after, order_id, note)
  VALUES (o.gift_card_id, o.user_id, 'refund', amt, nb, p_order, p_note);
  RETURN amt;
END $$;

-- What's still on an order's gift card share (for refund screens).
CREATE OR REPLACE FUNCTION public.gift_card_order_refundable(p_order uuid)
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT greatest(0, coalesce(-sum(t.amount_cents) FILTER (WHERE t.kind = 'redeem'), 0)
                   - coalesce(sum(t.amount_cents) FILTER (WHERE t.kind = 'refund'), 0))::integer
  FROM gift_card_transactions t JOIN orders o ON o.id = p_order AND o.gift_card_id = t.gift_card_id
  WHERE t.order_id = p_order
$$;

-- ── Vendor actions (signed in) ──────────────────────────────────────────

CREATE OR REPLACE FUNCTION public.gift_card_void(p_card uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE c gift_cards;
BEGIN
  SELECT * INTO c FROM gift_cards WHERE id = p_card AND user_id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Gift card not found.'; END IF;
  IF c.voided_at IS NOT NULL THEN RETURN; END IF;
  UPDATE gift_cards SET voided_at = now(), updated_at = now() WHERE id = c.id;
  UPDATE gift_card_holds SET status = 'released', updated_at = now() WHERE gift_card_id = c.id AND status = 'held';
  INSERT INTO gift_card_transactions (gift_card_id, user_id, kind, amount_cents, balance_after, note)
  VALUES (c.id, c.user_id, 'void', 0, c.balance_cents, 'Cancelled by the shop');
END $$;

REVOKE ALL ON FUNCTION public.gift_card_available(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_card_issue(uuid, integer, text, text, text, text, text, timestamptz, text, text, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_card_place_hold(uuid, text, integer, integer, integer, jsonb, jsonb, integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_card_set_hold_intent(uuid, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_card_claim_hold(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_card_commit_hold(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_card_release_hold(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_card_restore(uuid, integer, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_card_order_refundable(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_card_void(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gift_card_void(uuid) TO authenticated;
-- Applying a code on a storefront: anyone may check a code against one shop.
REVOKE ALL ON FUNCTION public.gift_card_lookup(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.gift_card_lookup(uuid, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gift_card_available(uuid, uuid), public.gift_card_issue(uuid, integer, text, text, text, text, text, timestamptz, text, text, uuid),
  public.gift_card_place_hold(uuid, text, integer, integer, integer, jsonb, jsonb, integer), public.gift_card_set_hold_intent(uuid, text),
  public.gift_card_claim_hold(uuid, uuid, text), public.gift_card_commit_hold(uuid, uuid), public.gift_card_release_hold(uuid),
  public.gift_card_restore(uuid, integer, text), public.gift_card_order_refundable(uuid) TO service_role;
