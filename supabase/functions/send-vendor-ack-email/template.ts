// Keep this in sync with /vendor_application_email.html at the repo root —
// that file is the design reference/preview copy; this is the bundled copy
// the edge function actually sends (Supabase only deploys files inside the
// function's own directory, so it can't read the repo-root file at runtime).

export const VENDOR_ACK_EMAIL_TEMPLATE = `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0"/>
  <title>Application received — Bakerï</title>
  <style>
    * { margin: 0; padding: 0; box-sizing: border-box; }

    body {
      background-color: #F4DFDF;
      font-family: "Helvetica Neue", Helvetica, Arial, sans-serif;
      color: #14110e;
      -webkit-font-smoothing: antialiased;
    }

    .wrapper { max-width: 600px; margin: 0 auto; padding: 32px 12px; }

    /* ── Header ── */
    .header { text-align: center; padding: 8px 0 24px; }
    .card { background-color: #ffffff; border-radius: 20px; overflow: hidden; }
    .tagline {
      font-size: 11px; letter-spacing: 0.2em; text-transform: uppercase;
      color: #6F4C5A; margin-top: 12px; font-weight: 700;
    }

    /* ── Hero band ── */
    .hero { background-color: #ffffff; padding: 40px 48px 0; text-align: left; }
    .hero-badge { color: #D6155A; font-size: 12px; font-weight: 700; letter-spacing: 0.08em; text-transform: uppercase; margin-bottom: 8px; }
    .hero h1 { font-size: 28px; font-weight: 800; line-height: 1.25; letter-spacing: -0.01em; color: #14110e; margin-bottom: 0; }

    /* ── Body ── */
    .body { background-color: #ffffff; padding: 24px 48px 40px; }
    p { font-size: 16px; line-height: 1.8; color: #3d353f; margin-bottom: 20px; }
    p strong { color: #14110e; }

    /* ── Application summary ── */
    .summary { background-color: #FBF1F1; border: 1px solid #EBCDD3; border-radius: 14px; padding: 16px 20px; margin: 28px 0; }
    .summary p { margin: 0; font-size: 14px; color: #14110e; font-weight: 500; line-height: 1.65; }
    .summary p + p { margin-top: 6px; }
    .summary strong { color: #C9134F; }

    /* ── Steps ── */
    .steps { margin: 32px 0; background-color: #ffffff; border-radius: 14px; padding: 26px 26px 6px; border: 1px solid #EBCDD3; }
    .step-table { width: 100%; margin-bottom: 24px; border-collapse: collapse; }
    .step-number-cell { width: 42px; vertical-align: top; padding-top: 1px; padding-right: 14px; }
    .step-number {
      display: inline-block; width: 30px; height: 30px; background-color: #C9134F; color: #ffffff;
      border-radius: 50%; font-size: 13px; font-weight: 700; text-align: center; line-height: 30px;
    }
    .step-title { font-size: 15px; font-weight: 700; color: #14110e; margin-bottom: 4px; }
    .step-desc { font-size: 14px; line-height: 1.65; color: #3d353f; margin: 0 0 6px; }

    /* ── CTA ── */
    .cta-section { text-align: center; margin: 36px 0; padding: 36px 32px; background-color: #F6CFD7; border-radius: 16px; }
    .cta-section h2 { font-size: 22px; font-weight: 800; letter-spacing: -0.01em; color: #43202F; margin-bottom: 8px; }
    .cta-section p { font-size: 15px; color: #43202F; margin-bottom: 24px; }
    .cta-button {
      display: inline-block; background-color: #C9134F; color: #ffffff !important; text-decoration: none;
      font-size: 15px; font-weight: 700; padding: 15px 34px; border-radius: 999px;
    }
    .cta-section .cta-note { font-size: 12px; color: #6F4C5A; margin-top: 14px; margin-bottom: 0; line-height: 1.6; }

    /* ── Divider ── */
    .divider { border: none; border-top: 1px solid #EBCDD3; margin: 32px 0; }

    /* ── Sign-off ── */
    .signoff-table { width: 100%; border-collapse: collapse; margin-top: 28px; }
    .signoff-photo-cell { width: 72px; vertical-align: middle; padding-right: 16px; }
    .signoff-photo-cell img {
      width: 64px; height: 64px; border-radius: 50%; object-fit: cover; object-position: center 15%;
      border: 2px solid #C9134F; display: block;
    }
    .signoff-name { font-size: 15px; font-weight: 700; color: #14110e; margin: 0 0 2px; }
    .signoff-title { font-size: 13px; color: #6F4C5A; font-weight: 500; margin: 0; }

    /* ── Footer ── */
    .footer { padding: 24px 24px 8px; text-align: center; }
    .footer p { font-size: 12px; color: #6F4C5A; margin-bottom: 6px; line-height: 1.6; }
    .footer p:last-child { margin-bottom: 0; }
    .footer a { color: #6F4C5A; text-decoration: underline; }

    @media (max-width: 480px) {
      .hero { padding: 32px 24px 0; }
      .body { padding: 20px 24px 32px; }
      .hero h1 { font-size: 24px; }
      .cta-section { padding: 28px 20px; }
      .footer { padding: 24px 28px; }
      .steps { padding: 24px 20px 4px; }
    }
  </style>
</head>
<body>
  <div class="wrapper">

    <!-- Header -->
    <div class="header">
      <a href="https://bakeriapp.com"><img src="https://bakeriapp.com/assets/site-v3/bakeri-wordmark.png" width="152" height="38" alt="Bakerï" style="display:block;width:152px;height:auto;border:0;margin:0 auto;" /></a>
      <div class="tagline">For Bakers</div>
    </div>

    <!-- Card -->
    <div class="card">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr>
      <td height="6" style="height:6px;line-height:6px;font-size:0;background-color:#ECE5F5;width:34%;">&nbsp;</td>
      <td height="6" style="height:6px;line-height:6px;font-size:0;background-color:#BFE3DF;width:33%;">&nbsp;</td>
      <td height="6" style="height:6px;line-height:6px;font-size:0;background-color:#E91F63;width:33%;">&nbsp;</td>
    </tr></table>

    <div class="hero">
      <div class="hero-badge">Application received</div>
      <h1>Thanks for applying, {{first_name}}.</h1>
    </div>

    <!-- Body -->
    <div class="body">

      <p>
        I'm Diana, the co-founder of Bakerï. Thank you for applying to bring <strong>{{bakery_name}}</strong>
        onto the platform — I read every application myself, so it may take a few days to get back to you.
      </p>

      <div class="summary">
        <p><strong>Bakery:</strong> {{bakery_name}}</p>
        <p><strong>What you bake:</strong> {{bake_types}}</p>
      </div>

      <!-- Steps -->
      <div class="steps">

        <table class="step-table">
          <tr>
            <td class="step-number-cell"><span class="step-number">1</span></td>
            <td>
              <div class="step-title">We review your application</div>
              <p class="step-desc">I look at your bakery, your socials, and what you bake to make sure it's a good fit for Bakerï.</p>
            </td>
          </tr>
        </table>

        <table class="step-table">
          <tr>
            <td class="step-number-cell"><span class="step-number">2</span></td>
            <td>
              <div class="step-title">We reach out</div>
              <p class="step-desc">If you're a fit, I'll email you at this address within a few days to get you set up as a vendor.</p>
            </td>
          </tr>
        </table>

        <table class="step-table">
          <tr>
            <td class="step-number-cell"><span class="step-number">3</span></td>
            <td>
              <div class="step-title">You start selling</div>
              <p class="step-desc">Once approved, you'll be able to list ready-now items, take pre-orders, and manage custom orders on Bakerï.</p>
            </td>
          </tr>
        </table>

      </div>

      <!-- CTA -->
      <div class="cta-section">
        <h2>While you wait</h2>
        <p>Follow along for a peek behind the counter at other bakeries on Bakerï.</p>
        <a class="cta-button" href="https://instagram.com/joinbakeri">Follow @joinbakeri →</a>
        <p class="cta-note">We'll be in your inbox the moment your application is reviewed.</p>
      </div>

      <hr class="divider"/>

      <p>
        If anything about your application changes in the meantime — your bakery name, contact info,
        or what you bake — just reply to this email and let me know.
      </p>

      <p>Thank you so much for applying.</p>

      <!-- Sign-off -->
      <table class="signoff-table">
        <tr>
          <td class="signoff-photo-cell">
            <img
              src="https://aqhebjxaynvtvurwedrl.supabase.co/storage/v1/object/public/assets/Diana%20Headshot.jpeg"
              alt="Diana"
            />
          </td>
          <td>
            <p class="signoff-name">Diana</p>
            <p class="signoff-title">Co-founder, Bakerï</p>
          </td>
        </tr>
      </table>

    </div>

    </div>

    <!-- Footer -->
    <div class="footer">
      <p>
        You're receiving this because you applied to become a vendor at
        <a href="https://bakeriapp.com">bakeriapp.com</a>.
      </p>
      <p>
        Questions? Reply to this email or find us at
        <a href="https://instagram.com/joinbakeri">@joinbakeri</a> on Instagram
      </p>
    </div>

  </div>
</body>
</html>
`;
