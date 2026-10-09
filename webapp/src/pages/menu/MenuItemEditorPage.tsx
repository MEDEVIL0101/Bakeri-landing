import { useEffect, useMemo, useState, type FormEvent, type ReactNode } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { useAuth, useUserId } from '../../auth/AuthProvider';
import { Button, Card, ConfirmModal, ErrorBanner, Field, Input, PageHeader, Select, Spinner, Textarea, Toggle, useLoad, useToast } from '../../components/ui';
import {
  LISTING_KINDS, compressImage, deleteMenuItem, listIntakeForms, listMenuItems, menuImageURL, saveMenuItem,
  type MenuDraft, type MenuItemFull,
} from '../../lib/menu';
import { listRecipes } from '../../lib/data';
import { fromLocalInput, parseNumber, toDateInput, toDateTimeInput } from '../../lib/format';
import type { ListingKind } from '../../lib/types';

const WEEKDAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const isFood = (k: ListingKind) => k === 'ready_now' || k === 'preorder' || k === 'custom';

function emptyDraft(kind: ListingKind): MenuDraft {
  return {
    name: '', item_description: '', category: '', unit: 'pieces', price: 0, is_active: true, is_listed: true,
    listing_kind: kind, available_qty_today: 0, lead_days: 2, preorder_mode: 'fixed_dates', preorder_dates: [],
    preorder_weekday: 6, preorder_cutoff: null, delivery_mode: 'default', delivery_fee: 0, accepts_buyer_note: false,
    allergens: '', lead_time_note: '', shipping_fee: 0, intake_form_id: null, recipe_ids: [], recipe_names: [],
    is_assorted_box: false, tiers: [], box_variants: [], has_variants: false, options: [],
  };
}

function draftFrom(m: MenuItemFull, profileDelivery: boolean): MenuDraft {
  return {
    name: m.name, item_description: m.item_description, category: m.category, unit: m.unit, price: m.default_price,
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
    box_variants: m.boxVariants.map((v) => ({ id: v.id, name: v.name })),
    has_variants: m.has_variants,
    options: m.listingVariants.map((o) => ({ id: o.id, label: o.label, price: o.price, stock_qty: o.stock_qty })),
  };
}

