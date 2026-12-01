import { useEffect, useRef, useState, type ReactNode } from 'react';
import { Link as RouterLink } from 'react-router-dom';
import { SortableList } from '../../components/Sortable';
import { ImageCropModal } from '../../components/ImageCropModal';
import { Button, ErrorBanner, Field, Input, Select, Textarea, Toggle } from '../../components/ui';
import { compressImage } from '../../lib/menu';
import { callFunction } from '../../lib/api';
import { STORAGE_PUBLIC_URL } from '../../lib/supabase';
import { up } from '../../lib/format';
import {
  BLOCK_LABELS, PATTERNS, SOCIAL_PLATFORMS, THEMES, WEEK_DAYS, blobToDataURL, newFAQ, newLink, uploadBuilderImage,
  type Link, type LinkDesign, type StorefrontData, type StorefrontDraft,
} from '../../lib/storefront';

export interface EditorProps {
  draft: StorefrontDraft;
  set: (patch: Partial<StorefrontDraft>) => void;
  data: StorefrontData;
  userId: string;
  v2: boolean;
}

export function Section({ title, hint, children }: { title: string; hint?: ReactNode; children: ReactNode }) {
  return (
    <div className="ed-section">
      <h3 className="ed-title">{title}</h3>
      {hint && <p className="small muted">{hint}</p>}
      {children}
    </div>
  );
}

function storageURL(bucket: string, userId: string, file: string, updatedAt: string) {
  return `${STORAGE_PUBLIC_URL}/${bucket}/${up(userId)}/${file}?v=${Date.parse(updatedAt) || 0}`;
}

/** Click-to-replace photo. `value` is a data: URL (new) or the live URL. */
export function PhotoPicker({ label, value, onPick, maxSide = 2000, round, crop }: {
  label: string; value: string | null; onPick: (blob: Blob) => Promise<void> | void; maxSide?: number; round?: boolean;
  /** Open the position/zoom editor after picking (logo — same as iOS LogoEditorSheet). */
  crop?: boolean;
}) {
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [broken, setBroken] = useState(false);
  // The full picked image, kept so "Adjust" can re-crop from the original
  // rather than from the already-cropped circle.
  const [source, setSource] = useState<string | null>(null);
  const [cropping, setCropping] = useState(false);
  useEffect(() => () => { if (source) URL.revokeObjectURL(source); }, [source]);
  return (
    <div className="field">
      <span className="field-label">{label}</span>
      <label className={`photo-pick ${round ? 'round' : ''}`}>
        {value && !broken ? <img src={value} alt="" onError={() => setBroken(true)} /> : <span className="muted small">{busy ? 'Uploading…' : 'Choose a photo'}</span>}
        <input type="file" accept="image/*" hidden onChange={async (e) => {
          const f = e.target.files?.[0];
          e.target.value = '';
          if (!f) return;
          setBusy(true); setErr(null);
          try {
            if (crop) {
              setSource(URL.createObjectURL(await compressImage(f, 2400, 0.9)));
              setCropping(true);
            } else {
              await onPick(await compressImage(f, maxSide, 0.82)); setBroken(false);
            }
          } catch (x: any) { setErr(x.message); } finally { setBusy(false); }
        }} />
      </label>
      {crop && (
        <span className="small">
          {source && <button type="button" className="link-btn" onClick={() => setCropping(true)}>Adjust position &amp; size</button>}
          {!source && value && !broken && <span className="muted">Choose a photo to position and resize it.</span>}
        </span>
      )}
      {cropping && source && (
        <ImageCropModal
          src={source}
          title={`Position ${label.toLowerCase()}`}
          onCancel={() => setCropping(false)}
          onSave={async (blob) => { await onPick(blob); setBroken(false); setCropping(false); }}
        />
      )}
      {err && <span className="field-error">{err}</span>}
    </div>
  );
}

// ── Profile ───────────────────────────────────────────────────────────────

