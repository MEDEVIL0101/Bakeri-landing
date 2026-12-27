import { useEffect, useMemo, useState, type FormEvent, type ReactNode } from 'react';
import { listingShareURL } from '../../lib/sections';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { useAuth, useUserId } from '../../auth/AuthProvider';
import { Button, Card, ConfirmModal, ErrorBanner, Field, Input, PageHeader, Select, Spinner, Textarea, Toggle, useLoad, useToast } from '../../components/ui';
import {
  LISTING_KINDS, compressImage, deleteMenuItem, listIntakeForms, listMenuItems, menuImageURL, saveMenuItem, variantImageURL,
  type MenuDraft, type MenuItemFull,
  GIFT_MAX, GIFT_MIN, giftAmounts,
} from '../../lib/menu';
import { listRecipes } from '../../lib/data';
import { formatMoney, fromLocalInput, parseNumber, toDateInput, toDateTimeInput } from '../../lib/format';
import type { ListingKind, RelatedItem } from '../../lib/types';
import { isBasic } from '../../lib/plans';
import { blocksFromRow, uploadContentImage } from '../../lib/contentBlocks';
import { loadFeaturedCard, setFeaturedCard } from '../../lib/sections';
import { closeSpace } from '../../lib/courses';
import { ContentBlocksField } from '../../components/ContentBlocksEditor';
import { ListingPhotoFocus } from '../../components/ListingPhotoFocus';
import { ListingPreviewModal } from '../../components/ListingPreviewModal';
import { loadListingFocus, saveListingFocus, type FocusPoint } from '../../lib/storefront';

const WEEKDAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const isFood = (k: ListingKind) => k === 'ready_now' || k === 'preorder' || k === 'custom';

function emptyDraft(kind: ListingKind): MenuDraft {
  return {
    name: '', item_description: '', content_blocks: [], is_course: false, addon_offer: null, related_items: null, is_club: false, club_interval: null, is_gift_card: false, gift_card_amounts: [25, 50, 100], gift_card_allow_custom: true, presale_release: '', presale_order_by: '', sell_limit: null, category: '', unit: 'pieces', price: 0, is_active: true, is_listed: true,
    listing_kind: kind, available_qty_today: 0, lead_days: 2, preorder_mode: 'fixed_dates', preorder_dates: [],
    preorder_weekday: 6, preorder_cutoff: null, delivery_mode: 'default', delivery_fee: 0, accepts_buyer_note: false,
    allergens: '', lead_time_note: '', shipping_fee: 0, intake_form_id: null, recipe_ids: [], recipe_names: [],
    is_assorted_box: false, tiers: [], box_variants: [], has_variants: false, options: [],
    is_storefront_form: false, storefront_intro_title: '', storefront_intro_body: '', use_as_site_body: false,
  };
}

function draftFrom(m: MenuItemFull, profileDelivery: boolean, siteListingId: string | null | undefined): MenuDraft {
  return {
    name: m.name, item_description: m.item_description, content_blocks: blocksFromRow(m.content_blocks), is_course: !!m.is_course,
    addon_offer: m.addon_offer ?? null, related_items: m.related_items ?? null, is_club: !!m.is_club, club_interval: m.club_interval ?? null,
    is_gift_card: !!m.is_gift_card, gift_card_amounts: (m.gift_card_amounts ?? [25, 50, 100]).map(Number), gift_card_allow_custom: m.gift_card_allow_custom ?? true,
    presale_release: m.presale_release_at && Date.parse(m.presale_release_at) > Date.now() ? toDateInput(m.presale_release_at) : '',
    presale_order_by: m.presale_release_at && Date.parse(m.presale_release_at) > Date.now() ? toDateInput(m.presale_order_by) : '',
    sell_limit: m.sell_limit ?? null,
    category: m.category, unit: m.unit, price: m.default_price,
    is_active: m.is_active, is_listed: m.is_listed_in_marketplace, listing_kind: m.listing_kind,
    available_qty_today: m.available_qty_today, lead_days: m.lead_days, preorder_mode: m.preorder_schedule_mode ?? 'fixed_dates',
    preorder_dates: (m.preorder_dates ?? []).map((d) => toDateInput(d)), preorder_weekday: m.preorder_weekday ?? 6,
    preorder_cutoff: m.preorder_order_cutoff_date,
    // Delivery "default" means "follow my storefront setting" — iOS only
    // stores the resolved boolean, so infer the mode back from it.
    delivery_mode: m.is_delivery_available === profileDelivery && !m.delivery_fee ? 'default' : m.is_delivery_available ? 'on' : 'off',
    delivery_fee: m.delivery_fee, accepts_buyer_note: m.accepts_buyer_note, allergens: m.allergens,
    lead_time_note: m.lead_time_note, shipping_fee: m.shipping_fee, intake_form_id: m.intake_form_id,
    recipe_ids: m.recipe_ids?.length ? m.recipe_ids : m.recipe_id ? [m.recipe_id] : [], recipe_names: [],
    is_assorted_box: m.is_assorted_box,
    tiers: m.tiers.map((t) => ({ id: t.id, label: t.label, unit_count: t.unit_count, price: t.price })),
    box_variants: m.boxVariants.map((v) => ({ id: v.id, name: v.name, has_image: v.has_image })),
    has_variants: m.has_variants,
    options: m.listingVariants.map((o) => ({ id: o.id, label: o.label, price: o.price, stock_qty: o.stock_qty, has_image: o.has_image })),
    is_storefront_form: !!m.is_storefront_form,
    storefront_intro_title: m.storefront_intro_title ?? '',
    storefront_intro_body: m.storefront_intro_body ?? '',
    use_as_site_body: !!siteListingId && siteListingId.toLowerCase() === m.id.toLowerCase(),
  };
}

