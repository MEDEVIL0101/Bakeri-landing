-- Gift cards vs store credit (2026-12-26, Harvey): a shop sending credit picks
-- which it is. Both work the same at checkout; they're named differently
-- everywhere (the email, the shop's list, checkout), and only store credit
-- can expire. Anything a shopper buys is a gift card and never expires.

ALTER TABLE public.gift_cards ADD COLUMN IF NOT EXISTS credit_type text NOT NULL DEFAULT 'gift_card';
ALTER TABLE public.gift_cards DROP CONSTRAINT IF EXISTS gift_cards_credit_type_check;
ALTER TABLE public.gift_cards ADD CONSTRAINT gift_cards_credit_type_check CHECK (credit_type IN ('gift_card', 'store_credit'));
ALTER TABLE public.gift_cards DROP CONSTRAINT IF EXISTS gift_cards_purchased_never_expire;
ALTER TABLE public.gift_cards DROP CONSTRAINT IF EXISTS gift_cards_only_store_credit_expires;
ALTER TABLE public.gift_cards ADD CONSTRAINT gift_cards_only_store_credit_expires
  CHECK (expires_at IS NULL OR (source = 'issued' AND credit_type = 'store_credit'));
ALTER TABLE public.gift_cards DROP CONSTRAINT IF EXISTS gift_cards_purchased_is_gift_card;
ALTER TABLE public.gift_cards ADD CONSTRAINT gift_cards_purchased_is_gift_card CHECK (source = 'issued' OR credit_type = 'gift_card');

DROP FUNCTION IF EXISTS public.gift_card_issue(uuid, integer, text, text, text, text, text, timestamptz, text, text, uuid);
CREATE OR REPLACE FUNCTION public.gift_card_issue(
  p_user uuid, p_cents integer, p_source text, p_currency text,
  p_recipient_name text, p_recipient_email text, p_message text,
  p_expires_at timestamptz DEFAULT NULL,
  p_purchaser_name text DEFAULT NULL, p_purchaser_email text DEFAULT NULL, p_purchase_order uuid DEFAULT NULL,
  p_credit_type text DEFAULT 'gift_card'
) RETURNS public.gift_cards LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';  -- no 0/O/1/I
  raw text; card gift_cards; tries int := 0;
BEGIN
  IF p_cents IS NULL OR p_cents < 100 OR p_cents > 200000 THEN
    RAISE EXCEPTION 'Gift cards can be $1 to $2,000.';
  END IF;
  IF p_source NOT IN ('issued', 'purchased') THEN RAISE EXCEPTION 'bad source'; END IF;
  IF p_credit_type NOT IN ('gift_card', 'store_credit') OR (p_source = 'purchased' AND p_credit_type <> 'gift_card') THEN RAISE EXCEPTION 'bad credit type'; END IF;
  LOOP
    raw := '';
    FOR i IN 1..12 LOOP
      raw := raw || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
    END LOOP;
    BEGIN
      INSERT INTO gift_cards (user_id, code, source, initial_cents, balance_cents, currency,
        recipient_name, recipient_email, message, expires_at, purchaser_name, purchaser_email, purchase_order_id, credit_type)
      VALUES (p_user, substr(raw, 1, 4) || '-' || substr(raw, 5, 4) || '-' || substr(raw, 9, 4), p_source, p_cents, p_cents,
        lower(coalesce(nullif(p_currency, ''), 'cad')),
        nullif(trim(p_recipient_name), ''), nullif(lower(trim(p_recipient_email)), ''), nullif(trim(p_message), ''),
        CASE WHEN p_source = 'issued' AND p_credit_type = 'store_credit' THEN p_expires_at END,
        nullif(trim(p_purchaser_name), ''), nullif(lower(trim(p_purchaser_email)), ''), p_purchase_order, p_credit_type)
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
REVOKE ALL ON FUNCTION public.gift_card_issue(uuid, integer, text, text, text, text, text, timestamptz, text, text, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gift_card_issue(uuid, integer, text, text, text, text, text, timestamptz, text, text, uuid, text) TO service_role;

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
    'code', c.code, 'credit_type', c.credit_type, 'balance_cents', c.balance_cents,
    'available_cents', gift_card_available(c.id), 'currency', c.currency, 'expires_at', c.expires_at);
END $$;
