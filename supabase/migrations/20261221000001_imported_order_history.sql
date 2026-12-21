-- Imported order history (2026-12-21)
--
-- A vendor's sales from the platform they used before Bakeri (first: April /
-- Guelph Cakes' Stan store) are brought in as completed, paid orders with
-- order_source = 'import', so they show up in her own Orders and Finances.
--
-- They are NOT Bakeri sales, so:
--   * every admin report that counts orders / GTV skips them (below);
--   * they never carry a payment_intent_id, marketplace_status or
--     lead_channel, so no notify trigger, payout, expiry or referral job
--     ever touches them (all of those key on marketplace orders or Stripe ids).

alter table public.orders drop constraint orders_order_source_check;
alter table public.orders add constraint orders_order_source_check
  check (order_source = any (array['manual'::text, 'marketplace'::text, 'import'::text]));

CREATE OR REPLACE FUNCTION public.admin_customer_profiles()
 RETURNS json
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
  with o as (
    select o.user_id, o.created_at, o.customer_email, o.quoted_price, o.invoice_type, o.form_responses,
           (o.payment_intent_id is not null or o.deposit_payment_intent_id is not null) as via_checkout,
           coalesce((select sum(oi.price_per_unit * oi.quantity) from order_items oi
                      where oi.order_id = o.id and oi.deleted_at is null), 0) as value
      from orders o
     where o.deleted_at is null
       and o.order_source <> 'import'   -- history imported from another platform isn't Bakeri volume
  ),
  ov as (
    select user_id,
           count(*)                                                          as orders_total,
           count(*) filter (where created_at >= now() - interval '90 days')  as orders_90,
           sum(value)                                                        as value_total,
           coalesce(sum(value) filter (where via_checkout), 0)               as value_checkout,
           coalesce(sum(value) filter (where created_at >= now() - interval '90 days'), 0) as value_90,
           count(*) filter (where quoted_price is not null)                  as quotes,
           count(*) filter (where invoice_type in ('deposit', 'balance'))    as deposits,
           count(*) filter (where form_responses is not null)                as form_orders,
           count(distinct date_trunc('month', created_at))                   as active_months,
           min(created_at)                                                   as first_order_at,
           max(created_at)                                                   as last_order_at,
           (select count(*) from (select lower(o2.customer_email) from o o2
                                   where o2.user_id = o.user_id and coalesce(o2.customer_email, '') <> ''
                                   group by 1 having count(*) > 1) r)         as repeat_buyers,
           count(distinct lower(nullif(customer_email, '')))                 as buyers
      from o group by user_id
  ),
  lv as (
    select user_id,
           count(*) filter (where listing_kind = 'digital')   as l_digital,
           count(*) filter (where listing_kind = 'custom')    as l_custom,
           count(*) filter (where listing_kind = 'ready_now') as l_ready_now,
           count(*) filter (where listing_kind = 'preorder')  as l_preorder,
           count(*) filter (where listing_kind = 'physical')  as l_physical
      from menu_items
     where deleted_at is null and coalesce(is_active, true)
     group by user_id
  ),
  sv as (
    select shop_id,
           count(*) filter (where event = 'page_view')                                          as visits_total,
           count(*) filter (where event = 'page_view' and created_at >= now() - interval '90 days') as visits_90,
           count(*) filter (where event = 'page_view' and source in ('instagram', 'ig'))        as v_instagram,
           count(*) filter (where event = 'page_view' and source = 'tiktok')                    as v_tiktok,
           count(*) filter (where event = 'page_view' and source = 'facebook')                  as v_facebook,
           count(*) filter (where event = 'page_view' and source = 'direct')                    as v_direct
      from storefront_events group by shop_id
  )
  select coalesce(json_agg(json_build_object(
    'id', p.id,
    'name', coalesce(nullif(p.business_name, ''), nullif(p.user_name, ''), u.email),
    'slug', p.profile_slug,
    'email', u.email,
    'joined_at', u.created_at,
    'city', coalesce(nullif(p.pickup_city, ''), nullif(p.location, '')),
    'region', nullif(p.pickup_province, ''),
    'country', p.country,
    'setup_done', p.vendor_setup_completed_at is not null or coalesce(p.business_name, '') <> '',
    'stripe_ready', coalesce(p.stripe_connect_onboarding_complete, false),
    'plan_tier', vp.tier, 'plan_status', vp.status,
    'grandfathered', coalesce(vp.grandfathered_starter, false),
    'orders_total', coalesce(ov.orders_total, 0), 'orders_90', coalesce(ov.orders_90, 0),
    'value_total', coalesce(ov.value_total, 0), 'value_checkout', coalesce(ov.value_checkout, 0),
    'value_90', coalesce(ov.value_90, 0),
    'quotes', coalesce(ov.quotes, 0), 'deposits', coalesce(ov.deposits, 0), 'form_orders', coalesce(ov.form_orders, 0),
    'active_months', coalesce(ov.active_months, 0),
    'first_order_at', ov.first_order_at, 'last_order_at', ov.last_order_at,
    'buyers', coalesce(ov.buyers, 0), 'repeat_buyers', coalesce(ov.repeat_buyers, 0),
    'l_digital', coalesce(lv.l_digital, 0), 'l_custom', coalesce(lv.l_custom, 0),
    'l_ready_now', coalesce(lv.l_ready_now, 0), 'l_preorder', coalesce(lv.l_preorder, 0),
    'l_physical', coalesce(lv.l_physical, 0),
    'visits_total', coalesce(sv.visits_total, 0), 'visits_90', coalesce(sv.visits_90, 0),
    'v_instagram', coalesce(sv.v_instagram, 0), 'v_tiktok', coalesce(sv.v_tiktok, 0),
    'v_facebook', coalesce(sv.v_facebook, 0), 'v_direct', coalesce(sv.v_direct, 0),
    'last_app_at', (select max(last_seen_at) from user_presence up where up.user_id = p.id),
    'last_web_at', (select max(last_seen_at) from web_presence wp where wp.user_id = p.id),
    'referred_by', (select coalesce(nullif(rp.business_name, ''), rp.user_name) from referrals r
                      join profiles rp on rp.id = r.referrer_user_id where r.referred_baker_id = p.id limit 1),
    'crm_referred_by', (select c.referred_by from crm_prospects c where c.user_id = p.id limit 1)
  ) order by coalesce(ov.value_total, 0) desc), '[]'::json)
  from profiles p
  join auth.users u on u.id = p.id
  left join ov on ov.user_id = p.id
  left join lv on lv.user_id = p.id
  left join sv on sv.shop_id = p.id
  left join vendor_plans vp on vp.user_id = p.id
  where u.email not ilike '%@bakeriapp.com' and u.email <> 'thebakeriapp@gmail.com'
    and not exists (select 1 from public.admin_team_accounts t where t.user_id = p.id)
    and public.admin_signed_up_at(p.id) is not null;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_daily_order_metrics(p_days integer DEFAULT 30, p_tz text DEFAULT 'UTC'::text)
 RETURNS TABLE(day date, order_count bigint, daily_gtv numeric)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
    select (o.created_at at time zone p_tz)::date               as day,
           count(distinct o.id)                                 as order_count,
           coalesce(sum(oi.price_per_unit * oi.quantity), 0)   as daily_gtv
      from orders o
      left join order_items oi on oi.order_id = o.id and oi.deleted_at is null
     where o.deleted_at is null
       and o.order_source <> 'import'   -- history imported from another platform isn't Bakeri volume
       and o.created_at >= now() - (p_days || ' days')::interval
       and not exists (select 1 from public.admin_team_accounts t where t.user_id = o.user_id)
     group by 1
     order by day;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_intelligence()
 RETURNS json
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
  with o as (
    select o.id, o.user_id, o.created_at, o.is_paid,
           coalesce((select sum(oi.price_per_unit * oi.quantity) from order_items oi
                      where oi.order_id = o.id and oi.deleted_at is null), 0) as value
      from orders o
     where o.deleted_at is null
       and o.order_source <> 'import'   -- history imported from another platform isn't Bakeri volume
       and not exists (select 1 from public.admin_team_accounts t where t.user_id = o.user_id)
  ),
  per_vendor as (
    select user_id,
           count(*)                                                             as orders_total,
           count(*) filter (where created_at >= now() - interval '30 days')     as orders_30,
           count(*) filter (where created_at >= now() - interval '60 days'
                              and created_at <  now() - interval '30 days')     as orders_prev30,
           sum(value)                                                           as gtv_total,
           coalesce(sum(value) filter (where created_at >= now() - interval '30 days'), 0) as gtv_30,
           coalesce(sum(value) filter (where created_at >= now() - interval '60 days'
                                         and created_at <  now() - interval '30 days'), 0) as gtv_prev30,
           max(created_at)                                                      as last_order_at,
           min(created_at)                                                      as first_order_at
      from o group by user_id
  ),
  visits as (
    select shop_id,
           count(*) filter (where event = 'page_view' and created_at >= now() - interval '30 days') as visits_30,
           count(*) filter (where event = 'page_view' and created_at >= now() - interval '60 days'
                              and created_at <  now() - interval '30 days')                       as visits_prev30,
           count(*) filter (where event = 'add_to_cart' and created_at >= now() - interval '30 days') as carts_30
      from storefront_events
     where not exists (select 1 from public.admin_team_accounts t where t.user_id = shop_id)
     group by shop_id
  ),
  vendors as (
    select p.id,
           coalesce(nullif(p.business_name, ''), nullif(p.user_name, ''), u.email) as name,
           p.profile_slug as slug,
           u.email,
           u.created_at                                         as joined_at,
           coalesce(pv.orders_total, 0)                         as orders_total,
           coalesce(pv.orders_30, 0)                            as orders_30,
           coalesce(pv.orders_prev30, 0)                        as orders_prev30,
           coalesce(pv.gtv_total, 0)                            as gtv_total,
           coalesce(pv.gtv_30, 0)                               as gtv_30,
           coalesce(pv.gtv_prev30, 0)                           as gtv_prev30,
           pv.last_order_at,
           pv.first_order_at,
           (select count(*) from menu_items m
             where m.user_id = p.id and m.deleted_at is null and coalesce(m.is_active, true)) as active_listings,
           coalesce(v.visits_30, 0)                             as visits_30,
           coalesce(v.visits_prev30, 0)                         as visits_prev30,
           coalesce(v.carts_30, 0)                              as carts_30,
           (select max(last_seen_at) from user_presence up where up.user_id = p.id) as last_app_at,
           (select max(last_seen_at) from web_presence wp where wp.user_id = p.id)  as last_web_at,
           coalesce(p.stripe_connect_onboarding_complete, false) as stripe_ready,
           vp.tier                                              as plan_tier,
           vp.status                                            as plan_status,
           coalesce(vp.grandfathered_starter, false)            as grandfathered,
           (select count(*) from baker_contacts bc where bc.user_id = p.id) as customers,
           (select count(*) from referrals r where r.referrer_user_id = p.id) as referrals_made
      from profiles p
      join auth.users u on u.id = p.id
      left join per_vendor pv on pv.user_id = p.id
      left join visits v on v.shop_id = p.id
      left join vendor_plans vp on vp.user_id = p.id
     where not exists (select 1 from public.admin_team_accounts t where t.user_id = p.id)
       and public.admin_signed_up_at(p.id) is not null
  ),
  weeks as (
    select generate_series(date_trunc('week', now()) - interval '25 weeks', date_trunc('week', now()), interval '1 week') as wk
  ),
  series as (
    select w.wk,
           (select count(*) from o where o.created_at >= w.wk and o.created_at < w.wk + interval '1 week') as orders,
           (select coalesce(sum(value), 0) from o where o.created_at >= w.wk and o.created_at < w.wk + interval '1 week') as gtv,
           (select count(distinct user_id) from o where o.created_at >= w.wk and o.created_at < w.wk + interval '1 week') as active_vendors,
           (select count(*) from profiles p join auth.users u on u.id = p.id
             where u.created_at >= w.wk and u.created_at < w.wk + interval '1 week'
               and not exists (select 1 from public.admin_team_accounts t where t.user_id = p.id)) as new_vendors,
           (select count(*) from storefront_events e where e.event = 'page_view' and e.created_at >= w.wk and e.created_at < w.wk + interval '1 week'
               and not exists (select 1 from public.admin_team_accounts t where t.user_id = e.shop_id)) as visits
      from weeks w
  )
  select json_build_object(
    'generated_at', now(),
    'vendors', coalesce((select json_agg(v order by v.gtv_30 desc, v.orders_total desc) from vendors v), '[]'::json),
    'weekly',  coalesce((select json_agg(json_build_object(
                  'week', to_char(s.wk, 'YYYY-MM-DD'), 'orders', s.orders, 'gtv', s.gtv,
                  'active_vendors', s.active_vendors, 'new_vendors', s.new_vendors, 'visits', s.visits)
                  order by s.wk) from series s), '[]'::json)
  );
