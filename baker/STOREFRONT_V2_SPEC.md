# Storefront v2: "Profile layout" spec

The base design is the Claude Design handoff at
`~/Desktop/design_handoff_bakeri_storefront 2/` (its README is the
visual spec). Treat the handoff as correct **except where this document
overrides it**. Decisions agreed with Harvey on 2026-10-02.

## Shape of the page

A centred column on the baker's background. The logo and shop name sit
directly on the background; every other section is a white card (see
"Colours" for overrides). Compact mode applies when the container is under
640px wide, with the token table from the handoff README.

Order:

1. **Profile top**: pinned first, not reorderable.
2. **Content blocks**: reorderable by the baker (`storefront_block_layout`),
   each one its own card.
3. **Footer**: pinned last.
4. **Sticky cart bar**: shown once the cart has items.

### Content blocks

| Block | Default title | Contents |
|---|---|---|
| Menu | "Shop my Menu" | All food listings (ready-now, pre-order, custom). Filter chips if 2+ kinds/categories. |
| Products | "Shop my Products" | Physical products and digital downloads in one card (handoff "Shop" card, downloads as the sub-list). |
| Form | (listing name) | Form takeover only; see below. |
| Links | "More from {first name}" | Baker's plain/rich/photo link cards. |
| Lead magnet | "Free download" | Free file in exchange for an email (`menu_items.is_lead_magnet`). Tint card. |
| Email capture | (heading) | Voluntary "join the mailing list". Inline or popup as today. |
| About | "About the baker" | Handoff About card. |
| Before you order | "Before you order" | Policies + FAQ as `<details>` accordions, plus pickup hours. |

- **Every card title can be renamed** by the baker. The default is shown
  when unset.
- **Single-item treatment:** any card that ends up with exactly one item
  (Menu, Products, …) renders the large **feature layout** (image + details
  side by side) instead of a one-tile grid, whatever the item's kind. This
  stops a lone tile leaving most of the row empty.
- Cards with no content disappear completely (current behaviour).
- **No favourites/hearts.** Drop them from the handoff.
- **No dark mode.** The storefront is always light.

### Profile top (the new site nav)

Logo, shop name, then the intro card: location, tagline, stacked nav
buttons, social links.

- The **nav buttons are the site menu.** They follow the blocks, **in the same order as the blocks** (not reorderable on their
  own). To change the order, a baker reorders the blocks.
- **Default nav set:** Menu, Products, Links, Before you order (whichever
  are visible) plus the Form block when takeover is on. About, Lead magnet
  and Email capture get no nav button unless the baker turns one on.
- A baker can **hide any nav button** while keeping its block on the page.
- Each nav button's **label is editable** (e.g. a one-item custom cookie
  baker renames "Shop my Menu" → "Order custom cookies"). It defaults to
  the block's title.
- The first button is solid accent; the rest are outlined (as in the handoff).
  Tapping one smooth-scrolls to its card.
- Social links sit at the bottom of this card.

### Links block ("More from…")

- Holds the baker's extra links (`baker_links`).
- **Each link has its own independent style:** plain pill (same look as
  the nav buttons), rich card, or photo card (existing `baker_links.style`).
- **Stroke / glow / shake apply to the outside of individual link cards**,
  not to the section card (existing `outline_style`, `outline_color`,
  `shake`).

### Form takeover

`profiles.storefront_listing_id` set ⇒ the form **replaces the Menu
block** (it renders in-page as its own card, in Menu's position). Every
other block stays. The old `location.replace()` to `custom-order.html` is
removed from the storefront; `custom-order.html` stays for click-through
custom listings.

## Colours

- Everything defaults to the baker's selected theme (`selected_theme` via
  theme.js). The handoff's `accent` / `accent-600` / `ink` / `tint` are
  derived from the theme when the baker hasn't overridden them.
- The baker can override colours with a colour wheel / custom colours. **Per
  card**, these are editable: **background, title, buttons, stroke
  colour, glow colour.**
- The baker's theme defaults are re-derived whenever they change theme;
  explicit overrides persist.

## Background

