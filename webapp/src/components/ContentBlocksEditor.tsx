import { useEffect, useRef, useState, type ReactNode } from 'react';
import { Button, Input, Select, Textarea } from './ui';
import {
  BLOCK_KINDS, COURSE_BLOCK_KINDS, blockLabel, newBlock, uploadContentImage, videoEmbedURL,
  type ContentBlock, type ContentBlockType,
} from '../lib/contentBlocks';
import { isCourseMedia, uploadCourseMedia } from '../lib/courses';

/**
 * The product-page builder: an ordered list of blocks (text, heading, lists,
 * photos, a gallery, a video, a callout panel, small print, dividers). Mirrors
 * iOS ContentBlocksEditorView — same block types, same JSON.
 */
export function ContentBlocksEditor({ userId, blocks, onChange, course }: {
  userId: string;
  blocks: ContentBlock[];
  /** A course lesson: adds video-file uploads and the File block (private course-media). */
  course?: boolean;
  /** Gets an updater, so a photo upload that finishes later applies to the
   *  blocks as they are then, not as they were when it started. */
  onChange: (update: (prev: ContentBlock[]) => ContentBlock[]) => void;
}) {
  const update = (id: string, patch: Partial<ContentBlock>) => onChange((prev) => prev.map((b) => (b.id === id ? { ...b, ...patch } : b)));
  const move = (id: string, by: number) => onChange((prev) => {
    const i = prev.findIndex((b) => b.id === id), j = i + by;
    if (i < 0 || j < 0 || j >= prev.length) return prev;
    const next = prev.slice();
    [next[i], next[j]] = [next[j], next[i]];
    return next;
  });
  const remove = (id: string) => onChange((prev) => prev.filter((b) => b.id !== id));
  const add = (type: ContentBlockType, style?: 'bullet' | 'check') => onChange((prev) => [...prev, newBlock(type, style)]);

  return (
    <div className="cb-editor">
      {blocks.length === 0 && (
        <p className="small muted">
          Build the page customers see when they open this product: sections, photos, lists, a video, testimonials.
          Without one, they see the description above.
        </p>
      )}
      {blocks.map((b, i) => (
        <div className="cb-block" key={b.id}>
          <div className="cb-block-head">
            <span className="cb-block-kind">{blockLabel(b)}</span>
            <div className="cb-block-tools">
              <button type="button" onClick={() => move(b.id, -1)} disabled={i === 0} aria-label="Move up">↑</button>
              <button type="button" onClick={() => move(b.id, 1)} disabled={i === blocks.length - 1} aria-label="Move down">↓</button>
              <button type="button" onClick={() => remove(b.id)} aria-label="Remove">✕</button>
            </div>
          </div>
          <BlockFields userId={userId} block={b} course={course} onChange={(patch) => update(b.id, patch)}
            onAppend={(added) => onChange((prev) => prev.map((x) => (x.id === b.id ? { ...x, urls: [...(x.urls ?? []), ...added] } : x)))} />
        </div>
      ))}
      <div className="cb-add-box">
        <div className="cb-add-head">
          <span className="cb-add-title">+ Add a block</span>
          <span className="small muted">Pick what to add — it goes at the end{course ? '. Use File for a recipe PDF or template students download' : ''}.</span>
        </div>
        <div className="cb-add">
          {(course ? COURSE_BLOCK_KINDS : BLOCK_KINDS).map((k) => (
            <button type="button" key={k.label} className="cb-add-btn" onClick={() => add(k.type, k.style)}>{k.label}</button>
          ))}
        </div>
      </div>
    </div>
  );
}

