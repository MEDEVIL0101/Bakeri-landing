-- Gift cards on mixed checkouts (2026-12-26): one payment can record two
-- orders (a download order and a shipped order — finalize-guest-digital-
-- physical-order). The gift card share is split between them so a refund of
-- either one puts back just its own part (gift_card_restore works per order).
-- p_parts: [{ "order": "<uuid>", "cents": 123 }, …] — must add up to the hold.
CREATE OR REPLACE FUNCTION public.gift_card_commit_hold_parts(p_hold uuid, p_parts jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE h gift_card_holds; nb int; part jsonb; total int := 0; first_order uuid;
BEGIN
  SELECT * INTO h FROM gift_card_holds WHERE id = p_hold FOR UPDATE;
  IF NOT FOUND OR h.status <> 'claimed' THEN RAISE EXCEPTION 'gift card hold not claimed'; END IF;
  SELECT coalesce(sum((x->>'cents')::int), 0) INTO total FROM jsonb_array_elements(p_parts) x WHERE (x->>'cents')::int > 0;
  IF total <> h.amount_cents THEN RAISE EXCEPTION 'gift card parts must add up to the hold'; END IF;
  SELECT balance_cents INTO nb FROM gift_cards WHERE id = h.gift_card_id FOR UPDATE;
  FOR part IN SELECT x FROM jsonb_array_elements(p_parts) x WHERE (x->>'cents')::int > 0 LOOP
    UPDATE gift_cards SET balance_cents = balance_cents - (part->>'cents')::int, updated_at = now()
    WHERE id = h.gift_card_id RETURNING balance_cents INTO nb;
    INSERT INTO gift_card_transactions (gift_card_id, user_id, kind, amount_cents, balance_after, order_id, hold_id)
    VALUES (h.gift_card_id, h.user_id, 'redeem', -(part->>'cents')::int, nb, (part->>'order')::uuid, h.id);
    first_order := coalesce(first_order, (part->>'order')::uuid);
  END LOOP;
  UPDATE gift_card_holds SET status = 'committed', order_id = first_order, updated_at = now() WHERE id = h.id;
  RETURN nb;
END $$;
REVOKE ALL ON FUNCTION public.gift_card_commit_hold_parts(uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gift_card_commit_hold_parts(uuid, jsonb) TO service_role;