$function$
;

CREATE OR REPLACE FUNCTION public.admin_platform_summary()
 RETURNS TABLE(baker_user_id uuid, order_count bigint, total_gtv numeric, paid_gtv numeric)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
    select o.user_id, count(distinct o.id),
           coalesce(sum(oi.price_per_unit * oi.quantity), 0),
           coalesce(sum(case when o.is_paid = true then oi.price_per_unit * oi.quantity else 0 end), 0)
      from orders o
      left join order_items oi on oi.order_id = o.id and oi.deleted_at is null
     where o.deleted_at is null
       and o.order_source <> 'import'   -- history imported from another platform isn't Bakeri volume
       and not exists (select 1 from public.admin_team_accounts t where t.user_id = o.user_id)
     group by o.user_id;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_platform_summary_range(p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS TABLE(baker_user_id uuid, order_count bigint, total_gtv numeric, paid_gtv numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
    select o.user_id, count(distinct o.id),
           coalesce(sum(oi.price_per_unit * oi.quantity), 0),
           coalesce(sum(case when o.payment_intent_id is not null or o.deposit_payment_intent_id is not null
                             then oi.price_per_unit * oi.quantity else 0 end), 0)
      from orders o
      left join order_items oi on oi.order_id = o.id and oi.deleted_at is null
     where o.deleted_at is null
       and o.order_source <> 'import'   -- history imported from another platform isn't Bakeri volume
       and (p_from is null or o.created_at >= p_from)
       and (p_to   is null or o.created_at <  p_to)
       and not exists (select 1 from public.admin_team_accounts t where t.user_id = o.user_id)
     group by o.user_id;
$function$
;
