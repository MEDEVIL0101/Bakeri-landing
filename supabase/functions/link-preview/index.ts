import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

// Link preview for link cards (2026-12-01). A vendor pastes a web link and
// the card picks up that page's own preview picture — the og:image /
// twitter:image every site sets for Instagram, iMessage, Facebook etc. — the
// way Instagram does when you paste a link.
//
// POST { url }  (signed-in vendor; verify_jwt on)
//   → { image_url: string | null, title: string | null }
//
// The picture is copied into the vendor's own folder in link-card-images
// (fresh name each time), not hot-linked: other sites block hot-linking,
// rotate their images, or go away, and the storefront would show a hole.
// The upload uses the vendor's own JWT, so the bucket's per-folder policy
// applies exactly as for a photo they pick themselves.
//
// Both iOS (LinkCardEditorSheet) and the web app (Editors.tsx LinkForm) call
// this only when the link has no photo yet — never over one the vendor chose.

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;

const BROWSER_UA =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15";
const MAX_HTML = 1024 * 1024;
const MAX_IMAGE = 8 * 1024 * 1024; // = the bucket's file_size_limit
// The bucket's allowed_mime_types (20260920000004).
const IMAGE_TYPES: Record<string, string> = {
  "image/jpeg": "jpg", "image/jpg": "jpg", "image/png": "png", "image/webp": "webp",
};

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...CORS_HEADERS },
  });
}

// ── Only public web addresses ─────────────────────────────────────────────
// The server fetches what the vendor typed, so refuse anything that points
// inside a private network (each redirect hop is checked too).

function privateV4(ip: string) {
  const p = ip.split(".").map(Number);
  if (p.length !== 4 || p.some((n) => Number.isNaN(n))) return true;
  return p[0] === 0 || p[0] === 10 || p[0] === 127 ||
    (p[0] === 100 && p[1] >= 64 && p[1] <= 127) ||
    (p[0] === 169 && p[1] === 254) ||
    (p[0] === 172 && p[1] >= 16 && p[1] <= 31) ||
    (p[0] === 192 && p[1] === 168) ||
    p[0] >= 224;
}
function privateV6(ip: string) {
  const v = ip.toLowerCase();
  if (v === "::" || v === "::1") return true;
  if (v.startsWith("::ffff:")) return privateV4(v.slice(7));
  return v.startsWith("fc") || v.startsWith("fd") || v.startsWith("fe8") || v.startsWith("fe9") ||
    v.startsWith("fea") || v.startsWith("feb") || v.startsWith("ff");
}

async function assertPublic(url: URL) {
  if (url.protocol !== "https:" && url.protocol !== "http:") throw new Error("not a web link");
  if (url.port && url.port !== "80" && url.port !== "443") throw new Error("unusual port");
  const host = url.hostname.replace(/^\[|\]$/g, "");
  if (/^[\d.]+$/.test(host)) { if (privateV4(host)) throw new Error("private address"); return; }
  if (host.includes(":")) { if (privateV6(host)) throw new Error("private address"); return; }
  if (host === "localhost" || host.endsWith(".local") || host.endsWith(".internal") || !host.includes(".")) {
    throw new Error("private host");
  }
  const [v4, v6] = await Promise.all([
    Deno.resolveDns(host, "A").catch(() => [] as string[]),
    Deno.resolveDns(host, "AAAA").catch(() => [] as string[]),
  ]);
  if (v4.length + v6.length === 0) throw new Error("host not found");
  if (v4.some(privateV4) || v6.some(privateV6)) throw new Error("private address");
}

/** fetch that follows up to 5 redirects itself, checking every hop. */
async function safeFetch(start: URL, accept: string): Promise<Response> {
  let url = start;
  for (let hop = 0; hop < 6; hop++) {
    await assertPublic(url);
    const res = await fetch(url, {
      redirect: "manual",
      headers: { "User-Agent": BROWSER_UA, Accept: accept, "Accept-Language": "en" },
      signal: AbortSignal.timeout(8000),
    });
    if (res.status >= 300 && res.status < 400 && res.headers.get("location")) {
      await res.body?.cancel();
      url = new URL(res.headers.get("location")!, url);
      continue;
    }
    return res;
  }
  throw new Error("too many redirects");
}

/** Reads at most `max` bytes of a body (more → null, the stream is dropped). */
async function readCapped(res: Response, max: number, truncateOk: boolean): Promise<Uint8Array | null> {
  if (!res.body) return null;
  const reader = res.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.length;
    if (total > max) {
      await reader.cancel();
      if (!truncateOk) return null;
      chunks.push(value.slice(0, value.length - (total - max)));
      total = max;
      break;
    }
    chunks.push(value);
  }
  const out = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) { out.set(c, off); off += c.length; }
  return out;
}

// ── Reading the page's preview tags ───────────────────────────────────────

