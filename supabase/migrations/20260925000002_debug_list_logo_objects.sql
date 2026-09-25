-- Temporary debug RPC, same pattern as 20260925000001 (and the earlier
-- 20260709000002, already dropped) — lists actual storage.objects rows for
-- a given bucket, bypassing RLS via SECURITY DEFINER, to see the real
-- stored path/casing regardless of the caller's auth role. Investigating a
-- baker report that the native app's logo sync never finds an
-- already-live logo. Dropped again in a follow-up migration once used.

CREATE OR REPLACE FUNCTION public.debug_list_bucket_objects(p_bucket text)
RETURNS TABLE(name text, created_at timestamptz, updated_at timestamptz, size bigint)
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT o.name, o.created_at, o.updated_at,
           (o.metadata->>'size')::bigint
    FROM storage.objects o
    WHERE o.bucket_id = p_bucket
    ORDER BY o.name;
$$;

GRANT EXECUTE ON FUNCTION public.debug_list_bucket_objects(text) TO anon, authenticated;
