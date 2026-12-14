// Shared Resend-sending helper. Confirmed via research before this file
// existed: 20+ edge functions in this repo each hand-roll their own single
// -recipient `fetch("https://api.resend.com/emails", ...)` call — this is
// the first shared helper, introduced for send-baker-campaign rather than
// adding a 21st bespoke call site. Existing call sites are left as-is
// (out of scope for this change); a future cleanup could migrate them here.
//
// sendEmail sends one email; sendEmailBatch sends up to 100 in one request
// (Resend's batch endpoint) — campaigns use it, so a list of a few thousand
// is a few dozen requests, not thousands (2026-12-14, Guelph Cakes' 1,000+).

const RESEND_API_KEY = Deno.env.get("RESEND_API_KEY")!;

export interface ResendEmail {
  from: string;
  to: string;
  reply_to?: string;
  subject: string;
  html: string;
}

export async function sendEmail(email: ResendEmail): Promise<{ ok: boolean; error?: string }> {
  try {
    const res = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${RESEND_API_KEY}` },
      body: JSON.stringify(email),
    });
    if (!res.ok) {
      const errText = await res.text();
      return { ok: false, error: errText.slice(0, 500) };
    }
    return { ok: true };
  } catch (e) {
    return { ok: false, error: String(e).slice(0, 500) };
  }
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** Sends up to 100 emails in one request. Waits and retries when Resend says
 *  to slow down (429); if Resend refuses the batch for any other reason, sends
 *  that batch one by one so one bad address can't sink the other 99.
 *  Returns one result per email, in order. */
export async function sendEmailBatch(emails: ResendEmail[]): Promise<{ ok: boolean; error?: string }[]> {
  if (emails.length === 0) return [];
  for (let attempt = 0; attempt < 5; attempt++) {
    try {
      const res = await fetch("https://api.resend.com/emails/batch", {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${RESEND_API_KEY}` },
        body: JSON.stringify(emails),
      });
      if (res.ok) return emails.map(() => ({ ok: true }));
      if (res.status === 429 || res.status >= 500) {
        const wait = Number(res.headers.get("retry-after")) || 1 + attempt;
        await sleep(Math.min(wait, 10) * 1000);
        continue;
      }
      break; // refused (e.g. one invalid address): fall back to one by one
    } catch {
      await sleep((1 + attempt) * 1000);
    }
  }
  const out: { ok: boolean; error?: string }[] = [];
  for (const e of emails) {
    let r = await sendEmail(e);
    if (!r.ok && /rate_limit|429/i.test(r.error ?? "")) { await sleep(1500); r = await sendEmail(e); }
    out.push(r);
    await sleep(250);
  }
  return out;
}