function decodeEntities(s: string) {
  return s
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)))
    .replace(/&#x([0-9a-f]+);/gi, (_, n) => String.fromCodePoint(parseInt(n, 16)))
    .replace(/&quot;/g, '"').replace(/&#39;|&apos;/g, "'")
    .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&");
}

function attrs(tag: string): Record<string, string> {
  const out: Record<string, string> = {};
  const re = /([a-zA-Z:_-]+)\s*=\s*("([^"]*)"|'([^']*)'|([^\s>]+))/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(tag))) out[m[1].toLowerCase()] = decodeEntities(m[3] ?? m[4] ?? m[5] ?? "");
  return out;
}

function previewTags(html: string) {
  const meta: Record<string, string> = {};
  for (const tag of html.match(/<meta\b[^>]*>/gi) ?? []) {
    const a = attrs(tag);
    const key = (a.property || a.name || a.itemprop || "").toLowerCase();
    if (key && a.content && !(key in meta)) meta[key] = a.content.trim();
  }
  let linkImage = "";
  for (const tag of html.match(/<link\b[^>]*>/gi) ?? []) {
    const a = attrs(tag);
    if ((a.rel || "").toLowerCase() === "image_src" && a.href) { linkImage = a.href; break; }
  }
  const image = meta["og:image:secure_url"] || meta["og:image"] || meta["og:image:url"] ||
    meta["twitter:image"] || meta["twitter:image:src"] || meta["image"] || linkImage || "";
  const titleTag = html.match(/<title[^>]*>([\s\S]*?)<\/title>/i)?.[1] ?? "";
  const title = meta["og:title"] || meta["twitter:title"] || decodeEntities(titleTag).replace(/\s+/g, " ").trim();
  return { image, title };
}

function sniffType(b: Uint8Array): string | null {
  if (b[0] === 0xff && b[1] === 0xd8) return "image/jpeg";
  if (b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) return "image/png";
  if (b[0] === 0x52 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x46 && b[8] === 0x57 && b[9] === 0x45) return "image/webp";
  return null;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS_HEADERS });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return json({ error: "Unauthorized" }, 401);
  const supabase = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: { user }, error: authErr } = await supabase.auth.getUser();
  if (authErr || !user) return json({ error: "Unauthorized" }, 401);

  let pageURL: URL;
  try {
    const body = await req.json();
    let raw = String(body?.url ?? "").trim();
    if (raw && !/^[a-z][a-z0-9+.-]*:/i.test(raw)) raw = "https://" + raw;
    pageURL = new URL(raw);
  } catch {
    return json({ error: "That doesn't look like a web link." }, 400);
  }

  // Nothing to find is a normal answer (200, nulls), not an error — the
  // editors just leave the photo empty.
  let found: { image: string; title: string };
  let finalURL = pageURL;
  try {
    const res = await safeFetch(pageURL, "text/html,application/xhtml+xml;q=0.9,*/*;q=0.5");
    finalURL = new URL(res.url || pageURL.href);
    const type = res.headers.get("content-type") || "";
    if (!res.ok || !/html|xml/i.test(type)) {
      await res.body?.cancel();
      return json({ image_url: null, title: null });
    }
    const bytes = await readCapped(res, MAX_HTML, true);
    found = previewTags(new TextDecoder().decode(bytes ?? new Uint8Array()));
  } catch (e) {
    console.log("link-preview page", pageURL.href, (e as Error).message);
    return json({ image_url: null, title: null });
  }

  const title = found.title ? found.title.slice(0, 120) : null;
  if (!found.image) return json({ image_url: null, title });

  try {
    const imageURL = new URL(found.image, finalURL);
    const res = await safeFetch(imageURL, "image/webp,image/png,image/jpeg,image/*;q=0.8");
    if (!res.ok) { await res.body?.cancel(); return json({ image_url: null, title }); }
    const bytes = await readCapped(res, MAX_IMAGE, false);
    if (!bytes || bytes.length < 100) return json({ image_url: null, title });
    // Trust the bytes over the header — plenty of servers send octet-stream.
    const contentType = sniffType(bytes) ??
      (res.headers.get("content-type") || "").split(";")[0].trim().toLowerCase();
    const ext = IMAGE_TYPES[contentType];
    if (!ext) return json({ image_url: null, title });

    const path = `${user.id.toLowerCase()}/${crypto.randomUUID()}.${ext}`;
    const { error: upErr } = await supabase.storage.from("link-card-images")
      .upload(path, bytes, { contentType: contentType === "image/jpg" ? "image/jpeg" : contentType, upsert: false });
    if (upErr) {
      console.log("link-preview upload", upErr.message);
      return json({ image_url: null, title });
    }
    const { data } = supabase.storage.from("link-card-images").getPublicUrl(path);
    return json({ image_url: data.publicUrl, title });
  } catch (e) {
    console.log("link-preview image", found.image, (e as Error).message);
    return json({ image_url: null, title });
  }
});
