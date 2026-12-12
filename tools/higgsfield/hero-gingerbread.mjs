// Generates photorealistic gingerbread hero images with Higgsfield (Soul 2, the model PAC uses for realistic photos).
// Usage:  HIGGSFIELD_CREDENTIALS="key-id:key-secret" node tools/higgsfield/hero-gingerbread.mjs <out-dir>
// The key is read from the environment only; nothing is written to disk except the images.
import { writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';

const API = 'https://api.higgsfield.ai';
const MODEL = '/higgsfield-ai/soul/v2/standard';
const cred = (process.env.HIGGSFIELD_CREDENTIALS || (process.env.HIGGSFIELD_KEY_ID && process.env.HIGGSFIELD_KEY_SECRET ? `${process.env.HIGGSFIELD_KEY_ID}:${process.env.HIGGSFIELD_KEY_SECRET}` : '')).trim();
if (!cred) { console.error('Set HIGGSFIELD_CREDENTIALS ("key-id:key-secret") first.'); process.exit(1); }
const out = process.argv[2] || 'higgsfield-out';
mkdirSync(out, { recursive: true });
const headers = { authorization: `Key ${cred}`, 'content-type': 'application/json' };

const STYLE = 'Photorealistic high-end editorial food photography for a premium bakery brand. Soft diffused window light from the left, shallow depth of field, 100mm macro lens, true-to-life golden-brown gingerbread with visible crumb and spice flecks, crisp white royal icing piped neatly by a skilled home baker. Calm pastel palette of pale turquoise and soft blush pink, airy and clean, generous empty negative space on the left third of the frame for headline text. No text, no logos, no people, no hands.';
const SHOTS = [
  { name: 'single', seed: 4127, prompt: `One hand-decorated gingerbread man cookie standing propped at a slight angle on a pale turquoise linen tablecloth, iced smile, three white buttons and piped zig-zag cuffs, a thin blush-pink satin ribbon and two small iced gingerbread stars beside him, a few flakes of powdered sugar drifting in the air. ${STYLE}` },
  { name: 'trio', seed: 8812, prompt: `Three hand-decorated gingerbread men of different sizes standing in a row on a pale turquoise linen surface, each with neat white royal icing details and tiny pink icing buttons, a little dusting of powdered sugar on the table, softly blurred festive background in turquoise and pink. ${STYLE}` },
  { name: 'rack', seed: 2290, prompt: `A freshly baked hand-decorated gingerbread man in sharp focus on a silver cooling rack, more decorated gingerbread men softly out of focus behind him, a small bowl of white royal icing with a piping bag and a pink ribbon nearby, pale turquoise backdrop. ${STYLE}` },
];

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function run(shot) {
  const res = await fetch(API + MODEL, { method: 'POST', headers: { ...headers, 'idempotency-key': crypto.randomUUID() },
    body: JSON.stringify({ prompt: shot.prompt, aspect_ratio: '16:9', resolution: '1080p', enhance_prompt: false, batch_size: 1, seed: shot.seed }) });
  if (!res.ok) throw new Error(`${shot.name}: submit ${res.status} ${(await res.text()).slice(0, 200)}`);
  const job = await res.json();
  const statusURL = job.status_url ?? `${API}/requests/${job.request_id}/status`;
  for (let i = 0; i < 90; i++) {
    await sleep(4000);
    const s = await fetch(statusURL, { headers }).then((r) => (r.ok ? r.json() : null)).catch(() => null);
    if (!s) continue;
    if (['failed', 'canceled', 'nsfw'].includes(s.status)) throw new Error(`${shot.name}: ${s.status}`);
    if (s.status === 'completed') {
      const url = s.images?.[0]?.url; if (!url) throw new Error(`${shot.name}: no image`);
      const img = await fetch(url); const buf = Buffer.from(await img.arrayBuffer());
      const ext = (img.headers.get('content-type') || '').includes('png') ? 'png' : 'jpg';
      const file = join(out, `gingerbread-${shot.name}.${ext}`); writeFileSync(file, buf); return file;
    }
  }
  throw new Error(`${shot.name}: timed out`);
}
const results = await Promise.allSettled(SHOTS.map(run));
for (const r of results) console.log(r.status === 'fulfilled' ? `saved ${r.value}` : `error ${r.reason.message}`);