- **Default:** the selected theme's background colour + pattern/texture
  (today's `background_pattern`).
- **Uploaded image, full screen:** covers the page.
- **Uploaded image, top with fade:** drawn full-width at the top and fading
  into a solid base colour (handoff "photo-with-fade"). **The top image
  always fades;** there's no un-faded top option.
  - The fade/base colour defaults to the theme background. The baker can set
    any colour.
- **Theme background (no photo) is always full width** — the theme's colour
  and pattern fill the whole screen, no centred panel.
- **Photo backgrounds are framed on wide screens:** the photo / fade sits in a panel
  50px wider than the card column on each side, full page height, with a soft
  edge shadow. Outside the panel the page is the plain base colour (the baker's
  chosen background colour, else the theme background). Below ~1180px the panel
  is simply full width.
- v1: one uploaded image, cropped/scaled per screen size. Separate
  desktop/mobile images come later.
- Shop name colour/shadow adapts to light vs dark backgrounds (handoff
  rules).

## Photo cropping (focal points)

Photos are cropped to fit their boxes (cover), which by default centres the
crop: on a portrait of a person that's their torso or knees.

- **Automatic (built):** a portrait-shaped photo is anchored toward its upper
  part (faces); landscape/square photos stay centred. Applies to the About
  photo, logo, item tiles, single-item feature, downloads, item sheet, link
  card images and background photos (a faded top image stays pinned to its top
  edge, since that's what fades).
- **Baker-set focal point (builder phase):** "tap the subject" on any photo,
  stored as `{x, y}` in % and used as the crop centre everywhere that photo
  shows. The page already honours it, so the builder only needs to save it:
  `storefront_design.focus.about / .logo / .items[listingId]`,
  `background.focus`, `links[linkId].focus` (the builder sets these).

## Where v2 settings are stored

Everything lives in ONE new column, `profiles.storefront_design` (jsonb,
migration `20261003000001_storefront_design.sql`), which today's page and
today's App Store app never read:

- `blocks` — the v2 card list: `{type, hidden, title, nav, nav_label,
  colors{background,title,button}, parts_hidden[], listing_id, heading, body}`
  with types `leadMagnet, menu, products, links, about, info, emailCapture`.
  When present the page uses it outright. When it's absent, the page derives the
  cards from the shared v1 `storefront_block_layout`.
- `colors{accent, ink, tint}`, `display_font`, `corners`,
  `background{mode, color, focus}`, `identity.colors`,
  `focus{about, logo, items{listingId}}`, `links{linkId: {outline_color, focus}}`.

v2 types are deliberately NOT written into `storefront_block_layout`: every
shipped app build decodes that column strictly, so an unknown type there would
break profile loading on older builds.

## Builder (iOS)

Built behind a developer switch that exists only in Debug builds (the "v2"
pill in the Storefront toolbar). The canvas loads
`next.html?preview=1&builder=2` from a local Mac server or bakeriapp.com; the
page then reports one v2 card per tap, wherever in the card the tap lands.
Every card (profile and order form included) asks one question: **Edit Style**
or **Edit Content**.
- **Style**: show/hide, top-menu button (label, colours, border, shake), card
  colours, parts shown, photo focus (the profile card adds per-button styles;
  Links points to each link's own colours).
- **Content**: card title, lead magnet file/heading/body, capture picture,
  and buttons through to the existing content editors (listings, links, About,
  policies & FAQ, hours, signup text, profile details, order form).

A tap on the page background opens the Design sheet. The
Design sheet covers site colours, heading font, corners and background; the
Cards list handles reorder and hide.

## Rollout

- Build as **`baker/next.html`** next to the live `index.html`. Don't
  index it or link to it. Preview it with `/baker/next.html?slug=<slug>`.
  The live sites must not change until launch.
- Database changes are **additive only** (new columns with defaults), so
  the live page keeps working the same.
- **Launch is a hard cutover for all bakers** (no per-baker flag):
  1. `index.html` → `index-legacy.html` (rollback), `next.html` →
     `index.html`.
  2. Data migration: each baker's existing header/hero image becomes their
     "top with fade" background.
  3. Purge the Cloudflare cache.
- **Builder bridge compatibility:** installed iOS builds load the live
  `index.html?preview=1` (`BuilderWebView`, `BuilderShellCache`) and
  depend on `__bakeriRenderPreview`, the select/rects messages and the block
  container IDs mirrored in `BuilderEditHints.containerIDs`. The new page
  keeps that contract compatible, or the iOS builder update ships at the same time.
- The iOS builder controls (colours, backgrounds, renaming, nav labels) are a
  **separate phase after the web page**.