function BlockFields({ userId, block: b, onChange, onAppend, course }: {
  userId: string; block: ContentBlock; onChange: (p: Partial<ContentBlock>) => void; onAppend: (urls: string[]) => void; course?: boolean;
}) {
  switch (b.type) {
    case 'text':
      return <FormattedText rows={4} value={b.text ?? ''} onChange={(text) => onChange({ text })} placeholder="Write a paragraph. A blank line starts a new one." />;
    case 'heading':
      return <Input value={b.text ?? ''} onChange={(e) => onChange({ text: e.target.value })} placeholder="What’s included" />;
    case 'list':
      return (
        <>
          <Select value={b.style ?? 'bullet'} onChange={(e) => onChange({ style: e.target.value as 'bullet' | 'check' })}>
            <option value="bullet">Bullets</option>
            <option value="check">Checkmarks ✔</option>
          </Select>
          <FormattedText rows={5} value={(b.items ?? []).join('\n')} onChange={(t) => onChange({ items: t.split('\n') })} placeholder={'One item per line\nAnother item'} />
        </>
      );
    case 'image':
      return (
        <>
          <PhotoUpload userId={userId} urls={b.url ? [b.url] : []} single onChange={(urls) => onChange({ url: urls[0] })} />
          <Input value={b.caption ?? ''} onChange={(e) => onChange({ caption: e.target.value })} placeholder="Caption (optional)" />
        </>
      );
    case 'gallery':
      return <PhotoUpload userId={userId} urls={b.urls ?? []} onChange={(urls) => onChange({ urls })} onAdded={(added) => onAppend(added)}
        hint="Several photos in a column — great for testimonials or results." />;
    case 'video':
      return (
        <>
          {isCourseMedia(b.url)
            ? <p className="small"><strong>✓ Video uploaded</strong> <span className="muted">— only enrolled students can watch it.</span></p>
            : <Input value={b.url ?? ''} onChange={(e) => onChange({ url: e.target.value })} placeholder="YouTube or Vimeo link, or a link to a video file" />}
          {b.url && !isCourseMedia(b.url) && <p className="small muted">{videoEmbedURL(b.url) ? 'Plays right on the page.' : 'Plays as a video file — make sure the link ends in .mp4 or .mov.'}</p>}
          {course && <MediaUpload userId={userId} accept="video/*" label={b.url ? 'Upload a different video' : 'Or upload a video file'} onDone={(url) => onChange({ url })} />}
        </>
      );
    case 'file':
      return (
        <>
          <Input value={b.title ?? ''} onChange={(e) => onChange({ title: e.target.value })} placeholder="Name shown to students — e.g. Cherry Cordials recipe (PDF)" />
          {b.url ? <p className="small"><strong>✓ File attached</strong></p> : null}
          <MediaUpload userId={userId} accept="*/*" label={b.url ? 'Replace file' : 'Upload a file'} onDone={(url) => onChange({ url })} />
        </>
      );
    case 'callout':
      return (
        <>
          <Input value={b.title ?? ''} onChange={(e) => onChange({ title: e.target.value })} placeholder="Title (optional) — e.g. Hi, I’m Sheryl" />
          <FormattedText rows={4} value={b.text ?? ''} onChange={(text) => onChange({ text })} placeholder="A coloured panel for your story, a sale or a bonus." />
        </>
      );
    case 'note':
      return <Textarea rows={2} value={b.text ?? ''} onChange={(e) => onChange({ text: e.target.value })} placeholder="Due to the nature of digital products, there are no refunds." />;
    case 'divider':
      return <p className="small muted">A thin line between sections.</p>;
    default:
      return null;
  }
}

/** Uploads a lesson video or file to the private course-media bucket, with progress. */
function MediaUpload({ userId, accept, label, onDone }: { userId: string; accept: string; label: string; onDone: (url: string) => void }) {
  const [pct, setPct] = useState<number | null>(null);
  const [err, setErr] = useState<string | null>(null);
  async function pick(file?: File) {
    if (!file) return;
    setErr(null); setPct(0);
    try { onDone(await uploadCourseMedia(userId, file, setPct)); } catch (x: any) { setErr(x?.message ?? 'Upload failed.'); } finally { setPct(null); }
  }
  return (
    <div className="cb-photos">
      <label className="cb-photo-add">
        <input type="file" accept={accept} hidden onChange={(e) => { pick(e.target.files?.[0]); e.target.value = ''; }} />
        <Button type="button" variant="secondary" className="btn-sm" disabled={pct !== null}
          onClick={(e) => ((e.currentTarget.parentElement as HTMLLabelElement).querySelector('input') as HTMLInputElement).click()}>
          {pct !== null ? `Uploading… ${Math.round(pct * 100)}%` : label}
        </Button>
      </label>
      {pct !== null && <div className="cb-progress"><i style={{ width: `${Math.round(pct * 100)}%` }} /></div>}
      {err && <p className="small warn-text">{err}</p>}
    </div>
  );
}