export function ProfileEditor({ draft, set, data, userId }: EditorProps) {
  const pickImage = (key: 'logo' | 'header') => async (blob: Blob) =>
    set({ images: { ...draft.images, [key]: await blobToDataURL(blob) } });
  // No header photo here any more (2026-11-01): the background photo is set
  // in Site design → Background, and a second header picker here was
  // confusing and didn't show once a background photo was chosen.
  return (
    <>
      <Section title="Logo">
        <PhotoPicker label="Logo" round crop maxSide={800} value={draft.images.logo ?? storageURL('business-logos', userId, 'logo.jpg', data.updatedAt)} onPick={pickImage('logo')} />
      </Section>
      <Section title="Your business">
        <Field label="Business name"><Input value={draft.business_name} onChange={(e) => set({ business_name: e.target.value })} /></Field>
        <Field label="Location" hint="Shown under your name, e.g. “Calgary, AB”. Leave blank to show your pickup neighbourhood or city."><Input value={draft.location} onChange={(e) => set({ location: e.target.value })} /></Field>
        <Field label="Short bio"><Textarea rows={3} value={draft.bio} onChange={(e) => set({ bio: e.target.value })} /></Field>
      </Section>
      <SocialEditor draft={draft} set={set} />
    </>
  );
}

/** SocialPlatform.detect / next.html socialPlatform(): the network a URL points at. */
function platformFromURL(raw: string): string | null {
  if (/^mailto:/i.test(raw.trim())) return 'Email';
  let host: string;
  try { host = new URL(/^https?:\/\//i.test(raw.trim()) ? raw.trim() : `https://${raw.trim()}`).hostname.toLowerCase(); } catch { return null; }
  const h = host.replace(/^www\./, '');
  if (h.includes('instagram')) return 'Instagram';
  if (h.includes('tiktok')) return 'TikTok';
  if (h.includes('facebook')) return 'Facebook';
  if (h === 'x.com' || h.includes('twitter')) return 'X';
  if (h.includes('pinterest')) return 'Pinterest';
  if (h.includes('linkedin')) return 'LinkedIn';
  if (h.includes('whatsapp') || h === 'wa.me') return 'WhatsApp';
  return null;
}

function SocialEditor({ draft, set }: Pick<EditorProps, 'draft' | 'set'>) {
  const isSocial = (l: Link) => l.section.trim().toLowerCase() === 'social';
  // By label or by the URL's host, like the app (WebShopSheet matchesPlatform)
  // — a link added in the app can carry any label, and the site picks its
  // icon from the URL alone.
  const matches = (l: Link, p: string) => isSocial(l) && (l.label.trim().toLowerCase() === p.toLowerCase() || platformFromURL(l.url) === p);
  // Email is typed as a plain address and saved as mailto: — the site shows
  // it as an envelope that opens the customer's mail app.
  const urlFor = (p: string) => {
    const url = draft.links.find((l) => matches(l, p))?.url ?? '';
    return p === 'Email' ? url.replace(/^mailto:/i, '') : url;
  };
  function setURL(platform: string, typed: string) {
    const url = platform === 'Email' && typed.trim() && !/^mailto:/i.test(typed.trim()) ? `mailto:${typed.trim()}` : typed;
    const links = [...draft.links];
    const i = links.findIndex((l) => matches(l, platform));
    if (i >= 0) {
      if (url.trim()) links[i] = { ...links[i], url, label: platform };
      else links.splice(i, 1);
    } else if (url.trim()) {
      links.push({ ...newLink('Social'), label: platform, url });
    }
    set({ links });
  }
  return (
    <Section title="Social links" hint="Shown as icons under your name. Paste a link (or your email address) to show it.">
      {SOCIAL_PLATFORMS.map((p) => (
        <Field key={p} label={p}>{p === 'Email'
          ? <Input type="email" placeholder="you@example.com" value={urlFor(p)} onChange={(e) => setURL(p, e.target.value)} />
          : <Input type="url" placeholder="https://" value={urlFor(p)} onChange={(e) => setURL(p, e.target.value)} />}</Field>
      ))}
    </Section>
  );
}

// ── Theme ─────────────────────────────────────────────────────────────────

export function ThemeEditor({ draft, set }: EditorProps) {
  return (
    <Section title="Theme" hint="Colours and pattern for your storefront (also used in the Bakeri app).">
      <div className="choice-grid">
        {THEMES.map((t) => (
          <button key={t} type="button" className={`choice ${draft.selected_theme === t ? 'active' : ''}`} onClick={() => set({ selected_theme: t })}>{t}</button>
        ))}
      </div>
      <Field label="Background pattern">
        <Select value={draft.background_pattern} onChange={(e) => set({ background_pattern: e.target.value })}>
          {PATTERNS.map((p) => <option key={p}>{p}</option>)}
        </Select>
      </Field>
    </Section>
  );
}

export function ListingsInfo({ kind }: { kind: 'menu' | 'physical' | 'digital' | 'form' }) {
  const text = {
    menu: 'Your menu shows every food item listed on your storefront.',
    physical: 'Shows products you ship or deliver.',
    digital: 'Shows your digital downloads.',
    form: 'Your storefront is showing a custom-order form instead of a menu.',
  }[kind];
  return (
    <Section title={kind === 'form' ? 'Custom order form' : BLOCK_LABELS[kind]} hint={text}>
      <RouterLink to="/menu" className="btn btn-secondary">Manage in Menu &amp; Listings</RouterLink>
    </Section>
  );
}

// ── Links ─────────────────────────────────────────────────────────────────

export function LinksEditor({ draft, set, data, userId, v2 }: EditorProps) {
  const isSocial = (l: Link) => l.section.trim().toLowerCase() === 'social';
  const others = draft.links.filter((l) => !isSocial(l));
  const sections = [...new Set(others.map((l) => l.section).filter(Boolean))];
  const [open, setOpen] = useState<string | null>(null);

  // Reads the latest links, not this render's: a link preview lands a
  // second or two after the vendor typed the URL, and must not undo
  // whatever they changed in between.
  const linksRef = useRef(draft.links);
  linksRef.current = draft.links;
  function update(id: string, patch: Partial<Link>) {
    const next = linksRef.current.map((l) => (l.id === id ? { ...l, ...patch } : l));
    linksRef.current = next;
    set({ links: next });
  }
  function reorder(next: Link[]) {
    set({ links: [...draft.links.filter(isSocial), ...next] });
  }
  function add() {
    const l = newLink(sections[0] ?? 'My Links');
    set({ links: [...draft.links, l] });
    setOpen(l.id);
  }

  return (
    <Section title="Links" hint="Buttons and cards linking to your other pages, products or anything else. Social icons live under Profile.">
      {others.length === 0 && <p className="small muted">No links yet.</p>}
      <SortableList items={others} keyOf={(l) => l.id} onReorder={reorder} className="block-list" itemClassName={() => 'link-item'}
        renderRow={(l, handle) => (
          <>
            <div className="link-head">
              {handle}
              <button type="button" className="grow link-btn left" onClick={() => setOpen(open === l.id ? null : l.id)}>
                <span className="row-title">{l.label || 'Untitled link'}</span>
                <span className="row-sub">{l.target_type === 'product' ? `Product · ${data.menuItems.find((m) => m.id === l.linked_listing_id)?.name ?? 'choose one'}` : l.url || 'No link yet'}</span>
              </button>
              <button type="button" className="icon-btn sm" aria-label="Remove link" onClick={() => set({ links: draft.links.filter((x) => x.id !== l.id) })}>×</button>
            </div>
            {open === l.id && <LinkForm link={l} sections={sections} update={(p) => update(l.id, p)} data={data} userId={userId} v2={v2} draft={draft} set={set} />}
          </>
        )} />
      <Button type="button" variant="secondary" onClick={add}>+ Add a link</Button>
    </Section>
  );
}

function LinkForm({ link, sections, update, data, userId, v2, draft, set }: {
  link: Link; sections: string[]; update: (p: Partial<Link>) => void; data: StorefrontData; userId: string; v2: boolean;
  draft: StorefrontDraft; set: EditorProps['set'];
}) {
  const [err, setErr] = useState<string | null>(null);
  const [fetchingPreview, setFetchingPreview] = useState(false);
  const lastPreviewed = useRef<string | null>(null);
  const designKey = link.id.toLowerCase();

  // Like Instagram: a pasted web link brings its own preview picture (the
  // page's og:image, copied into our storage by link-preview). Only while
  // the card has no photo — never over one the vendor chose.
  async function grabPreview(raw?: string) {
    const url = (raw ?? link.url).trim();
    if (link.target_type !== 'url' || link.image_url || !url || url === lastPreviewed.current) return;
    if (!/^(https?:\/\/)?[^\s/]+\.[^\s]+/i.test(url)) return;
    lastPreviewed.current = url;
    setFetchingPreview(true);
    try {
      const res = await callFunction<{ image_url: string | null; title: string | null }>('link-preview', { url });
      const patch: Partial<Link> = {};
      if (res.image_url) patch.image_url = res.image_url;
      if (res.title && !link.label.trim()) patch.label = res.title;
      if (Object.keys(patch).length) update(patch);
    } catch { /* no preview is fine — they can still add a photo */ }
    finally { setFetchingPreview(false); }
  }
  const ld: LinkDesign = draft.storefront_design?.links?.[designKey] ?? {};
  function setLd(patch: Partial<LinkDesign>) {
    const design = draft.storefront_design ?? {};
    const next = { ...ld, ...patch };
    (Object.keys(next) as (keyof LinkDesign)[]).forEach((k) => { if (next[k] === undefined || next[k] === '') delete next[k]; });
    set({ storefront_design: { ...design, links: { ...(design.links ?? {}), [designKey]: next } } });
  }
  return (
    <div className="link-form">
      <Field label="Button text"><Input value={link.label} onChange={(e) => update({ label: e.target.value })} /></Field>
      <Field label="Goes to">
        <Select value={link.target_type === 'file' ? 'url' : link.target_type} onChange={(e) => update({ target_type: e.target.value as Link['target_type'] })}>
          <option value="url">A web link</option>
          {(data.menuItems.length > 0 || link.target_type === 'product') && <option value="product">One of my listings</option>}
        </Select>
      </Field>
      {link.target_type === 'product' ? (
        <Field label="Listing">
          <Select value={link.linked_listing_id ?? ''} onChange={(e) => update({ linked_listing_id: e.target.value || null })}>
            <option value="">Choose…</option>
            {data.menuItems.map((m) => <option key={m.id} value={m.id}>{m.name}{m.is_listed_in_marketplace ? '' : ' (not listed)'}</option>)}
          </Select>
        </Field>
      ) : (
        <Field label="Link" hint={fetchingPreview ? 'Getting the link’s picture…' : undefined}>
          <Input type="url" placeholder="https://" value={link.url} onChange={(e) => update({ url: e.target.value })}
            onBlur={() => grabPreview()} onPaste={(e) => grabPreview(e.clipboardData.getData('text'))} />
        </Field>
      )}
      <Field label="Group" hint="Links with the same group appear together; a group of 3 or more becomes a tile that opens it.">
        <Input list="link-sections" value={link.section} onChange={(e) => update({ section: e.target.value })} />
        <datalist id="link-sections">{[...new Set(['My Links', ...sections])].map((s) => <option key={s} value={s} />)}</datalist>
      </Field>
      <Field label="Style">
        <Select value={link.style} onChange={(e) => update({ style: e.target.value as Link['style'] })}>
          <option value="list">Button</option>
          <option value="photoCard">Row with photo</option>
          <option value="richCard">Featured (large, at the top)</option>
        </Select>
      </Field>
      {link.style !== 'list' && (
        <>
          <Field label="Short description (optional)"><Textarea rows={2} maxLength={300} value={link.subtitle ?? ''} onChange={(e) => update({ subtitle: e.target.value })} /></Field>
          <Field label="Button text (optional)" hint="e.g. Get My Guide. A product link also shows its price, or FREE.">
            <Input maxLength={40} value={link.button_label ?? ''} onChange={(e) => update({ button_label: e.target.value })} />
          </Field>
        </>
      )}
      {link.style !== 'list' && (
        <PhotoPicker label="Card photo" maxSide={1600} value={link.image_url}
          onPick={async (blob) => { try { update({ image_url: await uploadBuilderImage(userId, blob) }); } catch (e: any) { setErr(e.message); } }} />
      )}
      <Field label="Outline">
        <Select value={link.outline_style} onChange={(e) => update({ outline_style: e.target.value as Link['outline_style'] })}>
          <option value="none">None</option><option value="border">Border</option><option value="glow">Glow</option>
        </Select>
      </Field>
      <Toggle checked={link.shake} onChange={(v) => update({ shake: v })} label="Shake to draw attention" />
      {v2 && (
        <>
          <p className="small muted">Styling (border and glow work independently):</p>
          <div className="grid-2">
            <ColorField label="Button colour" value={ld.background} onChange={(v) => setLd({ background: v })} />
            <ColorField label="Text colour" value={ld.text} onChange={(v) => setLd({ text: v })} />
          </div>
          <Toggle checked={!!ld.border} onChange={(v) => setLd({ border: v || undefined })} label="Border" />
          {ld.border && <ColorField label="Border colour" value={ld.border_color} onChange={(v) => setLd({ border_color: v })} />}
          <Toggle checked={!!ld.glow} onChange={(v) => setLd({ glow: v || undefined })} label="Glow" />
          {ld.glow && <ColorField label="Glow colour" value={ld.glow_color} onChange={(v) => setLd({ glow_color: v })} />}
        </>
      )}
      {err && <ErrorBanner message={err} />}
    </div>
  );
}

/** An unset field's picker starts here. Not black or white: a colour input
 *  only reports a change, so if it started on black, picking black (the most
 *  common title colour) did nothing (2026-11-19). */
const UNSET_SWATCH = '#808080';

/** Optional colour: empty means "use the theme". The whole row opens the picker. */
export function ColorField({ label, value, onChange }: { label: string; value?: string; onChange: (v: string | undefined) => void }) {
  return (
    <div className="field">
      <label className="color-row">
        <input type="color" value={value ?? UNSET_SWATCH} onChange={(e) => onChange(e.target.value)} aria-label={label} className={value ? '' : 'unset'} />
        <span className="grow">
          <span className="field-label">{label}</span>
          <span className="small muted">{value ?? 'Theme — click to choose'}</span>
        </span>
        {value && <button type="button" className="link-btn small" onClick={(e) => { e.preventDefault(); onChange(undefined); }}>Reset</button>}
      </label>
    </div>
  );
}

// ── About / FAQ / Policies / Hours ────────────────────────────────────────

export function AboutEditor({ draft, set, data, userId }: EditorProps) {
  return (
    <Section title="About">
      <PhotoPicker label="Portrait" value={draft.images.portrait ?? storageURL('baker-portraits', userId, 'portrait.jpg', data.updatedAt)}
        onPick={async (blob) => set({ images: { ...draft.images, portrait: await blobToDataURL(blob) } })} />
      <Field label="Heading"><Input value={draft.about_heading} placeholder={`Meet ${data.firstName}`} onChange={(e) => set({ about_heading: e.target.value })} /></Field>
      <Field label="Your story"><Textarea rows={10} value={draft.about_story} onChange={(e) => set({ about_story: e.target.value })} /></Field>
    </Section>
  );
}

export function FAQEditor({ draft, set }: EditorProps) {
  const upd = (id: string, p: Partial<{ question: string; answer: string }>) => set({ faqs: draft.faqs.map((f) => (f.id === id ? { ...f, ...p } : f)) });
  return (
    <Section title="FAQ" hint="Answer the questions customers ask most.">
      {draft.faqs.map((f) => (
        <div key={f.id} className="faq-edit">
          <div className="link-head">
            <Input className="grow" placeholder="Question" value={f.question} onChange={(e) => upd(f.id, { question: e.target.value })} />
            <button type="button" className="icon-btn sm" aria-label="Remove question" onClick={() => set({ faqs: draft.faqs.filter((x) => x.id !== f.id) })}>×</button>
          </div>
          <Textarea rows={3} placeholder="Answer" value={f.answer} onChange={(e) => upd(f.id, { answer: e.target.value })} />
        </div>
      ))}
      <Button type="button" variant="secondary" onClick={() => set({ faqs: [...draft.faqs, newFAQ()] })}>+ Add a question</Button>
    </Section>
  );
}

export function PoliciesEditor({ draft, set }: EditorProps) {
  return (
    <Section title="Store policies" hint="Deposits, cancellations, allergens, refunds — anything customers should know.">
      <Textarea rows={14} value={draft.store_policies} onChange={(e) => set({ store_policies: e.target.value })} />
    </Section>
  );
}

const DAY_NAMES: Record<string, string> = { mon: 'Monday', tue: 'Tuesday', wed: 'Wednesday', thu: 'Thursday', fri: 'Friday', sat: 'Saturday', sun: 'Sunday' };

export function HoursEditor({ draft, set }: EditorProps) {
  const h = draft.pickup_hours_json;
  const setDay = (d: keyof typeof h, p: Partial<(typeof h)['mon']>) => set({ pickup_hours_json: { ...h, [d]: { ...h[d], ...p } } });
  return (
    <Section title="Pickup hours">
      <div className="hours">
        {WEEK_DAYS.map((d) => (
          <div key={d} className="hours-row">
            <label className="check"><input type="checkbox" checked={!h[d].closed} onChange={(e) => setDay(d, { closed: !e.target.checked })} />{DAY_NAMES[d]}</label>
            {h[d].closed ? <span className="muted small">Closed</span> : (
              <span className="hours-times">
                <Input type="time" value={h[d].open} onChange={(e) => setDay(d, { open: e.target.value })} />
                <span>–</span>
                <Input type="time" value={h[d].close} onChange={(e) => setDay(d, { close: e.target.value })} />
              </span>
            )}
          </div>
        ))}
      </div>
      <Field label="Neighbourhood" hint="Shown instead of your full address until someone orders."><Input value={draft.neighbourhood} onChange={(e) => set({ neighbourhood: e.target.value })} /></Field>
      <Field label="Pickup note"><Textarea rows={3} value={draft.pickup_note} onChange={(e) => set({ pickup_note: e.target.value })} placeholder="Porch pickup, ring the bell" /></Field>
    </Section>
  );
}

// ── Mailing list ──────────────────────────────────────────────────────────

export function MailingEditor({ draft, set, data }: EditorProps) {
  const downloads = data.menuItems.filter((m) => m.listing_kind === 'digital');
  return (
    <Section title="Mailing list signup" hint="Collect emails right on your storefront. Signups appear under Customers.">
      <Field label="Heading"><Input value={draft.email_capture_heading} placeholder="Join my list" onChange={(e) => set({ email_capture_heading: e.target.value })} /></Field>
      <Field label="Message"><Textarea rows={3} value={draft.email_capture_body} placeholder="Be first to hear about new drops." onChange={(e) => set({ email_capture_body: e.target.value })} /></Field>
      <Field label="Show it as">
        <Select value={draft.email_capture_display_style} onChange={(e) => set({ email_capture_display_style: e.target.value as 'inline' | 'popup' })}>
          <option value="inline">A section on the page</option>
          <option value="popup">A popup</option>
        </Select>
      </Field>
      <Field label="Free download for signing up (optional)" hint="Turns this into a lead magnet: they get the file when they join.">
        <Select value={draft.email_capture_deliverable_listing_id ?? ''} onChange={(e) => set({ email_capture_deliverable_listing_id: e.target.value || null })}>
          <option value="">None</option>
          {downloads.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}
        </Select>
      </Field>
      <Toggle checked={draft.header_signup_enabled} onChange={(v) => set({ header_signup_enabled: v })} label="Sign-up button at the top of the page" />
      {draft.header_signup_enabled && (
        <Field label="Button text"><Input value={draft.header_signup_label} onChange={(e) => set({ header_signup_label: e.target.value })} /></Field>
      )}
    </Section>
  );
}
