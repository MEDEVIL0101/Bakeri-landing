-- Listing preview for the owner (2026-12-21)
--
-- The course page in the web app shows a vendor exactly how a listing will
-- look on their storefront BEFORE it is live. The public storefront function
-- only returns listed (and, without Stripe, custom-only) listings, so this
-- owner-only twin returns the shop profile plus ONE listing in the identical
-- storefront shape, whether or not it is listed, with its course outline.
-- The listing SELECT is copied verbatim from get_baker_web_profile_by_id.

create or replace function public.get_listing_preview(p_menu_item_id uuid)
returns json
language plpgsql
stable
security definer
set search_path = public
as $fn$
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
$fn$;

revoke all on function public.get_listing_preview(uuid) from public, anon;
grant execute on function public.get_listing_preview(uuid) to authenticated;