/** A textarea with Bold / Italic buttons that wrap the selection in ** or _. */
function FormattedText({ value, onChange, rows, placeholder }: { value: string; onChange: (v: string) => void; rows: number; placeholder?: string }) {
  const ref = useRef<HTMLTextAreaElement>(null);
  const wrap = (mark: string) => {
    const el = ref.current;
    if (!el) return;
    const { selectionStart: s, selectionEnd: e } = el;
    const picked = value.slice(s, e) || (mark === '**' ? 'bold text' : 'italic text');
    const next = value.slice(0, s) + mark + picked + mark + value.slice(e);
    onChange(next);
    requestAnimationFrame(() => { el.focus(); el.setSelectionRange(s + mark.length, s + mark.length + picked.length); });
  };
  return (
    <div className="cb-text">
      <div className="cb-text-tools">
        <button type="button" onClick={() => wrap('**')} title="Bold"><b>B</b></button>
        <button type="button" onClick={() => wrap('_')} title="Italic"><i>I</i></button>
      </div>
      <textarea ref={ref} className="input" rows={rows} value={value} onChange={(e) => onChange(e.target.value)} placeholder={placeholder} />
    </div>
  );
}

function PhotoUpload({ userId, urls, onChange, onAdded, single, hint }: {
  userId: string; urls: string[]; onChange: (urls: string[]) => void; onAdded?: (added: string[]) => void; single?: boolean; hint?: string;
}) {
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  async function pick(files: FileList | null) {
    if (!files?.length) return;
    setBusy(true); setErr(null);
    try {
      const picked = Array.from(files).slice(0, single ? 1 : 20);
      const uploaded: string[] = [];
      for (const f of picked) uploaded.push(await uploadContentImage(userId, f));
      if (single || !onAdded) onChange(single ? uploaded : [...urls, ...uploaded]);
      else onAdded(uploaded);
    } catch (x: any) {
      setErr(x?.message ?? 'Couldn’t upload that photo.');
    } finally {
      setBusy(false);
    }
  }
  return (
    <div className="cb-photos">
      {urls.length > 0 && (
        <div className={single ? 'cb-photo-one' : 'cb-photo-grid'}>
          {urls.map((u, i) => (
            <div className="cb-photo" key={u + i}>
              <img src={u} alt="" />
              <button type="button" onClick={() => onChange(urls.filter((_, j) => j !== i))} aria-label="Remove photo">✕</button>
            </div>
          ))}
        </div>
      )}
      <label className="cb-photo-add">
        <input type="file" accept="image/*" multiple={!single} hidden onChange={(e) => { pick(e.target.files); e.target.value = ''; }} />
        <Button type="button" variant="secondary" className="btn-sm" onClick={(e) => ((e.currentTarget.parentElement as HTMLLabelElement).querySelector('input') as HTMLInputElement).click()}>
          {busy ? 'Uploading…' : single ? (urls.length ? 'Replace photo' : 'Add photo') : 'Add photos'}
        </Button>
      </label>
      {hint && <p className="small muted">{hint}</p>}
      {err && <p className="small warn-text">{err}</p>}
    </div>
  );
}

/**
 * The content of a product page, lesson or post, as a field: collapsed to a
 * preview of what's written (with "Open editor"), and a full-screen writing
 * view — a wide document with the live result beside it — so a vendor sees
 * the whole piece while they write, like a page in Pages or Word.
 */