export function MenuItemEditorPage() {
  const { id } = useParams();
  const userId = useUserId();
  const { profile, refreshProfile, plan } = useAuth();
  // Basic plan: custom orders only — the other listing types show as locked.
  const basic = isBasic(plan);
  const navigate = useNavigate();
  const toast = useToast();
  // A link straight to this product on the storefront (opens its item sheet).
  async function copyLink(url: string) {
    try { await navigator.clipboard.writeText(url); toast('Link copied — paste it anywhere to share this product'); }
    catch { window.prompt('Copy this link:', url); }
  }
  const items = useLoad(() => listMenuItems(userId), [userId]);
  const forms = useLoad(() => listIntakeForms(userId), [userId]);
  const recipes = useLoad(() => listRecipes(userId), [userId]);
  const existing = useMemo(() => items.data?.find((m) => m.id === id), [items.data, id]);
  // /menu/new?type=course|club (from Courses / Clubs) skips the type picker.
  const newType = new URLSearchParams(location.search).get('type');

  const [draft, setDraft] = useState<MenuDraft | null>(null);
  const [showPreview, setShowPreview] = useState(false);
  const [image, setImage] = useState<Blob | null>(null);
  const [preview, setPreview] = useState<string | null>(null);
  const [digitalFile, setDigitalFile] = useState<File | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const [newDate, setNewDate] = useState('');
  // Photo focal point (storefront_design.focus.items[id]); `focusDirty`
  // means it changed here and is written on Save.
  const [focus, setFocus] = useState<FocusPoint | null>(null);
  const [focusDirty, setFocusDirty] = useState(false);
  useEffect(() => {
    if (!id) return;
    let live = true;
    loadListingFocus(userId, id).then((p) => { if (live) setFocus(p); }).catch(() => {});
    return () => { live = false; };
  }, [id, userId]);

  useEffect(() => {
    if (!id && !draft && newType === 'course') setDraft({ ...emptyDraft('digital'), is_course: true, category: 'Courses' });
    if (!id && !draft && newType === 'gift_card') setDraft(giftCardDraft());
    if (!id && !draft && newType === 'club') setDraft({ ...emptyDraft('digital'), is_course: true, is_club: true, club_interval: 'month', category: 'Clubs' });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [id, newType]);

  useEffect(() => {
    if (id && existing && !draft) setDraft(draftFrom(existing, !!profile?.delivery_enabled, profile?.storefront_listing_id));
  }, [id, existing, draft, profile?.delivery_enabled, profile?.storefront_listing_id]);

  useEffect(() => () => { if (preview) URL.revokeObjectURL(preview); }, [preview]);

  const categories = useMemo(() => [...new Set((items.data ?? []).map((m) => m.category).filter(Boolean))].sort(), [items.data]);

  if (items.loading) return <div className="page"><Spinner /></div>;
  if (id && !existing) return <div className="page"><ErrorBanner message="Listing not found." /></div>;

  // New listing: pick a type first (iOS NewListingTypeGate).
  if (!draft) {
    return (
      <div className="page">
        <PageHeader back={<Link to="/menu" className="back-link">Products</Link>} title="What are you listing?" />
        <div className="kind-grid">
          {LISTING_KINDS.map((k) => basic && k.kind !== 'custom' ? (
            <LockedKind key={k.kind} icon={KIND_ICONS[k.kind]} title={k.label} />
          ) : (
            <button key={k.kind} className="kind-card" onClick={() => setDraft(emptyDraft(k.kind))}>
              <span className="kind-icon" aria-hidden>{KIND_ICONS[k.kind]}</span>
              <span className="kind-title">{k.label}</span>
              <span className="muted small">{k.description}</span>
            </button>
          ))}
          {basic ? <LockedKind icon={KIND_ICONS.course} title="Course" /> : (
          <button className="kind-card" onClick={() => setDraft({ ...emptyDraft('digital'), is_course: true, category: 'Courses' })}>
            <span className="kind-icon" aria-hidden>{KIND_ICONS.course}</span>
            <span className="kind-title">Course</span>
            <span className="muted small">Video lessons in modules — students get lifetime access</span>
          </button>)}
          {basic ? <LockedKind icon={KIND_ICONS.club} title="Club" /> : (
          <button className="kind-card" onClick={() => setDraft({ ...emptyDraft('digital'), is_course: true, is_club: true, club_interval: 'month', category: 'Clubs' })}>
            <span className="kind-icon" aria-hidden>{KIND_ICONS.club}</span>
            <span className="kind-title">Club</span>
            <span className="muted small">A paid membership to your resources and posts — monthly, yearly or one-time</span>
          </button>)}
          {basic ? <LockedKind icon={KIND_ICONS.gift} title="Gift card" /> : (
          <button className="kind-card" onClick={() => setDraft(giftCardDraft())}>
            <span className="kind-icon" aria-hidden>{KIND_ICONS.gift}</span>
            <span className="kind-title">Gift card</span>
            <span className="muted small">Shoppers buy credit for your shop — for themselves or emailed to someone else</span>
          </button>)}
          <button className="kind-card kind-card-wide" onClick={() => setDraft({ ...emptyDraft('custom'), is_storefront_form: true, use_as_site_body: true })}>
            <span className="kind-icon" aria-hidden>{KIND_ICONS.form}</span>
            <span className="kind-title">Custom Order Form (replaces storefront)</span>
            <span className="muted small">Ideal for vendors who prefer a catering-style order form: your storefront becomes your header, About, and one request form.</span>
          </button>
        </div>
      </div>
    );
  }

  const d = draft;
  const set = <K extends keyof MenuDraft>(k: K, v: MenuDraft[K]) => setDraft({ ...d, [k]: v });
  const kind = d.listing_kind;
  const gift = kind === 'digital' && d.is_gift_card;
  const priced = !d.is_assorted_box && !d.has_variants && !gift;
  const formListing = kind === 'custom' && d.is_storefront_form;

  async function pickImage(file: File | undefined) {
    if (!file) return;
    try {
      const blob = await compressImage(file);
      setImage(blob);
      setPreview(URL.createObjectURL(blob));
      // A new photo starts centred — the old point was for the old photo.
      setFocus(null); setFocusDirty(true);
    } catch (e: any) { setError(e.message); }
  }

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!d.name.trim()) { setError('Give this listing a name.'); return; }
    if (formListing && d.use_as_site_body && !d.intake_form_id) {
      setError('Pick the order form customers will fill in, or turn off “Set as storefront”.');
      return;
    }
    if (d.is_listed && kind === 'custom' && !d.intake_form_id) {
      setError('A custom listing needs an order form before it can be listed. Pick one, or turn off “Show on my storefront” to save it as a draft.');
      return;
    }
    if (gift) {
      const amounts = giftAmounts(d.gift_card_amounts);
      if (d.gift_card_amounts.some((a) => !(a >= GIFT_MIN && a <= GIFT_MAX))) { setError(`Each gift card amount must be from $${GIFT_MIN} to $${GIFT_MAX.toLocaleString()}.`); return; }
      if (!amounts.length && !d.gift_card_allow_custom) { setError('Add at least one amount, or let shoppers enter their own.'); return; }
    }
    if (d.is_listed && kind === 'digital' && !d.is_course && !gift && !digitalFile && !existing?.digital_file_path) {
      setError('Upload the file customers will download, or save this as a draft.');
      return;
    }
    if (d.is_listed && !d.has_variants && (kind === 'ready_now' || kind === 'physical') && d.available_qty_today < 1) {
      setError(`Add at least 1 in stock to list this as ${kind === 'ready_now' ? 'Ready Now' : 'a shipped item'}, or turn off “List on storefront” to save it as a draft.`);
      return;
    }
    if (priced && d.price <= 0 && kind !== 'custom' && d.is_listed) {
      setError('Add a price.');
      return;
    }
    setBusy(true); setError(null);
    try {
      const names = (recipes.data ?? []).filter((r) => d.recipe_ids.includes(r.id)).map((r) => r.name);
      const toSave = formListing ? { ...d, is_listed: d.use_as_site_body } : d;
      const res = await saveMenuItem(userId, { ...toSave, recipe_names: names }, profile, existing, items.data ?? [], image, digitalFile);
      if (focusDirty && res.id) await saveListingFocus(userId, res.id, focus);
      if (formListing) await refreshProfile();
      toast(res.unlistedForNoFulfillment
        ? 'Saved as a draft — add a pickup address in Settings → Shop settings to list food items.'
        : res.hidOthers ? `Saved — your storefront now shows just this form (${res.hidOthers} other listing${res.hidOthers === 1 ? '' : 's'} hidden).` : 'Listing saved', res.unlistedForNoFulfillment ? 'error' : 'ok');
      // A brand-new course goes straight on to adding its lessons.
      navigate(d.is_course && !existing ? `/menu/${res.id}/course` : d.is_club ? '/clubs' : d.is_course ? '/courses' : '/menu');
    } catch (err: any) {
      setError(err.message);
      setBusy(false);
    }
  }

  const imgSrc = preview ?? (existing?.has_image ? menuImageURL(existing) : null);
  const kindLabel = d.is_club ? 'Club' : d.is_course ? 'Course' : LISTING_KINDS.find((k) => k.kind === kind)?.label ?? '';

  const header = (
    <PageHeader
      back={d.is_course ? <Link to={d.is_club ? '/clubs' : '/courses'} className="back-link">{d.is_club ? 'Clubs' : 'Courses'}</Link> : <Link to="/menu" className="back-link">Products</Link>}
      title={id ? d.name || 'Edit listing' : formListing ? 'New custom order form' : `New ${kindLabel.toLowerCase()} listing`}
      subtitle={<span className="kind-pill">{formListing ? 'Custom order form' : kindLabel}</span>}
      actions={<>
        {id && existing && <Button type="button" variant="secondary" onClick={() => setShowPreview(true)}>Preview this listing</Button>}
        {id && existing?.is_listed_in_marketplace && profile?.profile_slug && (
          <Button type="button" variant="secondary" onClick={() => copyLink(listingShareURL(profile.profile_slug!, existing.id))}>Copy link</Button>
        )}
        {id && <Button type="button" variant="ghost" data-role="destructive" onClick={() => setConfirmDelete(true)}>Delete</Button>}
        <Button type="submit" loading={busy}>Save</Button>
      </>}
    />
  );

  const deleteModal = confirmDelete && existing && (
    <ConfirmModal title={`Delete “${existing.name}”?`}
      body={existing.is_club ? 'Every member loses access and their subscriptions are cancelled now, so they stop being charged (no automatic refunds). It’s removed from your storefront and this can’t be undone.'
        : existing.is_course ? 'Everyone who bought it loses access (no automatic refunds). It’s removed from your storefront and this can’t be undone.'
        : 'It’s removed from your storefront and from Bakeri on all your devices. Past orders keep their details.'}
      confirmLabel={existing.is_club ? 'Cancel memberships & delete' : 'Delete listing'} danger
      onClose={() => setConfirmDelete(false)}
      onConfirm={async () => {
        try {
          if (existing.is_course) await closeSpace(existing.id);
          await deleteMenuItem(existing); toast('Deleted'); navigate('/menu');
        } catch (e) { toast((e as Error).message); setConfirmDelete(false); }
      }} />
  );

  // A Custom Order Form collapses to name + intro + form (iOS siteBodySections).
  if (formListing) {
    return (
      <form className="page" onSubmit={submit}>
        {header}{showPreview && id && <ListingPreviewModal listingId={id} onClose={() => setShowPreview(false)} />}
        {error && <ErrorBanner message={error} />}
        <div className="detail-grid">
          <div className="stack-lg">
            <Card title="Form">
              <Field label="Name" hint="For your own reference — customers see the intro and form below."><Input required value={d.name} onChange={(e) => set('name', e.target.value)} placeholder="Custom order request" /></Field>
              <Field label="Order form">
                <div className="btn-row">
                  <Select className="grow" value={d.intake_form_id ?? ''} onChange={(e) => set('intake_form_id', e.target.value || null)}>
                    <option value="">Choose a form…</option>
                    {(forms.data ?? []).map((f) => <option key={f.id} value={f.id}>{f.title || 'Untitled form'}</option>)}
                  </Select>
                  {d.intake_form_id && <Link className="btn btn-ghost" to={`/forms/${d.intake_form_id}`}>Edit form</Link>}
                  <Link className="btn btn-secondary" to="/forms/new">New form</Link>
                </div>
              </Field>
            </Card>
            <Card title="Storefront intro">
              <Field label="Title (optional)"><Input value={d.storefront_intro_title} onChange={(e) => set('storefront_intro_title', e.target.value)} placeholder="Let’s make something special" /></Field>
              <Field label="Text shown above the form (optional)"><Textarea rows={4} value={d.storefront_intro_body} onChange={(e) => set('storefront_intro_body', e.target.value)} placeholder="Fill this out at least 2 weeks before your event date." /></Field>
            </Card>
            <p className="small muted">This is a Custom Order Form — price, availability, allergens and fulfillment don’t apply. Turned on, it shows as a card in your order forms section; turned off, it’s hidden.</p>
          </div>
          <div className="stack-lg">
            <Card title="Storefront">
              <Toggle checked={d.use_as_site_body} onChange={(v) => setDraft({ ...d, use_as_site_body: v, is_listed: v })}
                label="Show on storefront"
                hint={d.use_as_site_body ? 'Your storefront becomes your order forms — other listings are hidden, and any other forms you’ve turned on stack alongside this one.' : 'Hidden — turn on to show this form on your storefront.'} />
            </Card>
            {/* The form's card on the storefront: a thumbnail with a photo,
                text only without one. */}
            <Card title="Card photo (optional)">
              <label className="photo-drop"
                onDragOver={(e) => e.preventDefault()}
                onDrop={(e) => { e.preventDefault(); pickImage(e.dataTransfer.files?.[0]); }}>
                {imgSrc ? <img src={imgSrc} alt="" /> : <span className="photo-empty"><strong>Add a photo</strong><span className="small muted">Click or drop an image here</span></span>}
                <input type="file" accept="image/*" hidden onChange={(e) => pickImage(e.target.files?.[0])} />
              </label>
              <p className="small muted">Shown on this form’s card on your storefront. Without one, the card is text only.</p>
            </Card>
          </div>
        </div>
        {deleteModal}
      </form>
    );
  }

  return (
    <form className="page" onSubmit={submit}>
      {header}{showPreview && id && <ListingPreviewModal listingId={id} onClose={() => setShowPreview(false)} />}
      {error && <ErrorBanner message={error} />}

      <div className="detail-grid">
        <div className="stack-lg">
          <Card title="Details">
            <Field label="Name"><Input required value={d.name} onChange={(e) => set('name', e.target.value)} placeholder={kind === 'digital' ? 'Holiday cookie decorating guide' : 'Brown butter chocolate chip cookies'} /></Field>
            <Field label="Description"><Textarea rows={4} value={d.item_description} onChange={(e) => set('item_description', e.target.value)} placeholder="What makes it special, what’s included, how it’s packaged…" /></Field>
            <div className="grid-2">
              <Field label="Section" hint="Groups listings on your storefront — e.g. Halloween, Gift boxes. Order them under Menu → Sections.">
                <Input list="cats" value={d.category} onChange={(e) => set('category', e.target.value)} placeholder="Cookies, Christmas…" />
                <datalist id="cats">{categories.map((c) => <option key={c} value={c} />)}</datalist>
              </Field>
              {priced && (
                <Field label={kind === 'custom' ? 'Starting price' : d.is_club && d.club_interval ? `Price per ${d.club_interval}` : 'Price'}>
                  <div className="money-input"><span>$</span><Input type="number" min="0" step="0.01" value={d.price || ''} placeholder="0.00" onChange={(e) => set('price', parseNumber(e.target.value))} /></div>
                </Field>
              )}
            </div>
            {isFood(kind) && (
              <Field label="Allergens (optional)"><Input value={d.allergens} onChange={(e) => set('allergens', e.target.value)} placeholder="Wheat, eggs, dairy" /></Field>
            )}
            {isFood(kind) && kind !== 'preorder' && kind !== 'custom' && (
              <Field label="Lead time (optional)"><Input value={d.lead_time_note} onChange={(e) => set('lead_time_note', e.target.value)} placeholder="Order by Thursday for weekend pickup" /></Field>
            )}
          </Card>

          {userId && (
            <Card title={d.is_club ? 'Sales page' : d.is_course ? 'Sales page' : 'Product page'}>
              <p className="small muted" style={{ marginTop: 0 }}>
                {d.is_course
                  ? `What people read before they ${d.is_club ? 'join' : 'buy'}: who it’s for, what’s inside, what they’ll get. The ${d.is_club ? 'library sections' : 'lesson list'} and free previews show below it automatically.`
                  : 'The page customers see when they open this product. Without one, they see the description above.'}
              </p>
              <ContentBlocksField userId={userId} blocks={d.content_blocks} title={d.name || 'Product page'}
                heading={<div className="cb-fs-heading">{d.name || 'Untitled'}</div>}
                onChange={(fn) => setDraft((prev) => (prev ? { ...prev, content_blocks: fn(prev.content_blocks) } : prev))} />
            </Card>
          )}

          {kind === 'ready_now' && !d.has_variants && (
            <Card title="Availability">
              <Field label="Available today" hint="Sells out and hides automatically at 0.">
                <Stepper value={d.available_qty_today} onChange={(v) => set('available_qty_today', v)} />
              </Field>
              {d.is_listed && d.available_qty_today < 1 && <p className="small warn-text">Add at least 1 to post as Ready Now.</p>}
            </Card>
          )}

          {kind === 'preorder' && (
            <Card title="Pre-order schedule">
              <Field label="When is it ready?">
                <div className="seg">
                  <button type="button" className={d.preorder_mode === 'fixed_dates' ? 'active' : ''} onClick={() => set('preorder_mode', 'fixed_dates')}>Specific dates</button>
                  <button type="button" className={d.preorder_mode === 'weekday' ? 'active' : ''} onClick={() => set('preorder_mode', 'weekday')}>Every week</button>
                  <button type="button" className={d.preorder_mode === 'lead_time' ? 'active' : ''} onClick={() => set('preorder_mode', 'lead_time')}>Days after ordering</button>
                </div>
              </Field>
              {d.preorder_mode === 'fixed_dates' && (
                <>
                  <div className="chips">
                    {[...d.preorder_dates].sort().map((dt) => (
                      <span key={dt} className="chip">
                        {new Date(`${dt}T12:00`).toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' })}
                        <button type="button" aria-label="Remove date" onClick={() => set('preorder_dates', d.preorder_dates.filter((x) => x !== dt))}>×</button>
                      </span>
                    ))}
                    {!d.preorder_dates.length && <span className="small muted">No dates yet.</span>}
                  </div>
                  <div className="btn-row">
                    <Input type="date" value={newDate} min={toDateInput(new Date().toISOString())} onChange={(e) => setNewDate(e.target.value)} />
                    <Button type="button" variant="secondary" disabled={!newDate} onClick={() => { if (!d.preorder_dates.includes(newDate)) set('preorder_dates', [...d.preorder_dates, newDate]); setNewDate(''); }}>Add date</Button>
                  </div>
                </>
              )}
              {d.preorder_mode === 'weekday' && (
                <div className="grid-2">
                  <Field label="Ready every">
                    <Select value={d.preorder_weekday} onChange={(e) => set('preorder_weekday', Number(e.target.value))}>
                      {WEEKDAYS.map((w, i) => <option key={w} value={i + 1}>{w}</option>)}
                    </Select>
                  </Field>
                  <Field label="Order-by cutoff">
                    <Input type="datetime-local" value={toDateTimeInput(d.preorder_cutoff)} onChange={(e) => set('preorder_cutoff', e.target.value ? fromLocalInput(e.target.value) : null)} />
                  </Field>
                </div>
              )}
              {d.preorder_mode === 'lead_time' && (
                <Field label="Ready in" hint="Days after the customer orders."><Stepper value={d.lead_days} min={1} max={30} suffix="days" onChange={(v) => set('lead_days', v)} /></Field>
              )}
              {!d.has_variants && (
                <Field label="Available" hint="Total orders accepted for this run. 0 means no limit.">
                  <Stepper value={d.available_qty_today} onChange={(v) => set('available_qty_today', v)} />
                </Field>
              )}
              <Field label="Lead time note (optional)"><Input value={d.lead_time_note} onChange={(e) => set('lead_time_note', e.target.value)} placeholder="Order by Wednesday for Saturday pickup" /></Field>
            </Card>
          )}

          {kind === 'custom' && (
            <Card title="Custom order request">
              <Field label="Order form" hint={forms.data?.length ? 'Customers fill this in to request a quote.' : 'You don’t have any order forms yet.'}>
                <div className="btn-row">
                  <Select className="grow" value={d.intake_form_id ?? ''} onChange={(e) => set('intake_form_id', e.target.value || null)}>
                    <option value="">Choose a form…</option>
                    {(forms.data ?? []).map((f) => <option key={f.id} value={f.id}>{f.title || 'Untitled form'}</option>)}
                  </Select>
                  <Link className="btn btn-secondary" to="/forms/new">New form</Link>
                </div>
              </Field>
              <Field label="Notice needed"><Stepper value={d.lead_days} min={0} max={90} suffix="days" onChange={(v) => set('lead_days', v)} /></Field>
              <Field label="Lead time note (optional)"><Input value={d.lead_time_note} onChange={(e) => set('lead_time_note', e.target.value)} placeholder="Book at least 2 weeks ahead" /></Field>
            </Card>
          )}

          {kind === 'physical' && (
            <Card title="Shipping & stock">
              <div className="grid-2">
                {!d.has_variants && (
                  <Field label="In stock"><Stepper value={d.available_qty_today} onChange={(v) => set('available_qty_today', v)} /></Field>
                )}
                <Field label="Ships in" hint="Days to pack and ship."><Stepper value={d.lead_days} min={1} max={30} suffix="days" onChange={(v) => set('lead_days', v)} /></Field>
                <Field label="Shipping fee" hint="Added to the order at checkout.">
                  <div className="money-input"><span>$</span><Input type="number" min="0" step="0.01" value={d.shipping_fee || ''} placeholder="0.00" onChange={(e) => set('shipping_fee', parseNumber(e.target.value))} /></div>
                </Field>
              </div>
              {d.is_listed && !d.has_variants && d.available_qty_today < 1 && <p className="small warn-text">Add at least 1 to post as Physical.</p>}
              <p className="small muted">Combined-shipping discounts are in <Link to="/shop-settings">Shop settings</Link>.</p>
            </Card>
          )}

          {kind === 'digital' && d.is_course && (
            <>
            {d.is_club && (
              <Card title="Membership">
                <Field label="Billing" hint={d.club_interval ? 'Members are charged automatically and can cancel from their club page. Access ends when they stop paying.' : 'One payment, access for life.'}>
                  <Select value={d.club_interval ?? 'once'} onChange={(e) => set('club_interval', e.target.value === 'once' ? null : e.target.value as 'month' | 'year')}>
                    <option value="month">Monthly</option>
                    <option value="year">Yearly</option>
                    <option value="once">One-time</option>
                  </Select>
                </Field>
              </Card>
            )}
            <Card title={d.is_club ? 'Club content' : 'Course content'}>
              {existing ? (
                <>
                  <p className="small muted">{d.is_club ? 'Sections, posts, videos, files and your members.' : 'Modules, video lessons, files and your students.'}</p>
                  <Link to={`/menu/${existing.id}/course`} className="btn btn-primary"><span>{d.is_club ? 'Edit content & members' : 'Edit lessons & students'}</span></Link>
                </>
              ) : <p className="small muted">Save the {d.is_club ? 'club' : 'course'} first, then add its {d.is_club ? 'sections and posts' : 'modules and lessons'}.</p>}
            </Card>
            </>
          )}

          {gift && <GiftCardAmounts draft={d} onChange={(patch) => setDraft({ ...d, ...patch })} />}

          {kind === 'digital' && !d.is_course && !gift && (
            <Card title="Download file">
              <label className="file-drop">
                <input type="file" hidden onChange={(e) => setDigitalFile(e.target.files?.[0] ?? null)} />
                {digitalFile ? <><strong>{digitalFile.name}</strong><span className="small muted">{Math.round(digitalFile.size / 1024)} KB · click to replace</span></>
                  : existing?.digital_file_path ? <><strong>File attached</strong><span className="small muted">Click to upload a new one</span></>
                    : <><strong>Upload the file customers download</strong><span className="small muted">PDF, PNG, ZIP… up to 100 MB</span></>}
              </label>
            </Card>
          )}

          {(kind === 'digital' || kind === 'physical') && !gift && (() => {
            // Pre-sale — iOS AddEditMenuItemView.presaleSection.
            const verb = kind === 'physical' ? 'Ships' : d.is_course ? 'Opens' : 'Arrives';
            const today = toDateInput(new Date().toISOString());
            return (
              <Card title="Pre-sale">
                <Toggle checked={!!d.presale_release} onChange={(v) => set('presale_release', v ? toDateInput(new Date(Date.now() + 14 * 86400000).toISOString()) : '')}
                  label="Sell as a pre-sale" hint={`Take orders now — it ${verb.toLowerCase()} on the date you pick.`} />
                {d.presale_release && (
                  <>
                    <Field label={`${verb} on`}>
                      <Input type="date" min={today} value={d.presale_release} onChange={(e) => set('presale_release', e.target.value)} />
                    </Field>
                    <Toggle checked={!!d.presale_order_by} onChange={(v) => set('presale_order_by', v ? d.presale_release : '')}
                      label="Pre-order by a date" hint="Checkout closes at the end of that day." />
                    {d.presale_order_by && (
                      <Field label="Pre-order by">
                        <Input type="date" min={today} max={d.presale_release} value={d.presale_order_by} onChange={(e) => set('presale_order_by', e.target.value)} />
                      </Field>
                    )}
                  </>
                )}
                {kind === 'digital' && (
                  <Field label="Limit" hint={d.is_club ? 'How many members can join. Leave empty for no limit.' : d.is_course ? 'How many can enrol. Leave empty for no limit.' : 'How many can sell. Leave empty for no limit.'}>
                    <Input type="number" min="1" step="1" placeholder="No limit" value={d.sell_limit ?? ''} onChange={(e) => set('sell_limit', e.target.value ? Math.max(1, Math.round(Number(e.target.value))) : null)} />
                  </Field>
                )}
                {d.presale_release && existing && <FeaturedCardToggle userId={userId} listingId={existing.id} />}
                <p className="small muted">{d.presale_release
                  ? `Your storefront shows “Pre-sale”${d.presale_order_by ? ', the pre-order deadline' : ''} and the date. ${kind === 'physical' ? 'Orders land on your schedule on the ship date.' : `Buyers get their ${d.is_course ? 'link' : 'download'} by email that morning.`}`
                  : kind === 'physical' ? 'Your stock count is how many you’ll sell.' : ''}</p>
              </Card>
            );
          })()}

          {kind === 'digital' && !gift && !(d.is_club && d.club_interval) && (
            <Card title="Limited time offer">
              <Toggle checked={!!d.addon_offer} onChange={(v) => set('addon_offer', v ? { menu_item_id: '', price: 0, headline: 'Limited time offer' } : null)}
                label="Offer an add-on at checkout" hint="When someone buys this, the cart offers another of your downloads at a special price — one tick to add it." />
              {d.addon_offer && (() => {
                const offer = d.addon_offer;
                const upd = (p: Partial<typeof offer>) => set('addon_offer', { ...offer, ...p });
                const choices = (items.data ?? []).filter((m) => m.listing_kind === 'digital' && !m.has_variants && m.id !== existing?.id);
                const target = choices.find((m) => m.id === offer.menu_item_id);
                return (
                  <>
                    <Field label="Add-on product">
                      <Select value={offer.menu_item_id} onChange={(e) => upd({ menu_item_id: e.target.value })}>
                        <option value="">Choose a download or course…</option>
                        {choices.map((m) => <option key={m.id} value={m.id}>{m.name} — {formatMoney(m.default_price)}</option>)}
                      </Select>
                    </Field>
                    <Field label="Offer price" hint={target ? `Normally ${formatMoney(target.default_price)}` : undefined}>
                      <Input type="number" min="0" step="0.01" value={offer.price || ''} onChange={(e) => upd({ price: parseNumber(e.target.value) })} />
                    </Field>
                    <Field label="Headline"><Input value={offer.headline ?? ''} placeholder="Limited time offer" onChange={(e) => upd({ headline: e.target.value })} /></Field>
                    <Field label="Note (optional)"><Input value={offer.note ?? ''} placeholder="Only available with this order" onChange={(e) => upd({ note: e.target.value })} /></Field>
                    <Field label="Offer ends (optional)">
                      <Input type="datetime-local" value={toDateTimeInput(offer.ends_at ?? null)} onChange={(e) => upd({ ends_at: e.target.value ? fromLocalInput(e.target.value) : null })} />
                    </Field>
                  </>
                );
              })()}
            </Card>
          )}

          {kind === 'digital' && d.is_course && !d.is_club && (() => {
            const rel = d.related_items ?? { items: [] };
            const setItems = (items: RelatedItem[]) => set('related_items', { ...rel, items });
            const choices = (items.data ?? []).filter((m) => m.id !== existing?.id && m.listing_kind !== 'custom');
            return (
              <Card title="Goes with this course">
                <p className="small muted">Supplies and extras shown under the course on your storefront and on its page — your own products, or links to another site (like the cutter set for a class).</p>
                <Field label="Heading"><Input value={rel.heading ?? ''} placeholder="Goes with this course" onChange={(e) => set('related_items', { ...rel, heading: e.target.value })} /></Field>
                {rel.items.map((it, i) => {
                  const upd = (p: Partial<RelatedItem>) => setItems(rel.items.map((x, j) => (j === i ? ({ ...x, ...p } as RelatedItem) : x)));
                  const remove = () => setItems(rel.items.filter((_, j) => j !== i));
                  return (
                    <div key={i} className="stack" style={{ borderTop: '1px solid var(--line)', paddingTop: 12, marginTop: 12 }}>
                      {it.type === 'listing' ? (
                        <Field label="Your product">
                          <Select value={it.listing_id} onChange={(e) => upd({ listing_id: e.target.value })}>
                            <option value="">Choose a product…</option>
                            {choices.map((m) => <option key={m.id} value={m.id}>{m.name} — {formatMoney(m.default_price)}</option>)}
                          </Select>
                        </Field>
                      ) : (
                        <>
                          <Field label="Title"><Input value={it.label} placeholder="Cutter set for this workshop" onChange={(e) => upd({ label: e.target.value })} /></Field>
                          <Field label="Link"><Input type="url" value={it.url} placeholder="https://…" onChange={(e) => upd({ url: e.target.value })} /></Field>
                          <Field label="Note (optional)"><Input value={it.subtitle ?? ''} placeholder="The set of 5 cutters used in class" onChange={(e) => upd({ subtitle: e.target.value })} /></Field>
                          <Field label="Button (optional)"><Input value={it.button_label ?? ''} placeholder="Shop" onChange={(e) => upd({ button_label: e.target.value })} /></Field>
                          <Field label="Photo (optional)">
                            <div className="row" style={{ gap: 12, alignItems: 'center' }}>
                              {it.image_url && <img src={it.image_url} alt="" style={{ width: 56, height: 56, objectFit: 'cover', borderRadius: 12 }} />}
                              <input type="file" accept="image/*" onChange={async (e) => {
                                const file = e.target.files?.[0];
                                if (!file) return;
                                try { upd({ image_url: await uploadContentImage(userId, file) }); }
                                catch (err) { toast(err instanceof Error ? err.message : 'Upload failed'); }
                              }} />
                              {it.image_url && <Button type="button" variant="ghost" onClick={() => upd({ image_url: undefined })}>Remove</Button>}
                            </div>
                          </Field>
                        </>
                      )}
                      <div><Button type="button" variant="ghost" onClick={remove}>Remove</Button></div>
                    </div>
                  );
                })}
                <div className="row" style={{ gap: 8, marginTop: 12 }}>
                  <Button type="button" variant="secondary" onClick={() => setItems([...rel.items, { type: 'listing', listing_id: '' }])}>Add a product</Button>
                  <Button type="button" variant="secondary" onClick={() => setItems([...rel.items, { type: 'link', label: '', url: '' }])}>Add a link</Button>
                </div>
              </Card>
            );
          })()}

          {(kind === 'physical' || (kind === 'digital' && !d.is_club && !gift)) && (
            <Card title="Options">
              <Toggle checked={d.has_variants} onChange={(v) => set('has_variants', v)} label="This has options (size, colour…)" hint="Each option has its own price and can have its own photo." />
              {d.has_variants && (
                <RowsEditor
                  rows={d.options}
                  onChange={(rows) => set('options', rows)}
                  blank={{ label: '', price: 0, stock_qty: 0 }}
                  addLabel="Add option"
                  render={(o, upd) => (
                    <>
                      <VariantPhoto userId={userId} itemId={existing?.id} row={o} onPick={(image) => upd({ image })} />
                      <Input className="grow" placeholder="Option" value={o.label} onChange={(e) => upd({ label: e.target.value })} />
                      <Input className="w-num" type="number" min="0" step="0.01" placeholder="Price" value={o.price || ''} onChange={(e) => upd({ price: parseNumber(e.target.value) })} />
                      {kind === 'physical' && <Input className="w-num" type="number" min="0" placeholder="Stock" value={o.stock_qty} onChange={(e) => upd({ stock_qty: Math.floor(parseNumber(e.target.value)) })} />}
                    </>
                  )}
                />
              )}
            </Card>
          )}

          {isFood(kind) && kind !== 'custom' && (
            <Card title="Box of assorted items">
              <Toggle checked={d.is_assorted_box} onChange={(v) => set('is_assorted_box', v)} label="Sold as a box the customer fills" hint="e.g. a dozen cookies in mixed flavours. Each box size has its own price." />
              {d.is_assorted_box && (
                <>
                  <h3 className="h3">Box sizes</h3>
                  <RowsEditor
                    rows={d.tiers}
                    onChange={(rows) => set('tiers', rows)}
                    blank={{ label: '', unit_count: 6, price: 0 }}
                    addLabel="Add size"
                    render={(t, upd) => (
                      <>
                        <Input className="grow" placeholder="Half dozen" value={t.label} onChange={(e) => upd({ label: e.target.value })} />
                        <Input className="w-num" type="number" min="1" placeholder="Pieces" value={t.unit_count} onChange={(e) => upd({ unit_count: Math.floor(parseNumber(e.target.value)) })} />
                        <Input className="w-num" type="number" min="0" step="0.01" placeholder="Price" value={t.price || ''} onChange={(e) => upd({ price: parseNumber(e.target.value) })} />
                      </>
                    )}
                  />
                  <h3 className="h3">Flavours <span className="small muted">(optional)</span></h3>
                  <p className="small muted">Buyers pick how many of each flavour fills their box. Leave this empty if every box is the same — they’ll just pick a size.</p>
                  <RowsEditor
                    rows={d.box_variants}
                    onChange={(rows) => set('box_variants', rows)}
                    blank={{ name: '' }}
                    addLabel="Add flavour"
                    render={(v, upd) => (
                      <>
                        <VariantPhoto userId={userId} itemId={existing?.id} row={v} onPick={(image) => upd({ image })} />
                        <Input className="grow" placeholder="Chocolate chip" value={v.name} onChange={(e) => upd({ name: e.target.value })} />
                      </>
                    )}
                  />
                </>
              )}
            </Card>
          )}

          {isFood(kind) && (recipes.data?.length ?? 0) > 0 && (
            <Card title="Linked recipes" actions={<span className="small muted">Used for ingredient costs</span>}>
              <div className="check-list">
                {recipes.data!.map((r) => (
                  <label key={r.id} className="check">
                    <input type="checkbox" checked={d.recipe_ids.includes(r.id)}
                      onChange={(e) => set('recipe_ids', e.target.checked ? [...d.recipe_ids, r.id] : d.recipe_ids.filter((x) => x !== r.id))} />
                    {r.name}
                  </label>
                ))}
              </div>
            </Card>
          )}
        </div>

        <div className="stack-lg sticky-col">
          <Card title="Photo" actions={imgSrc ? (
            <label className="link-btn small lpf-replace">Replace
              <input type="file" accept="image/*" hidden onChange={(e) => pickImage(e.target.files?.[0])} />
            </label>) : undefined}>
            {imgSrc ? (
              <div onDragOver={(e) => e.preventDefault()} onDrop={(e) => { e.preventDefault(); pickImage(e.dataTransfer.files?.[0]); }}>
                <ListingPhotoFocus src={imgSrc} point={focus} onChange={(p) => { setFocus(p); setFocusDirty(true); }} />
              </div>
            ) : (
              <label className="photo-drop"
                onDragOver={(e) => e.preventDefault()}
                onDrop={(e) => { e.preventDefault(); pickImage(e.dataTransfer.files?.[0]); }}>
                <span className="photo-empty"><strong>Add a photo</strong><span className="small muted">Click or drop an image here. Use the whole photo — you pick what to focus on next.</span></span>
                <input type="file" accept="image/*" hidden onChange={(e) => pickImage(e.target.files?.[0])} />
              </label>
            )}
          </Card>

          {id && existing && (
            <Card title="Preview">
              <p className="muted small" style={{ marginTop: 0 }}>See this listing exactly as a visitor to your storefront will — before it goes live.</p>
              <Button type="button" variant="secondary" onClick={() => setShowPreview(true)}>Preview this listing</Button>
            </Card>
          )}


          <Card title="Visibility">
            <Toggle checked={d.is_listed} onChange={(v) => set('is_listed', v)} label="List on storefront" hint={d.is_listed ? 'Customers can see and order this.' : 'Off saves it as a draft.'} />
            {isFood(kind) && <Toggle checked={d.accepts_buyer_note} onChange={(v) => set('accepts_buyer_note', v)} label="Allow buyer message" hint="Customers can add a note when they order." />}
            {isFood(kind) && !profile?.pickup_address?.trim() && (
              <p className="small warn-text">Add a pickup address in <Link to="/shop-settings">Shop settings</Link> before food listings can go live.</p>
            )}
          </Card>
        </div>
      </div>
      {deleteModal}
    </form>
  );
}

