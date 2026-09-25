-- Drops the two temporary debug RPCs from 20260925000001 and 20260925000002,
-- both used and no longer needed — same cleanup pattern as
-- 20260709000004_drop_debug_storage_policies_rpc.sql.

DROP FUNCTION IF EXISTS public.debug_list_storage_policies();
DROP FUNCTION IF EXISTS public.debug_list_bucket_objects(text);
