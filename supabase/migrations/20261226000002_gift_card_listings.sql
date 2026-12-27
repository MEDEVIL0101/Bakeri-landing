-- Gift cards, phase 2 (2026-12-26): shops sell gift cards as a listing.
--
-- A gift card listing is a digital listing with is_gift_card = true (the way
-- a course is a digital listing with is_course) so older app builds still
-- read it. The shop sets the amounts shoppers can pick (each $10–$2,000) and
-- whether they may enter their own amount ($10–$2,000). Bought through the
-- gift-card-purchase edge function, which issues a 'purchased' gift card.
-- Promotions never discount a gift card. Refunding a purchase takes that
-- much back off the card (gift_card_purchase_refund).

ALTER TABLE public.menu_items ADD COLUMN IF NOT EXISTS is_gift_card boolean NOT NULL DEFAULT false;
ALTER TABLE public.menu_items ADD COLUMN IF NOT EXISTS gift_card_amounts numeric[] NOT NULL DEFAULT '{25,50,100}';
ALTER TABLE public.menu_items ADD COLUMN IF NOT EXISTS gift_card_allow_custom boolean NOT NULL DEFAULT true;
ALTER TABLE public.menu_items DROP CONSTRAINT IF EXISTS menu_items_gift_card_amounts_check;
ALTER TABLE public.menu_items ADD CONSTRAINT menu_items_gift_card_amounts_check CHECK (
  cardinality(gift_card_amounts) <= 8
  AND (cardinality(gift_card_amounts) = 0 OR (10 <= ALL (gift_card_amounts) AND 2000 >= ALL (gift_card_amounts)))
  AND (NOT is_gift_card OR cardinality(gift_card_amounts) > 0 OR gift_card_allow_custom)
);

ALTER TABLE public.gift_card_transactions DROP CONSTRAINT IF EXISTS gift_card_transactions_kind_check;
ALTER TABLE public.gift_card_transactions ADD CONSTRAINT gift_card_transactions_kind_check
  CHECK (kind IN ('issue', 'purchase', 'redeem', 'refund', 'void', 'purchase_refund'));

-- One purchase, one gift card.
CREATE UNIQUE INDEX IF NOT EXISTS gift_cards_purchase_order_uidx ON public.gift_cards(purchase_order_id) WHERE purchase_order_id IS NOT NULL;

