// Emails a club member a receipt when their membership renews (Harvey
// 2026-12-20). Runs daily (pg_cron "club-renewal-emails"), secret-gated like
// the other crons. Clubs are Stripe subscriptions on the vendor's own
// account with no webhook, so this looks at each membership whose period has
// ended (course_enrollments.renewal_check_after) and asks Stripe what happened:
//   paid            → receipt email, next check at the new period end
//   not settled yet → left as is, looked at again tomorrow
//   ended           → no more checks (course-player handles their access)
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { getStripeClient } from "../_shared/stripe.ts";
import { courseURL } from "../_shared/course.ts";
import { customerEmailIdentity } from "../_shared/senderIdentity.ts";
import { escapeHtml, formatCents, formatDate, metaRow, renderReceiptItemsHtml, renderReceiptShell } from "../_shared/receiptEmailStyle.ts";

const WEBHOOK_SECRET = Deno.env.get("BAKERI_WEBHOOK_SECRET")!;
const RESEND_API_KEY = Deno.env.get("RESEND_API_KEY")!;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

const iso = (unix: number) => new Date(unix * 1000).toISOString();

Deno.serve(async (req: Request) => {
  const secret = req.headers.get("x-webhook-secret");
  if (!secret || secret !== WEBHOOK_SECRET) return json({ error: "Unauthorized" }, 401);
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const stripe = getStripeClient();

  const { data: due, error } = await db.from("course_enrollments")
    .select("id, user_id, menu_item_id, email, name, access_token, stripe_subscription_id, renewal_check_after, menu_items(name)")
    .not("stripe_subscription_id", "is", null)
    .is("revoked_at", null)
    .lte("renewal_check_after", new Date().toISOString())
    .order("renewal_check_after")
    .limit(200);
  if (error) { console.error("club renewals lookup:", error.message); return json({ error: error.message }, 500); }

  let sent = 0, waiting = 0, ended = 0, failed = 0;
  // deno-lint-ignore no-explicit-any
  for (const e of (due ?? []) as any[]) {
    try {
      const { data: shop } = await db.from("profiles")
        .select("business_name, user_name, profile_slug, email, stripe_connect_account_id").eq("id", e.user_id).maybeSingle();
      if (!shop?.stripe_connect_account_id) { failed++; continue; }
      // deno-lint-ignore no-explicit-any
      const sub: any = await stripe.subscriptions.retrieve(
        e.stripe_subscription_id, { expand: ["latest_invoice"] }, { stripeAccount: shop.stripe_connect_account_id });

      if (["canceled", "unpaid", "incomplete_expired"].includes(sub.status)) {
        await db.from("course_enrollments").update({ renewal_check_after: null }).eq("id", e.id);
        ended++;
        continue;
      }
      // Stripe leaves a renewal invoice as a draft for about an hour, and
      // retries a card that fails over several days.
      const inv = sub.latest_invoice;
      const newPeriod = sub.current_period_end * 1000 > Date.parse(e.renewal_check_after);
      if (!newPeriod || inv?.status !== "paid") { waiting++; continue; }

      // Claimed before sending, so overlapping runs can't email twice.
      const next = iso(sub.current_period_end);
      const { data: claimed } = await db.from("course_enrollments")
        .update({ renewal_check_after: next, paid_through: next })
        .eq("id", e.id).eq("renewal_check_after", e.renewal_check_after).select("id");
      if (!claimed?.length) continue;
      if (!(inv.amount_paid > 0)) continue;   // a free period: nothing to receipt

      const shopName = shop.business_name?.trim() || shop.user_name?.trim() || "Your baker";
      const clubName = e.menu_items?.name ?? "your membership";
      // A pre-sale club's first charge is on opening day, not a renewal.
      const first = !!sub.trial_end && sub.trial_end === sub.current_period_start;
      const currency = String(inv.currency ?? "").toUpperCase();
      const amount = `${formatCents(inv.amount_paid)} ${currency}`;
      const identity = await customerEmailIdentity(db, e.user_id, shopName, shop.email);
      const row = (label: string, value: string) =>
        `<tr><td style="padding:6px 0;font-size:13.5px;color:#6B5F54;">${label}</td><td style="padding:6px 0;text-align:right;font-size:13.5px;color:#241712;">${value}</td></tr>`;

      const html = renderReceiptShell({
        docType: "Receipt",
        bakerName: shopName,
        bakerUrl: shop.profile_slug ? `https://bakeriapp.com/${encodeURIComponent(shop.profile_slug)}` : "https://bakeriapp.com",
        metaRowsHtml: [
          metaRow("", escapeHtml(formatDate(iso(inv.status_transitions?.paid_at ?? inv.created)))),
          metaRow("Email", escapeHtml(e.email)),
        ].join(""),
        heading: first ? "Your membership has started" : "Your membership has renewed",
        itemsHtml: await renderReceiptItemsHtml(db, e.user_id,
          [{ custom_name: clubName, quantity: 1, price_per_unit: inv.amount_paid / 100, menu_item_id: e.menu_item_id }], false, 0),
        sectionSubRowHtml: metaRow("", escapeHtml((e.name ?? "").trim() || e.email)),
        breakdownRowsHtml: [
          row("Paid by card", escapeHtml(amount)),
          // Cancelling keeps access until the period ends, with no next payment.
          sub.cancel_at_period_end ? row("Membership ends", escapeHtml(formatDate(next))) : row("Next payment", escapeHtml(formatDate(next))),
        ].join(""),
        footerHtml: `
          <a href="${escapeHtml(courseURL(e.access_token))}" style="display:block;margin-top:20px;padding:14px 22px;background:#241712;color:#fff;border-radius:9999px;text-decoration:none;font-weight:700;font-size:15px;text-align:center;">Open your membership</a>`,
        legalHtml: `
          <p style="color:#A89B8C;font-size:11.5px;line-height:1.5;margin-top:20px;">
            You can cancel any time from your membership page. Questions? Reply to this email — it reaches ${escapeHtml(shopName)} directly.
          </p>`,
      });

      const res = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${RESEND_API_KEY}`, "Idempotency-Key": `club-renewal-${inv.id}` },
        body: JSON.stringify({
          from: identity.from, reply_to: identity.reply_to, to: e.email,
          subject: `${first ? "Your membership has started" : "Your membership has renewed"} — ${clubName}`,
          html,
        }),
      });
      if (!res.ok) {
        // Put the claim back so tomorrow's run tries again.
        await db.from("course_enrollments").update({ renewal_check_after: e.renewal_check_after }).eq("id", e.id);
        throw new Error(`resend ${res.status}: ${(await res.text()).slice(0, 300)}`);
      }
      sent++;
    } catch (err) {
      failed++;
      console.error("club renewal failed:", e.id, err instanceof Error ? err.message : err);
    }
  }
  return json({ checked: due?.length ?? 0, sent, waiting, ended, failed });
});
