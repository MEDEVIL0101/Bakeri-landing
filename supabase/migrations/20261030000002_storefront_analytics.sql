-- First-party storefront analytics (no third-party service).
--
-- The storefront page (baker/index.html) calls log_storefront_event() for
-- page views, item views, cart/checkout steps, order-form opens/submits and
-- link/social clicks. Vendors read their own numbers through
-- get_my_storefront_stats(); nobody reads storefront_events directly.
--
-- Visitors: the page keeps a random visitor id in localStorage (no personal
-- data). EU/EEA/UK/Swiss visitors — and any request without a usable id — get
-- a cookie-free id instead: a hash of IP + user agent + shop with a salt that
-- rotates daily, so they're counted per day but can't be followed across days.
-- Raw IP addresses are never stored.

CREATE TABLE IF NOT EXISTS public.storefront_events (
    id         BIGSERIAL PRIMARY KEY,
    shop_id    UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    event      TEXT NOT NULL CHECK (event IN (
                   'page_view', 'item_view', 'add_to_cart', 'cart_open', 'checkout_start',
                   'form_open', 'form_submit', 'link_click', 'social_click')),
    ref        TEXT,            -- listing / link id the event is about
    source     TEXT,            -- instagram, tiktok, google, direct, utm_source…
    device     TEXT,            -- mobile | desktop
    country    TEXT,            -- ISO code from Cloudflare, when present
    visitor    TEXT NOT NULL,   -- 'v:<uuid>' (browser id) or 'd:<daily hash>'
    session    TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS storefront_events_shop_time ON public.storefront_events (shop_id, created_at);
CREATE INDEX IF NOT EXISTS storefront_events_shop_visitor ON public.storefront_events (shop_id, visitor, created_at);

ALTER TABLE public.storefront_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.storefront_events FROM anon, authenticated;

CREATE TABLE IF NOT EXISTS public.storefront_analytics_salts (
    day  DATE PRIMARY KEY,
    salt TEXT NOT NULL
);
ALTER TABLE public.storefront_analytics_salts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.storefront_analytics_salts FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.log_storefront_event(
    p_shop    UUID,
    p_event   TEXT,
    p_ref     TEXT DEFAULT NULL,
    p_source  TEXT DEFAULT NULL,
    p_session TEXT DEFAULT NULL,
    p_visitor TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    headers JSON := COALESCE(NULLIF(current_setting('request.headers', true), ''), '{}')::json;
    ua      TEXT := COALESCE(headers->>'user-agent', '');
    ip      TEXT := COALESCE(headers->>'cf-connecting-ip',
                             NULLIF(split_part(COALESCE(headers->>'x-forwarded-for', ''), ',', 1), ''), '');
    country TEXT := NULLIF(upper(left(COALESCE(headers->>'cf-ipcountry', ''), 2)), '');
    v_salt  TEXT;
    v_id    TEXT;
BEGIN
    IF p_event NOT IN ('page_view', 'item_view', 'add_to_cart', 'cart_open', 'checkout_start',
                       'form_open', 'form_submit', 'link_click', 'social_click') THEN
        RETURN;
    END IF;
    -- Crawlers, link previews and uptime checkers.
    IF ua = '' OR ua ~* '(bot|crawl|spider|slurp|facebookexternalhit|headless|lighthouse|pingdom|uptime|preview)' THEN
        RETURN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM profiles WHERE id = p_shop) THEN
        RETURN;
    END IF;
    -- One session can't flood a shop's numbers.
    IF p_session IS NOT NULL AND (
        SELECT count(*) FROM storefront_events
        WHERE shop_id = p_shop AND session = left(p_session, 40) AND created_at > now() - interval '10 minutes'
    ) >= 200 THEN
        RETURN;
    END IF;

    IF p_visitor ~ '^[0-9a-f-]{36}$'
       AND COALESCE(country, '') NOT IN (
           'AT','BE','BG','HR','CY','CZ','DK','EE','FI','FR','DE','GR','HU','IE','IT','LV','LT','LU',
           'MT','NL','PL','PT','RO','SK','SI','ES','SE','IS','LI','NO','GB','CH') THEN
        v_id := 'v:' || p_visitor;
    ELSE
        INSERT INTO storefront_analytics_salts (day, salt)
        VALUES (current_date, encode(extensions.gen_random_bytes(16), 'hex'))
        ON CONFLICT (day) DO NOTHING;
        SELECT salt INTO v_salt FROM storefront_analytics_salts WHERE day = current_date;
        v_id := 'd:' || encode(extensions.digest(v_salt || ip || ua || p_shop::text, 'sha256'), 'hex');
    END IF;

    INSERT INTO storefront_events (shop_id, event, ref, source, device, country, visitor, session)
    VALUES (
        p_shop, p_event,
        NULLIF(left(p_ref, 80), ''),
        COALESCE(NULLIF(lower(left(trim(p_source), 60)), ''), 'direct'),
        CASE WHEN ua ~* '(mobi|iphone|ipod|android)' THEN 'mobile' ELSE 'desktop' END,
        country, v_id, left(p_session, 40)
    );
END;
$$;

REVOKE ALL ON FUNCTION public.log_storefront_event(UUID, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.log_storefront_event(UUID, TEXT, TEXT, TEXT, TEXT, TEXT) TO anon, authenticated;

-- The signed-in vendor's own numbers for [p_from, p_to] (dates in p_tz).
CREATE OR REPLACE FUNCTION public.get_my_storefront_stats(
    p_from DATE,
    p_to   DATE,
    p_tz   TEXT DEFAULT 'America/Toronto'
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    me      UUID := auth.uid();
    t_from  TIMESTAMPTZ;
    t_to    TIMESTAMPTZ;
    result  JSONB;
BEGIN
    IF me IS NULL THEN RAISE EXCEPTION 'not signed in'; END IF;
    IF p_to < p_from OR p_to - p_from > 400 THEN RAISE EXCEPTION 'bad date range'; END IF;
    t_from := (p_from::timestamp) AT TIME ZONE p_tz;
    t_to   := ((p_to + 1)::timestamp) AT TIME ZONE p_tz;

    WITH ev AS (
        SELECT * FROM storefront_events WHERE shop_id = me AND created_at >= t_from AND created_at < t_to
    ),
    -- A daily-hash visitor is a new id every day, so visitors = distinct
    -- (day, visitor) for those and distinct visitor for browser ids.
    vis AS (
        SELECT DISTINCT CASE WHEN visitor LIKE 'd:%'
                             THEN visitor || '@' || (created_at AT TIME ZONE p_tz)::date
                             ELSE visitor END AS v,
               visitor
        FROM ev
    )
    SELECT jsonb_build_object(
        'totals', (SELECT jsonb_build_object(
            'views',          count(*) FILTER (WHERE event = 'page_view'),
            'visitors',       (SELECT count(*) FROM vis),
            'returning',      (SELECT count(*) FROM vis WHERE visitor LIKE 'v:%' AND EXISTS (
                                  SELECT 1 FROM storefront_events o
                                  WHERE o.shop_id = me AND o.visitor = vis.visitor AND o.created_at < t_from)),
            'sessions',       count(DISTINCT session),
            'item_views',     count(*) FILTER (WHERE event = 'item_view'),
            'add_to_cart',    count(*) FILTER (WHERE event = 'add_to_cart'),
            'cart_open',      count(*) FILTER (WHERE event = 'cart_open'),
            'checkout_start', count(*) FILTER (WHERE event = 'checkout_start'),
            'form_open',      count(*) FILTER (WHERE event = 'form_open'),
            'form_submit',    count(*) FILTER (WHERE event = 'form_submit'),
            'link_clicks',    count(*) FILTER (WHERE event = 'link_click'),
            'social_clicks',  count(*) FILTER (WHERE event = 'social_click')
        ) FROM ev),
        'orders', (SELECT count(*) FROM orders
                   WHERE user_id = me AND order_source = 'marketplace' AND deleted_at IS NULL
                     AND created_at >= t_from AND created_at < t_to),
        'by_day', COALESCE((SELECT jsonb_agg(d ORDER BY d->>'day') FROM (
            SELECT jsonb_build_object(
                'day', (created_at AT TIME ZONE p_tz)::date,
                'views', count(*) FILTER (WHERE event = 'page_view'),
                'visitors', count(DISTINCT visitor)
            ) AS d
            FROM ev GROUP BY (created_at AT TIME ZONE p_tz)::date) x), '[]'::jsonb),
        'sources', COALESCE((SELECT jsonb_agg(jsonb_build_object('source', source, 'visitors', n) ORDER BY n DESC) FROM (
            SELECT source, count(DISTINCT visitor) n FROM ev WHERE event = 'page_view' GROUP BY source) x), '[]'::jsonb),
        'devices', COALESCE((SELECT jsonb_agg(jsonb_build_object('device', device, 'visitors', n) ORDER BY n DESC) FROM (
            SELECT device, count(DISTINCT visitor) n FROM ev GROUP BY device) x), '[]'::jsonb),
        'countries', COALESCE((SELECT jsonb_agg(jsonb_build_object('country', country, 'visitors', n) ORDER BY n DESC) FROM (
            SELECT country, count(DISTINCT visitor) n FROM ev WHERE country IS NOT NULL GROUP BY country) x), '[]'::jsonb),
        'items', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', ref, 'name', name, 'views', views, 'adds', adds) ORDER BY views DESC) FROM (
            SELECT ev.ref, m.name,
                   count(*) FILTER (WHERE event = 'item_view') views,
                   count(*) FILTER (WHERE event = 'add_to_cart') adds
            FROM ev LEFT JOIN menu_items m ON m.id::text = ev.ref AND m.user_id = me
            WHERE event IN ('item_view', 'add_to_cart') AND ev.ref IS NOT NULL
            GROUP BY ev.ref, m.name) x), '[]'::jsonb),
        'links', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', ref, 'label', label, 'kind', event, 'clicks', n) ORDER BY n DESC) FROM (
            SELECT ev.ref, l.label, ev.event, count(*) n
            FROM ev LEFT JOIN baker_links l ON l.id::text = ev.ref AND l.user_id = me
            WHERE event IN ('link_click', 'social_click')
            GROUP BY ev.ref, l.label, ev.event) x), '[]'::jsonb)
    ) INTO result;
    RETURN result;
END;
$$;

REVOKE ALL ON FUNCTION public.get_my_storefront_stats(DATE, DATE, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_storefront_stats(DATE, DATE, TEXT) TO authenticated;

-- Keep 13 months of raw events; salts are only needed for the current day.
SELECT cron.schedule(
    'storefront-analytics-prune',
    '23 4 * * *',
    $$
    DELETE FROM public.storefront_events WHERE created_at < now() - interval '400 days';
    DELETE FROM public.storefront_analytics_salts WHERE day < current_date - 2;
    $$
);