function RowsEditor<T extends { id?: string }>({
  rows, onChange, blank, render, addLabel,
}: { rows: T[]; onChange: (rows: T[]) => void; blank: T; render: (row: T, update: (p: Partial<T>) => void) => ReactNode; addLabel: string }) {
  return (
    <div className="rows-editor">
      {rows.map((r, i) => (
        <div key={r.id ?? `new-${i}`} className="item-edit-row">
          {render(r, (p) => onChange(rows.map((x, j) => (j === i ? { ...x, ...p } : x))))}
          <button type="button" className="icon-btn" aria-label="Remove" onClick={() => onChange(rows.filter((_, j) => j !== i))}>×</button>
        </div>
      ))}
      <Button type="button" variant="secondary" onClick={() => onChange([...rows, { ...blank }])}>{addLabel}</Button>
    </div>
  );
}


function Stepper({ value, onChange, min = 0, max = 9999, suffix }: { value: number; onChange: (v: number) => void; min?: number; max?: number; suffix?: string }) {
  const clamp = (v: number) => Math.min(max, Math.max(min, Math.floor(v) || 0));
  return (
    <div className="stepper">
      <button type="button" aria-label="Decrease" onClick={() => onChange(clamp(value - 1))} disabled={value <= min}>−</button>
      <input type="number" value={value} min={min} max={max} onChange={(e) => onChange(clamp(Number(e.target.value)))} />
      <button type="button" aria-label="Increase" onClick={() => onChange(clamp(value + 1))} disabled={value >= max}>+</button>
      {suffix && <span className="muted small">{suffix}</span>}
    </div>
  );
}