export function ContentBlocksField({ userId, blocks, onChange, course, title, heading, actions, emptyHint }: {
  userId: string;
  blocks: ContentBlock[];
  onChange: (update: (prev: ContentBlock[]) => ContentBlock[]) => void;
  course?: boolean;
  /** Shown in the editor's top bar. */
  title: string;
  /** Extra fields at the top of the document (e.g. the lesson title). */
  heading?: ReactNode;
  /** Buttons in the editor's top bar (e.g. Save). */
  actions?: ReactNode;
  emptyHint?: string;
}) {
  const [open, setOpen] = useState(false);
  useEffect(() => {
    if (!open) return;
    const prev = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') setOpen(false); };
    window.addEventListener('keydown', onKey);
    return () => { document.body.style.overflow = prev; window.removeEventListener('keydown', onKey); };
  }, [open]);
  const words = blocks.reduce((n, b) => n + [b.text, b.title, ...(b.items ?? [])].join(' ').split(/\s+/).filter(Boolean).length, 0);
  return (
    <>
      <div className="cb-field">
        {blocks.length ? (
          <button type="button" className="cb-collapsed" onClick={() => setOpen(true)} aria-label="Open the editor">
            <ContentBlocksPreview blocks={blocks} />
          </button>
        ) : (
          <button type="button" className="cb-empty" onClick={() => setOpen(true)}>
            <strong>Start writing</strong>
            <span className="small muted">{emptyHint ?? 'Text, headings, lists, photos, video and files — laid out like a page.'}</span>
          </button>
        )}
        <div className="cb-field-bar">
          <span className="small muted">{blocks.length ? `${blocks.length} block${blocks.length === 1 ? '' : 's'} · ${words} word${words === 1 ? '' : 's'}` : 'Empty'}</span>
          <Button type="button" variant="secondary" onClick={() => setOpen(true)}>{blocks.length ? 'Open editor' : 'Start writing'}</Button>
        </div>
      </div>
      {open && (
        <div className="cb-fullscreen" role="dialog" aria-modal="true" aria-label={title}>
          <header className="cb-fs-bar">
            <button type="button" className="btn btn-ghost" onClick={() => setOpen(false)}>← Done</button>
            <span className="cb-fs-title">{title}</span>
            <div className="row-gap">{actions}</div>
          </header>
          <div className="cb-fs-body">
            <div className="cb-fs-doc">
              {heading}
              <ContentBlocksEditor userId={userId} blocks={blocks} onChange={onChange} course={course} />
            </div>
            <aside className="cb-fs-live">
              <div className="cb-fs-live-label">How it looks</div>
              {blocks.length ? <ContentBlocksPreview blocks={blocks} /> : <p className="small muted">Your content appears here as you write.</p>}
            </aside>
          </div>
        </div>
      )}
    </>
  );
}

/** The blocks as customers see them (the storefront draws the same). */
export function ContentBlocksPreview({ blocks }: { blocks: ContentBlock[] }) {
  return <div className="cb-preview" dangerouslySetInnerHTML={{ __html: blocks.map(blockHTML).join('') }} />;
}

const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
function inline(t = ''): string {
  return esc(t)
    .replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
    .replace(/(^|[\s(>])_([^_]+)_(?=[\s).,!?:;<]|$)/g, '$1<em>$2</em>')
    .replace(/\n/g, '<br>');
}
const paras = (t = '') => t.split(/\n\s*\n/).map((p) => (p.trim() ? `<p>${inline(p.trim())}</p>` : '')).join('');
function blockHTML(b: ContentBlock): string {
  switch (b.type) {
    case 'text': return paras(b.text);
    case 'heading': return b.text ? `<h4>${inline(b.text)}</h4>` : '';
    case 'list': return `<ul class="${b.style === 'check' ? 'check' : ''}">${(b.items ?? []).filter((i) => i.trim()).map((i) => `<li>${inline(i)}</li>`).join('')}</ul>`;
    case 'image': return b.url ? `<img src="${esc(b.url)}" alt="" />${b.caption ? `<p class="cap">${inline(b.caption)}</p>` : ''}` : '';
    case 'gallery': return (b.urls ?? []).map((u) => `<img src="${esc(u)}" alt="" />`).join('');
    case 'file': return b.url ? `<p class="file">📄 ${esc(b.title || 'File')}</p>` : '';
    case 'video': {
      if (!b.url) return '';
      if (b.url.startsWith('course-media:')) return '<div class="vid-ph">▶ Uploaded video</div>';
      const embed = videoEmbedURL(b.url);
      return embed ? `<iframe src="${esc(embed)}" allowfullscreen></iframe>` : `<video src="${esc(b.url)}" controls playsinline preload="metadata"></video>`;
    }
    case 'callout': return `<div class="callout">${b.title ? `<h4>${inline(b.title)}</h4>` : ''}${paras(b.text)}</div>`;
    case 'note': return b.text ? `<p class="note">${inline(b.text)}</p>` : '';
    case 'divider': return '<hr />';
    default: return '';
  }
}