-- The shopper got (part of) their money back for a gift card they bought:
-- take that much off the card (only what's still on it). NULL = all of it.
CREATE OR REPLACE FUNCTION public.gift_card_purchase_refund(p_order uuid, p_cents integer DEFAULT NULL)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE c gift_cards; amt int; nb int;
BEGIN
  SELECT * INTO c FROM gift_cards WHERE purchase_order_id = p_order FOR UPDATE;
  IF NOT FOUND THEN RETURN 0; END IF;
  amt := c.balance_cents;
  IF p_cents IS NOT NULL THEN amt := least(amt, greatest(0, p_cents)); END IF;
  IF amt = 0 THEN RETURN 0; END IF;
  UPDATE gift_cards SET balance_cents = balance_cents - amt, updated_at = now() WHERE id = c.id RETURNING balance_cents INTO nb;
  INSERT INTO gift_card_transactions (gift_card_id, user_id, kind, amount_cents, balance_after, order_id, note)
  VALUES (c.id, c.user_id, 'purchase_refund', -amt, nb, p_order, 'Purchase refunded');
  RETURN amt;
END $$;
REVOKE ALL ON FUNCTION public.gift_card_purchase_refund(uuid, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gift_card_purchase_refund(uuid, integer) TO service_role;


-- Promotions skip gift cards.
CREATE OR REPLACE FUNCTION public.effective_unit_price(p_user_id uuid, p_listing_kind text, p_menu_item_id uuid, p_unit_price numeric, p_code text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
    WITH candidates AS (
        SELECT
            pr.id,
            pr.discount_type,
            pr.discount_value,
            (pr.code IS NOT NULL) AS is_code,
            CASE
                WHEN pr.discount_type = 'percent'
                    THEN GREATEST(0, ROUND(p_unit_price * (100 - pr.discount_value) / 100, 2))
                ELSE GREATEST(0, ROUND(p_unit_price - pr.discount_value, 2))
            END AS cand_price
        FROM public.promotions pr
        WHERE pr.user_id = p_user_id
          AND pr.deleted_at IS NULL
          AND pr.is_active
          AND pr.discount_type = 'percent'          -- v1: percent-off only
          AND p_listing_kind IS DISTINCT FROM 'custom'
          -- Gift cards are never discounted (2026-12-26).
          AND NOT EXISTS (SELECT 1 FROM public.menu_items gm WHERE gm.id = p_menu_item_id AND gm.is_gift_card)
          AND COALESCE(pr.starts_at, '-infinity'::timestamptz) <= now()
          AND COALESCE(pr.ends_at,   'infinity'::timestamptz)  >  now()
          AND (
                pr.code IS NULL
             OR (p_code IS NOT NULL
                 AND UPPER(pr.code) = UPPER(TRIM(p_code))
                 AND (pr.code_max_redemptions IS NULL
                      OR pr.code_redemption_count < pr.code_max_redemptions))
              )
          AND (
                pr.scope = 'site_wide'
             OR (pr.scope = 'listing' AND EXISTS (
                    SELECT 1 FROM public.promotion_listings pl
                    WHERE pl.promotion_id = pr.id
                      AND pl.menu_item_id = p_menu_item_id))
              )
    )
    SELECT COALESCE(
        (SELECT jsonb_build_object(
             'original_price',  p_unit_price,
             'effective_price', c.cand_price,
             'promotion_id',    c.id,
             'discount_type',   c.discount_type,
             'discount_value',  c.discount_value,
             'is_code',         c.is_code,
             'label',           CASE WHEN c.discount_type = 'percent'
                                     THEN (CASE WHEN c.discount_value = TRUNC(c.discount_value)
                                                THEN TRUNC(c.discount_value)::int::text
                                                ELSE c.discount_value::text END) || '% off'
                                     ELSE '$' || TRIM(TO_CHAR(c.discount_value, 'FM999990.00')) || ' off'
                                END
         )
         FROM candidates c
         ORDER BY c.cand_price ASC, c.is_code DESC
         LIMIT 1),
        jsonb_build_object(
            'original_price',  p_unit_price,
            'effective_price', p_unit_price,
            'promotion_id',    NULL,
            'discount_type',   NULL,
            'discount_value',  NULL,
            'is_code',         false,
            'label',           NULL
        )
    );
$function$;

-- Storefront data carries the gift card fields.
CREATE OR REPLACE FUNCTION public.get_baker_web_profile_by_id(p_user_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_profile  JSON;
    v_listings JSON;
    v_faqs     JSON;
    v_links    JSON;
BEGIN
    -- A banned account's shop is "not found" everywhere.
    IF EXISTS (SELECT 1 FROM auth.users WHERE id = p_user_id AND banned_until > now()) THEN
        RETURN NULL;
    END IF;
    SELECT row_to_json(p) INTO v_profile
    FROM (
        SELECT
            id, user_name, business_name, profile_slug, bio, store_policies,
            about_story, neighbourhood, pickup_hours_json, specialty_tags,
            location, pickup_city, pickup_province, follower_count,
            selected_theme, background_pattern, is_gst_registered,
            stripe_connect_onboarding_complete, shipping_free_over_threshold,
            shipping_additional_item_percent, updated_at, storefront_listing_id,
            storefront_block_layout, storefront_design, tips_enabled,
            email_capture_heading, email_capture_body, email_capture_display_style,
            email_capture_deliverable_listing_id, header_signup_enabled, header_signup_label,
            country, public.storefront_currency(id) AS money,
            (SELECT pr.banner_text FROM public.promotions pr
             WHERE pr.user_id = public.profiles.id AND pr.deleted_at IS NULL AND pr.is_active
               AND pr.banner_text IS NOT NULL AND btrim(pr.banner_text) <> ''
               AND COALESCE(pr.starts_at, '-infinity'::timestamptz) <= now()
               AND COALESCE(pr.ends_at,   'infinity'::timestamptz)  >  now()
             ORDER BY pr.created_at DESC LIMIT 1) AS promo_banner
        FROM public.profiles
        WHERE id = p_user_id
    ) p;

    IF v_profile IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT json_agg(l ORDER BY l.listing_kind, l.name) INTO v_listings
    FROM (
        SELECT
            m.id,
            m.name,
            m.item_description,
            m.content_blocks,
            m.is_course,
            m.is_gift_card,
            m.gift_card_amounts,
            m.gift_card_allow_custom,
            m.addon_offer,
            m.related_items,
            m.is_club,
            m.club_interval,
            m.presale_order_by,
            m.presale_release_at,
            m.sell_limit,
            CASE WHEN m.sell_limit IS NULL THEN NULL ELSE GREATEST(m.sell_limit - m.sold_count, 0) END AS sell_left,
            m.category,
            m.listing_kind,
            m.allergens,
            m.lead_time_note,
            m.lead_days,
            m.shipping_fee,
            m.shipping_always_full_price,
            CASE WHEN m.marketplace_price_from > 0
                 THEN m.marketplace_price_from
                 ELSE m.default_price
            END AS price,
            (promo.ep->>'effective_price')::numeric AS sale_price,
            (promo.ep->>'original_price')::numeric  AS original_price,
            CASE WHEN promo.ep->>'promotion_id' IS NOT NULL
                 THEN jsonb_build_object(
                          'discount_type',  promo.ep->>'discount_type',
                          'discount_value', (promo.ep->>'discount_value')::numeric,
                          'label',          promo.ep->>'label')
                 ELSE NULL
            END AS promo,
            m.available_qty_today,
            m.unit,
            m.intake_form_id,
            m.storefront_intro_title,
            m.storefront_intro_body,
            m.is_storefront_form,
            m.use_drop_date,
            m.preorder_drop_date,
            m.max_preorder_quantity,
            m.tax_category,
            m.unit_weight_grams,
            m.is_assorted_box,
            m.has_variants,
            (SELECT floor(extract(epoch FROM so.updated_at))::bigint FROM storage.objects so
                 WHERE so.bucket_id = 'menu-item-images' AND so.name = upper(m.user_id::text) || '/' || upper(m.id::text) || '.jpg') AS image_v,
            (SELECT json_agg(t ORDER BY t.sort_order) FROM (
                SELECT id, label, unit_count, price, sort_order
                FROM public.menu_item_size_tiers
                WHERE menu_item_id = m.id AND deleted_at IS NULL
            ) t) AS size_tiers,
            (SELECT json_agg(v ORDER BY v.sort_order) FROM (
                SELECT x.id, x.name, x.has_image, x.sort_order,
                       (SELECT floor(extract(epoch FROM so.updated_at))::bigint FROM storage.objects so
                 WHERE so.bucket_id = 'menu-item-images' AND so.name = upper(m.user_id::text) || '/' || upper(m.id::text) || '/variants/' || upper(x.id::text) || '.jpg') AS image_v
                FROM public.menu_item_variants x
                WHERE x.menu_item_id = m.id AND x.deleted_at IS NULL
            ) v) AS variants,
            (SELECT json_agg(o ORDER BY o.sort_order) FROM (
                SELECT x.id, x.label, x.price, x.stock_qty, x.has_image, x.sort_order,
                       (SELECT floor(extract(epoch FROM so.updated_at))::bigint FROM storage.objects so
                 WHERE so.bucket_id = 'menu-item-images' AND so.name = upper(m.user_id::text) || '/' || upper(m.id::text) || '/variants/' || upper(x.id::text) || '.jpg') AS image_v
                FROM public.listing_variants x
                WHERE x.menu_item_id = m.id AND x.deleted_at IS NULL
            ) o) AS listing_variants
        FROM public.menu_items m
        LEFT JOIN LATERAL (
            SELECT public.effective_unit_price(
                m.user_id, m.listing_kind, m.id,
                (CASE WHEN m.marketplace_price_from > 0
                      THEN m.marketplace_price_from
                      ELSE m.default_price END)::numeric,
                NULL::text
            ) AS ep
        ) promo ON true
        WHERE m.user_id = p_user_id
          AND m.is_listed_in_marketplace = true
          AND m.deleted_at IS NULL
          AND (
              auth.uid() = m.user_id
              -- A custom-order request takes no payment (quotes are paid
              -- later, and sending one needs Direct Deposit), so request
              -- forms show without Stripe connected.
              OR m.listing_kind = 'custom'
              OR EXISTS (
                  SELECT 1 FROM public.profiles sp
                  WHERE sp.id = m.user_id
                    AND (
                        sp.stripe_connect_onboarding_complete
                        OR sp.vendor_setup_completed_at IS NULL
                        OR sp.vendor_setup_completed_at <= '2026-09-23 00:00:00+00'
                    )
              )
          )
    ) l;

    SELECT json_agg(f ORDER BY f.sort_order) INTO v_faqs
    FROM (
        SELECT id, question, answer, sort_order
        FROM public.baker_faqs
        WHERE user_id = p_user_id AND deleted_at IS NULL
    ) f;

    SELECT json_agg(k ORDER BY k.sort_order) INTO v_links
    FROM (
        SELECT bl.id, bl.section, bl.label, bl.url, bl.sort_order,
               bl.style, bl.image_url, bl.outline_style, bl.shake,
               bl.target_type, bl.linked_listing_id,
               bl.subtitle, bl.button_label,
               tgt.name AS target_listing_name,
               tgt.is_lead_magnet AS target_listing_is_lead_magnet,
               tgt.item_description AS target_listing_description
        FROM public.baker_links bl
        LEFT JOIN public.menu_items tgt
               ON tgt.id = bl.linked_listing_id AND tgt.user_id = p_user_id
        WHERE bl.user_id = p_user_id AND bl.deleted_at IS NULL
    ) k;

    RETURN json_build_object(
        'profile',  v_profile,
        'listings', COALESCE(v_listings, '[]'::json),
        'faqs',     COALESCE(v_faqs, '[]'::json),
        'links',    COALESCE(v_links, '[]'::json)
    );
END;
$function$;

-- Listing preview carries them too.
CREATE OR REPLACE FUNCTION public.get_listing_preview(p_menu_item_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_listing json;
  v_outline json;
begin
  if v_uid is null or not exists (
    select 1 from public.menu_items where id = p_menu_item_id and user_id = v_uid and deleted_at is null
  ) then
    return null;
  end if;

  select row_to_json(l) into v_listing
  from (
        SELECT
            m.id,
            m.name,
            m.item_description,
            m.content_blocks,
            m.is_course,
            m.is_gift_card,
            m.gift_card_amounts,
            m.gift_card_allow_custom,
            m.addon_offer,
            m.related_items,
            m.is_club,
            m.club_interval,
            m.presale_order_by,
            m.presale_release_at,
            m.sell_limit,
            CASE WHEN m.sell_limit IS NULL THEN NULL ELSE GREATEST(m.sell_limit - m.sold_count, 0) END AS sell_left,
            m.category,
            m.listing_kind,
            m.allergens,
            m.lead_time_note,
            m.lead_days,
            m.shipping_fee,
            m.shipping_always_full_price,
            CASE WHEN m.marketplace_price_from > 0
                 THEN m.marketplace_price_from
                 ELSE m.default_price
            END AS price,
            (promo.ep->>'effective_price')::numeric AS sale_price,
            (promo.ep->>'original_price')::numeric  AS original_price,
            CASE WHEN promo.ep->>'promotion_id' IS NOT NULL
                 THEN jsonb_build_object(
                          'discount_type',  promo.ep->>'discount_type',
                          'discount_value', (promo.ep->>'discount_value')::numeric,
                          'label',          promo.ep->>'label')
                 ELSE NULL
            END AS promo,
            m.available_qty_today,
            m.unit,
            m.intake_form_id,
            m.storefront_intro_title,
            m.storefront_intro_body,
            m.is_storefront_form,
            m.use_drop_date,
            m.preorder_drop_date,
            m.max_preorder_quantity,
            m.tax_category,
            m.unit_weight_grams,
            m.is_assorted_box,
            m.has_variants,
            (SELECT floor(extract(epoch FROM so.updated_at))::bigint FROM storage.objects so
                 WHERE so.bucket_id = 'menu-item-images' AND so.name = upper(m.user_id::text) || '/' || upper(m.id::text) || '.jpg') AS image_v,
            (SELECT json_agg(t ORDER BY t.sort_order) FROM (
                SELECT id, label, unit_count, price, sort_order
                FROM public.menu_item_size_tiers
                WHERE menu_item_id = m.id AND deleted_at IS NULL
            ) t) AS size_tiers,
            (SELECT json_agg(v ORDER BY v.sort_order) FROM (
                SELECT x.id, x.name, x.has_image, x.sort_order,
                       (SELECT floor(extract(epoch FROM so.updated_at))::bigint FROM storage.objects so
                 WHERE so.bucket_id = 'menu-item-images' AND so.name = upper(m.user_id::text) || '/' || upper(m.id::text) || '/variants/' || upper(x.id::text) || '.jpg') AS image_v
                FROM public.menu_item_variants x
                WHERE x.menu_item_id = m.id AND x.deleted_at IS NULL
            ) v) AS variants,
            (SELECT json_agg(o ORDER BY o.sort_order) FROM (
                SELECT x.id, x.label, x.price, x.stock_qty, x.has_image, x.sort_order,
                       (SELECT floor(extract(epoch FROM so.updated_at))::bigint FROM storage.objects so
                 WHERE so.bucket_id = 'menu-item-images' AND so.name = upper(m.user_id::text) || '/' || upper(m.id::text) || '/variants/' || upper(x.id::text) || '.jpg') AS image_v
                FROM public.listing_variants x
                WHERE x.menu_item_id = m.id AND x.deleted_at IS NULL
            ) o) AS listing_variants
        FROM public.menu_items m
        LEFT JOIN LATERAL (
            SELECT public.effective_unit_price(
                m.user_id, m.listing_kind, m.id,
                (CASE WHEN m.marketplace_price_from > 0
                      THEN m.marketplace_price_from
                      ELSE m.default_price END)::numeric,
                NULL::text
            ) AS ep
        ) promo ON true
        WHERE m.id = p_menu_item_id AND m.user_id = v_uid AND m.deleted_at IS NULL
  ) l;

  select coalesce(json_agg(json_build_object(
    'id', m.id, 'title', m.title, 'description', m.description,
    'lessons', coalesce((select json_agg(json_build_object('id', l.id, 'title', l.title, 'is_preview', l.is_preview) order by l.sort_order, l.created_at)
                           from public.course_lessons l where l.module_id = m.id and l.deleted_at is null), '[]'::json)
  ) order by m.sort_order, m.created_at), '[]'::json)
  into v_outline
  from public.course_modules m
  where m.menu_item_id = p_menu_item_id and m.deleted_at is null;

  return json_build_object(
    'profile', (public.get_baker_web_profile_by_id(v_uid))->'profile',
    'listing', v_listing,
    'outline', v_outline
  );
end;
$function$;

-- The storefront by its /<slug> address reads listings here.
CREATE OR REPLACE FUNCTION public.get_baker_web_profile_by_slug(p_slug text)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_user_id UUID;
    v_profile  JSON;
    v_listings JSON;
    v_faqs     JSON;
    v_links    JSON;
BEGIN
    SELECT id INTO v_user_id
    FROM public.profiles
    WHERE profile_slug = LOWER(TRIM(p_slug))
    LIMIT 1;

    IF v_user_id IS NULL THEN
        RETURN NULL;
    END IF;
    -- A banned account's shop is "not found" everywhere.
    IF EXISTS (SELECT 1 FROM auth.users WHERE id = v_user_id AND banned_until > now()) THEN
        RETURN NULL;
    END IF;

    SELECT row_to_json(p) INTO v_profile
    FROM (
        SELECT
            id, user_name, business_name, profile_slug, bio, store_policies,
            about_story, neighbourhood, pickup_hours_json, specialty_tags,
            location, pickup_city, pickup_province, follower_count,
            selected_theme, background_pattern, is_gst_registered,
            stripe_connect_onboarding_complete, shipping_free_over_threshold,
            shipping_additional_item_percent, updated_at, storefront_listing_id,
            storefront_block_layout, storefront_design, tips_enabled,
            email_capture_heading, email_capture_body, email_capture_display_style,
            email_capture_deliverable_listing_id, header_signup_enabled, header_signup_label,
            country, public.storefront_currency(id) AS money,
            (SELECT pr.banner_text FROM public.promotions pr
             WHERE pr.user_id = public.profiles.id AND pr.deleted_at IS NULL AND pr.is_active
               AND pr.banner_text IS NOT NULL AND btrim(pr.banner_text) <> ''
               AND COALESCE(pr.starts_at, '-infinity'::timestamptz) <= now()
               AND COALESCE(pr.ends_at,   'infinity'::timestamptz)  >  now()
             ORDER BY pr.created_at DESC LIMIT 1) AS promo_banner
        FROM public.profiles
        WHERE id = v_user_id
    ) p;

    SELECT json_agg(l ORDER BY l.listing_kind, l.name) INTO v_listings
    FROM (
        SELECT
            m.id,
            m.name,
            m.item_description,
            m.content_blocks,
            m.is_course,
            m.is_gift_card,
            m.gift_card_amounts,
            m.gift_card_allow_custom,
            m.addon_offer,
            m.related_items,
            m.is_club,
            m.club_interval,
            m.presale_order_by,
            m.presale_release_at,
            m.sell_limit,
            CASE WHEN m.sell_limit IS NULL THEN NULL ELSE GREATEST(m.sell_limit - m.sold_count, 0) END AS sell_left,
            m.category,
            m.listing_kind,
            m.allergens,
            m.lead_time_note,
            m.lead_days,
            m.shipping_fee,
            m.shipping_always_full_price,
            CASE WHEN m.marketplace_price_from > 0
                 THEN m.marketplace_price_from
                 ELSE m.default_price
            END AS price,
            (promo.ep->>'effective_price')::numeric AS sale_price,
            (promo.ep->>'original_price')::numeric  AS original_price,
            CASE WHEN promo.ep->>'promotion_id' IS NOT NULL
                 THEN jsonb_build_object(
                          'discount_type',  promo.ep->>'discount_type',
                          'discount_value', (promo.ep->>'discount_value')::numeric,
                          'label',          promo.ep->>'label')
                 ELSE NULL
            END AS promo,
            m.available_qty_today,
            m.unit,
            m.intake_form_id,
            m.storefront_intro_title,
            m.storefront_intro_body,
            m.is_storefront_form,
            m.use_drop_date,
            m.preorder_drop_date,
            m.max_preorder_quantity,
            m.tax_category,
            m.unit_weight_grams,
            m.is_assorted_box,
            m.has_variants,
            (SELECT floor(extract(epoch FROM so.updated_at))::bigint FROM storage.objects so
                 WHERE so.bucket_id = 'menu-item-images' AND so.name = upper(m.user_id::text) || '/' || upper(m.id::text) || '.jpg') AS image_v,
            (SELECT json_agg(t ORDER BY t.sort_order) FROM (
                SELECT id, label, unit_count, price, sort_order
                FROM public.menu_item_size_tiers
                WHERE menu_item_id = m.id AND deleted_at IS NULL
            ) t) AS size_tiers,
            (SELECT json_agg(v ORDER BY v.sort_order) FROM (
                SELECT x.id, x.name, x.has_image, x.sort_order,
                       (SELECT floor(extract(epoch FROM so.updated_at))::bigint FROM storage.objects so
                 WHERE so.bucket_id = 'menu-item-images' AND so.name = upper(m.user_id::text) || '/' || upper(m.id::text) || '/variants/' || upper(x.id::text) || '.jpg') AS image_v
                FROM public.menu_item_variants x
                WHERE x.menu_item_id = m.id AND x.deleted_at IS NULL
            ) v) AS variants,
            (SELECT json_agg(o ORDER BY o.sort_order) FROM (
                SELECT x.id, x.label, x.price, x.stock_qty, x.has_image, x.sort_order,
                       (SELECT floor(extract(epoch FROM so.updated_at))::bigint FROM storage.objects so
                 WHERE so.bucket_id = 'menu-item-images' AND so.name = upper(m.user_id::text) || '/' || upper(m.id::text) || '/variants/' || upper(x.id::text) || '.jpg') AS image_v
                FROM public.listing_variants x
                WHERE x.menu_item_id = m.id AND x.deleted_at IS NULL
            ) o) AS listing_variants
        FROM public.menu_items m
        LEFT JOIN LATERAL (
            SELECT public.effective_unit_price(
                m.user_id, m.listing_kind, m.id,
                (CASE WHEN m.marketplace_price_from > 0
                      THEN m.marketplace_price_from
                      ELSE m.default_price END)::numeric,
                NULL::text
            ) AS ep
        ) promo ON true
        WHERE m.user_id = v_user_id
          AND m.is_listed_in_marketplace = true
          AND m.deleted_at IS NULL
          AND (
              auth.uid() = m.user_id
              -- A custom-order request takes no payment (quotes are paid
              -- later, and sending one needs Direct Deposit), so request
              -- forms show without Stripe connected.
              OR m.listing_kind = 'custom'
              OR EXISTS (
                  SELECT 1 FROM public.profiles sp
                  WHERE sp.id = m.user_id
                    AND (
                        sp.stripe_connect_onboarding_complete
                        OR sp.vendor_setup_completed_at IS NULL
                        OR sp.vendor_setup_completed_at <= '2026-09-23 00:00:00+00'
                    )
              )
          )
    ) l;

    SELECT json_agg(f ORDER BY f.sort_order) INTO v_faqs
    FROM (
        SELECT id, question, answer, sort_order
        FROM public.baker_faqs
        WHERE user_id = v_user_id AND deleted_at IS NULL
    ) f;

    SELECT json_agg(k ORDER BY k.sort_order) INTO v_links
    FROM (
        SELECT bl.id, bl.section, bl.label, bl.url, bl.sort_order,
               bl.style, bl.image_url, bl.outline_style, bl.shake,
               bl.target_type, bl.linked_listing_id,
               bl.subtitle, bl.button_label,
               tgt.name AS target_listing_name,
               tgt.is_lead_magnet AS target_listing_is_lead_magnet,
               tgt.item_description AS target_listing_description
        FROM public.baker_links bl
        LEFT JOIN public.menu_items tgt
               ON tgt.id = bl.linked_listing_id AND tgt.user_id = v_user_id
        WHERE bl.user_id = v_user_id AND bl.deleted_at IS NULL
    ) k;

    RETURN json_build_object(
        'profile',  v_profile,
        'listings', COALESCE(v_listings, '[]'::json),
        'faqs',     COALESCE(v_faqs, '[]'::json),
        'links',    COALESCE(v_links, '[]'::json)
    );
END;
$function$;