export function MenuItemEditorPage() {
  const { id } = useParams();
  const userId = useUserId();
  const { profile } = useAuth();
  const navigate = useNavigate();
  const toast = useToast();
  const items = useLoad(() => listMenuItems(userId), [userId]);
  const forms = useLoad(() => listIntakeForms(userId), [userId]);
  const recipes = useLoad(() => listRecipes(userId), [userId]);
  const existing = useMemo(() => items.data?.find((m) => m.id === id), [items.data, id]);

  const [draft, setDraft] = useState<MenuDraft | null>(null);
  const [image, setImage] = useState<Blob | null>(null);
  const [preview, setPreview] = useState<string | null>(null);
  const [digitalFile, setDigitalFile] = useState<File | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const [newDate, setNewDate] = useState('');

  useEffect(() => {
    if (id && existing && !draft) setDraft(draftFrom(existing, !!profile?.delivery_enabled));
  }, [id, existing, draft, profile?.delivery_enabled]);

  useEffect(() => () => { if (preview) URL.revokeObjectURL(preview); }, [preview]);

  const categories = useMemo(() => [...new Set((items.data ?? []).map((m) => m.category).filter(Boolean))].sort(), [items.data]);

  if (items.loading) return <div className="page"><Spinner /></div>;
  if (id && !existing) return <div className="page"><ErrorBanner message="Listing not found." /></div>;

  // New listing: pick a type first (iOS NewListingTypeGate).
  if (!draft) {
    return (
      <div className="page">
        <PageHeader back={<Link to="/menu" className="back-link">← Menu</Link>} title="What are you listing?" />
        <div className="kind-grid">
          {LISTING_KINDS.map((k) => (
            <button key={k.kind} className="kind-card" onClick={() => setDraft(emptyDraft(k.kind))}>
              <span className="kind-title">{k.label}</span>
              <span className="muted small">{k.description}</span>
            </button>
          ))}
        </div>
      </div>
    );
  }

  const d = draft;
  const set = <K extends keyof MenuDraft>(k: K, v: MenuDraft[K]) => setDraft({ ...d, [k]: v });
  const kind = d.listing_kind;
  const priced = !d.is_assorted_box && !d.has_variants;

  async function pickImage(file: File | undefined) {
    if (!file) return;
    try {
      const blob = await compressImage(file);
      setImage(blob);
      setPreview(URL.createObjectURL(blob));
    } catch (e: any) { setError(e.message); }
  }

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!d.name.trim()) { setError('Give this listing a name.'); return; }
    if (d.is_listed && kind === 'custom' && !d.intake_form_id) {
      setError('A custom listing needs an order form before it can be listed. Pick one, or turn off “Show on my storefront” to save it as a draft.');
      return;
    }
    if (d.is_listed && kind === 'digital' && !digitalFile && !existing?.digital_file_path) {
      setError('Upload the file customers will download, or save this as a draft.');
      return;
    }
    if (priced && d.price <= 0 && kind !== 'custom' && d.is_listed) {
      setError('Add a price.');
      return;
    }
    setBusy(true); setError(null);
    try {
      const names = (recipes.data ?? []).filter((r) => d.recipe_ids.includes(r.id)).map((r) => r.name);
      const res = await saveMenuItem(userId, { ...d, recipe_names: names }, profile, existing, items.data ?? [], image, digitalFile);
      toast(res.unlistedForNoFulfillment
        ? 'Saved as a draft — add a pickup address or turn on delivery in the app to list food items.'
        : 'Listing saved', res.unlistedForNoFulfillment ? 'error' : 'ok');
      navigate('/menu');
    } catch (err: any) {
      setError(err.message);
      setBusy(false);
    }
  }

  const imgSrc = preview ?? (existing?.has_image ? menuImageURL(existing) : null);

  return (
    <form className="page" onSubmit={submit}>
      <PageHeader
        back={<Link to="/menu" className="back-link">← Menu</Link>}
        title={id ? d.name || 'Edit listing' : `New ${LISTING_KINDS.find((k) => k.kind === kind)?.label.toLowerCase()} listing`}
        actions={<>
          {id && <Button type="button" variant="ghost" onClick={() => setConfirmDelete(true)}>Delete</Button>}
          <Button type="submit" loading={busy}>Save</Button>
        </>}
      />
      {error && <ErrorBanner message={error} />}

      <div className="detail-grid">
        <div className="stack-lg">
          <Card title="Details">
            <Field label="Name"><Input required value={d.name} onChange={(e) => set('name', e.target.value)} /></Field>
            <Field label="Description"><Textarea rows={4} value={d.item_description} onChange={(e) => set('item_description', e.target.value)} /></Field>
            <div className="grid-2">
              <Field label="Category">
                <Input list="cats" value={d.category} onChange={(e) => set('category', e.target.value)} placeholder="Cookies, Cakes…" />
                <datalist id="cats">{categories.map((c) => <option key={c} value={c} />)}</datalist>
              </Field>
              {priced && (
                <Field label={kind === 'custom' ? 'Starting price' : 'Price'}>
                  <Input type="number" min="0" step="0.01" value={d.price || ''} placeholder="0.00" onChange={(e) => set('price', parseNumber(e.target.value))} />
                </Field>
              )}
            </div>
            {isFood(kind) && (
              <Field label="Allergens"><Input value={d.allergens} onChange={(e) => set('allergens', e.target.value)} placeholder="Wheat, eggs, dairy" /></Field>
            )}
          </Card>

          {kind === 'ready_now' && (
            <Card title="Availability">
              {!d.has_variants && (
                <Field label="Quantity available" hint="Goes down automatically as orders come in.">
                  <Input type="number" min="0" value={d.available_qty_today} onChange={(e) => set('available_qty_today', Math.max(0, Math.floor(parseNumber(e.target.value))))} />
                </Field>
              )}
            </Card>
          )}

          {kind === 'preorder' && (
            <Card title="Pre-order schedule">
              <Field label="When is it ready?">
                <Select value={d.preorder_mode} onChange={(e) => set('preorder_mode', e.target.value as MenuDraft['preorder_mode'])}>
                  <option value="fixed_dates">On specific dates</option>
                  <option value="weekday">Every week on a set day</option>
                  <option value="lead_time">A number of days after ordering</option>
                </Select>
              </Field>
              {d.preorder_mode === 'fixed_dates' && (
                <>
                  <div className="chips">
                    {d.preorder_dates.sort().map((dt) => (
                      <span key={dt} className="chip">
                        {new Date(`${dt}T12:00`).toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' })}
                        <button type="button" aria-label="Remove date" onClick={() => set('preorder_dates', d.preorder_dates.filter((x) => x !== dt))}>×</button>
                      </span>
                    ))}
                  </div>
                  <div className="btn-row">
                    <Input type="date" value={newDate} onChange={(e) => setNewDate(e.target.value)} />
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
                  <Field label="Order cutoff">
                    <Input type="datetime-local" value={toDateTimeInput(d.preorder_cutoff)} onChange={(e) => set('preorder_cutoff', e.target.value ? fromLocalInput(e.target.value) : null)} />
                  </Field>
                </div>
              )}
              {d.preorder_mode === 'lead_time' && (
                <Field label="Days needed after ordering">
                  <Input type="number" min="0" value={d.lead_days} onChange={(e) => set('lead_days', Math.max(0, Math.floor(parseNumber(e.target.value))))} />
                </Field>
              )}
              {!d.has_variants && (
                <Field label="Maximum you can make" hint="0 means no limit.">
                  <Input type="number" min="0" value={d.available_qty_today} onChange={(e) => set('available_qty_today', Math.max(0, Math.floor(parseNumber(e.target.value))))} />
                </Field>
              )}
              <Field label="Lead time note (optional)"><Input value={d.lead_time_note} onChange={(e) => set('lead_time_note', e.target.value)} placeholder="Order by Wednesday for Saturday pickup" /></Field>
            </Card>
          )}

          {kind === 'custom' && (
            <Card title="Custom order request">
              <Field label="Order form" hint={forms.data?.length ? 'Customers fill this in to request a quote.' : 'Create an order form in the Bakeri app first.'}>
                <Select value={d.intake_form_id ?? ''} onChange={(e) => set('intake_form_id', e.target.value || null)}>
                  <option value="">Choose a form…</option>
                  {(forms.data ?? []).map((f) => <option key={f.id} value={f.id}>{f.title}</option>)}
                </Select>
              </Field>
              <Field label="Notice needed (days)">
                <Input type="number" min="0" value={d.lead_days} onChange={(e) => set('lead_days', Math.max(0, Math.floor(parseNumber(e.target.value))))} />
              </Field>
              <Field label="Lead time note (optional)"><Input value={d.lead_time_note} onChange={(e) => set('lead_time_note', e.target.value)} placeholder="Book at least 2 weeks ahead" /></Field>
            </Card>
          )}

          {kind === 'physical' && (
            <Card title="Shipping & stock">
              <div className="grid-2">
                {!d.has_variants && (
                  <Field label="In stock">
                    <Input type="number" min="0" value={d.available_qty_today} onChange={(e) => set('available_qty_today', Math.max(0, Math.floor(parseNumber(e.target.value))))} />
                  </Field>
                )}
                <Field label="Shipping fee">
                  <Input type="number" min="0" step="0.01" value={d.shipping_fee || ''} placeholder="0.00" onChange={(e) => set('shipping_fee', parseNumber(e.target.value))} />
                </Field>
              </div>
            </Card>
          )}

          {kind === 'digital' && (
            <Card title="Download file">
              {existing?.digital_file_path && !digitalFile && <p className="small muted">A file is attached. Upload a new one to replace it.</p>}
              <input type="file" onChange={(e) => setDigitalFile(e.target.files?.[0] ?? null)} />
              {digitalFile && <p className="small">{digitalFile.name} ({Math.round(digitalFile.size / 1024)} KB)</p>}
            </Card>
          )}

          {(kind === 'physical' || kind === 'digital') && (
            <Card title="Options">
              <Toggle checked={d.has_variants} onChange={(v) => set('has_variants', v)} label="This has options (size, colour…)" hint="Each option has its own price." />
              {d.has_variants && (
                <RowsEditor
                  rows={d.options}
                  onChange={(rows) => set('options', rows)}
                  blank={{ label: '', price: 0, stock_qty: 0 }}
                  addLabel="Add option"
                  render={(o, upd) => (
                    <>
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
                    addLabel="Add box size"
                    render={(t, upd) => (
                      <>
                        <Input className="grow" placeholder="Half dozen" value={t.label} onChange={(e) => upd({ label: e.target.value })} />
                        <Input className="w-num" type="number" min="1" placeholder="Count" value={t.unit_count} onChange={(e) => upd({ unit_count: Math.floor(parseNumber(e.target.value)) })} />
                        <Input className="w-num" type="number" min="0" step="0.01" placeholder="Price" value={t.price || ''} onChange={(e) => upd({ price: parseNumber(e.target.value) })} />
                      </>
                    )}
                  />
                  <h3 className="h3">Flavours</h3>
                  <RowsEditor
                    rows={d.box_variants}
                    onChange={(rows) => set('box_variants', rows)}
                    blank={{ name: '' }}
                    addLabel="Add flavour"
                    render={(v, upd) => <Input className="grow" placeholder="Chocolate chip" value={v.name} onChange={(e) => upd({ name: e.target.value })} />}
                  />
                </>
              )}
            </Card>
          )}
        </div>

        <div className="stack-lg">
          <Card title="Photo">
            <label className="photo-drop">
              {imgSrc ? <img src={imgSrc} alt="" /> : <span className="muted">Click to add a photo</span>}
              <input type="file" accept="image/*" hidden onChange={(e) => pickImage(e.target.files?.[0])} />
            </label>
            {imgSrc && <p className="small muted">Click the photo to replace it.</p>}
          </Card>

          <Card title="Visibility">
            <Toggle checked={d.is_listed} onChange={(v) => set('is_listed', v)} label="Show on my storefront" hint="Off saves it as a draft." />
            {isFood(kind) && <Toggle checked={d.accepts_buyer_note} onChange={(v) => set('accepts_buyer_note', v)} label="Let customers add a note" />}
          </Card>

          {isFood(kind) && (
            <Card title="Delivery">
              <Field label="Offer delivery for this item">
                <Select value={d.delivery_mode} onChange={(e) => set('delivery_mode', e.target.value as MenuDraft['delivery_mode'])}>
                  <option value="default">Use my storefront setting ({profile?.delivery_enabled ? 'on' : 'off'})</option>
                  <option value="on">Yes</option>
                  <option value="off">No, pickup only</option>
                </Select>
              </Field>
              {d.delivery_mode === 'on' && (
                <Field label="Delivery fee"><Input type="number" min="0" step="0.01" value={d.delivery_fee || ''} placeholder="0.00" onChange={(e) => set('delivery_fee', parseNumber(e.target.value))} /></Field>
              )}
            </Card>
          )}

          {isFood(kind) && (recipes.data?.length ?? 0) > 0 && (
            <Card title="Linked recipes">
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
      </div>

      {confirmDelete && existing && (
        <ConfirmModal title={`Delete “${existing.name}”?`} body="It’s removed from your storefront and from Bakeri on all your devices. Past orders keep their details." confirmLabel="Delete listing" danger
          onClose={() => setConfirmDelete(false)}
          onConfirm={async () => { await deleteMenuItem(existing); toast('Listing deleted'); navigate('/menu'); }} />
      )}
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
