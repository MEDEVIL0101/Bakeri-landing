-- File-download link cards — a third baker_links target_type alongside
-- 'url' and 'product'. For vendors who hand every customer the same
-- document (a standard contract, an order agreement) to fill in and email
-- back: upload it once, label it, and the storefront renders a download
-- button. Deliberately NOT a lead magnet — no email gate, no listing row,
-- the file is simply public like any other link.
--
-- The row's existing `url` column holds the file's public storage URL, so
-- get_baker_web_profile_by_slug/by_id need no change (they already select
-- url + target_type) — nothing to diff against, no risk of dropping columns.

ALTER TABLE public.baker_links DROP CONSTRAINT IF EXISTS baker_links_target_type_check;
ALTER TABLE public.baker_links
    ADD CONSTRAINT baker_links_target_type_check CHECK (target_type IN ('url', 'product', 'file'));

COMMENT ON COLUMN public.baker_links.target_type IS
    'url (default, navigates to .url), product (opens linked_listing_id''s detail/add-to-cart sheet), or file (.url is a public storefront-files object, rendered as a download button).';

-- Public read (same as link-card-images), baker-scoped write via the
-- {user_id}/... folder convention. Objects are stored at
-- {user_id}/{link_id}/{filename} so the original filename survives into
-- the customer's download.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'storefront-files',
  'storefront-files',
  true,
  26214400,
  ARRAY[
    'application/pdf',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.oasis.opendocument.text',
    'application/rtf',
    'text/plain',
    'image/jpeg', 'image/png', 'image/heic', 'image/webp'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY "baker_manage_own_storefront_files"
ON storage.objects FOR ALL
USING (
  bucket_id = 'storefront-files'
  AND auth.uid() IS NOT NULL
  AND (storage.foldername(name))[1] = auth.uid()::text
)
WITH CHECK (
  bucket_id = 'storefront-files'
  AND auth.uid() IS NOT NULL
  AND (storage.foldername(name))[1] = auth.uid()::text
);