/** Small photo picker for an option / flavour row. */
function VariantPhoto({ userId, itemId, row, onPick }: { userId: string; itemId?: string; row: { id?: string; has_image?: boolean; image?: Blob | null }; onPick: (b: Blob) => void }) {
  const [local, setLocal] = useState<string | null>(null);
  const [err, setErr] = useState(false);
  useEffect(() => () => { if (local) URL.revokeObjectURL(local); }, [local]);
  const src = local ?? (row.has_image && row.id && itemId && !err ? variantImageURL(userId, itemId, { id: row.id }) : null);
  return (
    <label className="variant-photo" title="Add a photo for this option">
      {src ? <img src={src} alt="" onError={() => setErr(true)} /> : <span aria-hidden>＋</span>}
      <input type="file" accept="image/*" hidden onChange={async (e) => {
        const f = e.target.files?.[0];
        if (!f) return;
        try { const b = await compressImage(f); onPick(b); setLocal(URL.createObjectURL(b)); } catch { /* unreadable image */ }
      }} />
    </label>
  );
}

const ic = (d: string) => <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round"><path d={d} /></svg>;
const KIND_ICONS: Record<string, ReactNode> = {
  ready_now: ic('M12 3v3M5.6 5.6l2.1 2.1M3 12h3M18.4 5.6l-2.1 2.1M21 12h-3M7 17a5 5 0 0 1 10 0M3 21h18'),
  preorder: ic('M4 5h16v15H4zM4 10h16M8 3v4M16 3v4M9 15l2 2 4-4'),
  custom: ic('M12 20h9M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z'),
  physical: ic('M21 8 12 3 3 8v8l9 5 9-5zM3 8l9 5 9-5M12 13v8'),
  digital: ic('M12 3v12M7 10l5 5 5-5M5 21h14'),
  course: ic('M3 6h18v12H3zM10 9l5 3-5 3z'),
  club: ic('M16 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM8 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM2 20c0-3 3-5 6-5s6 2 6 5M14 15.5c.6-.3 1.3-.5 2-.5 3 0 6 2 6 5'),
  form: ic('M9 4h6a1 1 0 0 1 1 1v1H8V5a1 1 0 0 1 1-1zM8 6H6a1 1 0 0 0-1 1v13a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V7a1 1 0 0 0-1-1h-2M9 12h6M9 16h4'),
  gift: ic('M3 9h18v4H3zM5 13h14v8H5zM12 9v12M12 9c-1.5-3-5-4-5-1.5S10 9 12 9zM12 9c1.5-3 5-4 5-1.5S14 9 12 9z'),
};

