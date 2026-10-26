-- Every order form gets a description: the vendor's welcome blurb, shown at
-- the top of the form above everything else, including the customer's name /
-- email / phone (2026-10-26, Harvey — dippedbyjuliannaa's Google Form opens
-- with a paragraph about location, booking window and late fees). The Google
-- Form / JotForm importer fills it from the source form's own description.
--
-- Readable by the storefront through the existing
-- marketplace_form_public_read policy (listed forms only).

ALTER TABLE public.intake_forms
    ADD COLUMN IF NOT EXISTS description TEXT NOT NULL DEFAULT '';