function giftCardDraft(): MenuDraft {
  return { ...emptyDraft('digital'), is_gift_card: true, name: 'Gift card', category: 'Gift cards', gift_card_amounts: [25, 50, 100], gift_card_allow_custom: true };
}

/** The amounts a gift card listing offers (each $10–$2,000), and the "own amount" switch. */
function GiftCardAmounts({ draft, onChange }: { draft: MenuDraft; onChange: (p: Partial<MenuDraft>) => void }) {
  const amounts = draft.gift_card_amounts;
  const setAt = (i: number, v: number) => onChange({ gift_card_amounts: amounts.map((a, j) => (j === i ? v : a)) });
  return (
    <Card title="Gift card amounts">
      <p className="small muted" style={{ marginTop: 0 }}>The amounts shoppers pick from, $10 or more each. They choose who it’s for, pay, and the gift card is emailed straight away — it never expires.</p>
      <div className="gc-edit-amounts">
        {amounts.map((a, i) => (
          <span key={i} className={`gc-edit-amount ${a && (a < GIFT_MIN || a > GIFT_MAX) ? 'bad' : ''}`}>
            <span>$</span>
            <input className="input" type="number" min={GIFT_MIN} max={GIFT_MAX} step="1" value={a || ''} aria-label={`Amount ${i + 1}`}
              onChange={(e) => setAt(i, parseNumber(e.target.value))} />
            <button type="button" className="icon-btn sm" aria-label="Remove amount" onClick={() => onChange({ gift_card_amounts: amounts.filter((_, j) => j !== i) })}>×</button>
          </span>
        ))}
        {amounts.length < 8 && (
          <button type="button" className="cb-add-btn" onClick={() => onChange({ gift_card_amounts: [...amounts, Math.max(GIFT_MIN, ...amounts.filter(Boolean)) * 2 > GIFT_MAX ? GIFT_MAX : Math.max(GIFT_MIN, ...amounts.filter(Boolean)) * 2] })}>+ Add amount</button>
        )}
      </div>
      {amounts.some((a) => a && (a < GIFT_MIN || a > GIFT_MAX)) && <p className="small warn-text">Each amount must be from ${GIFT_MIN} to ${GIFT_MAX.toLocaleString()}.</p>}
      <Toggle checked={draft.gift_card_allow_custom} onChange={(v) => onChange({ gift_card_allow_custom: v })}
        label="Let shoppers enter their own amount" hint={`Any amount from $${GIFT_MIN} to $${GIFT_MAX.toLocaleString()}.`} />
    </Card>
  );
}

/** "Give it its own card" — a highlight card on the storefront instead of a
 *  spot in the Products grid (retitle it in Storefront). */
function FeaturedCardToggle({ userId, listingId }: { userId: string; listingId: string }) {
  const toast = useToast();
  const [on, setOn] = useState<boolean | null | undefined>(undefined);
  useEffect(() => { loadFeaturedCard(userId, listingId).then(setOn, () => setOn(null)); }, [userId, listingId]);
  if (on === undefined) return null;
  if (on === null) return <p className="small muted"><Link to="/storefront">Give it its own card in Storefront →</Link></p>;
  return (
    <>
      <Toggle checked={on} onChange={async (v) => {
        setOn(v);
        try { await setFeaturedCard(userId, listingId, v); toast(v ? 'Added as its own card — retitle it in Storefront' : 'Card removed'); }
        catch (e: any) { setOn(!v); toast(e.message, 'error'); }
      }} label="Give it its own card" hint="It moves out of your Products grid into its own highlight card — retitle and style it in Storefront." />
      {on && <p className="small muted"><Link to="/storefront">Edit the card in Storefront →</Link></p>}
    </>
  );
}

/** A listing type the Basic plan doesn't include: shown, but links to the plans. */
function LockedKind({ icon, title }: { icon: ReactNode; title: string }) {
  return (
    <Link to="/plan" className="kind-card kind-card-locked">
      <span className="kind-icon" aria-hidden>{icon}</span>
      <span className="kind-title">{title}</span>
      <span className="muted small">Not on Starter. Upgrade to Creator or Creator Pro.</span>
    </Link>
  );
}
