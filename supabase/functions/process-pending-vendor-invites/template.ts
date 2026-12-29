// Mirrors beta_invite_email.html (repo root) — kept in sync manually, same
// as send-vendor-ack-email/template.ts does for its own email. {{name}} and {{signup_url}} are
// the placeholders: the applicant's first name and their web sign-up link.
export const VENDOR_INVITE_EMAIL_TEMPLATE = `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0"/>
  <title>You're in — Bakerï Access, By Application Only</title>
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
    .step-desc a { color: #C9134F; }
    .step-link { display: inline-block; margin-top: 4px; font-size: 13px; font-weight: 700; color: #C9134F; text-decoration: none; }

    /* ── CTA ── */
    .cta-section { text-align: center; margin: 36px 0; padding: 36px 32px; background-color: #F6CFD7; border-radius: 16px; }
    .cta-section h2 { font-size: 22px; font-weight: 800; letter-spacing: -0.01em; color: #43202F; margin-bottom: 8px; }
    .cta-section p { font-size: 15px; color: #43202F; margin-bottom: 24px; }
    .cta-button {
      display: inline-block; background-color: #C9134F; color: #ffffff !important; text-decoration: none;
      font-size: 15px; font-weight: 700; padding: 15px 34px; border-radius: 999px;
    }
    .cta-section .cta-note { font-size: 12px; color: #6F4C5A; margin-top: 14px; margin-bottom: 0; line-height: 1.6; }

    /* ── Highlight box ── */
    .highlight-box { background-color: #FBF1F1; border: 1px solid #EBCDD3; border-radius: 14px; padding: 16px 20px; margin: 28px 0; }
    .highlight-box p { margin: 0; font-size: 14px; color: #14110e; font-weight: 500; line-height: 1.65; }

    /* ── Divider ── */
    .divider { border: none; border-top: 1px solid #EBCDD3; margin: 32px 0; }

    /* ── Sign-off ── */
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
      <div class="tagline">The Sweetest Way to Sell Local</div>
    </div>

    <!-- Card -->
    <div class="card">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr>
      <td height="6" style="height:6px;line-height:6px;font-size:0;background-color:#ECE5F5;width:34%;">&nbsp;</td>
      <td height="6" style="height:6px;line-height:6px;font-size:0;background-color:#BFE3DF;width:33%;">&nbsp;</td>
      <td height="6" style="height:6px;line-height:6px;font-size:0;background-color:#E91F63;width:33%;">&nbsp;</td>
    </tr></table>

    <div class="hero">
      <div class="hero-badge">By Application Only</div>
      <h1>{{name}}, your vendor application has been approved, and your Bakerï access is ready.</h1>
    </div>

    <!-- Body -->
    <div class="body">

      <p>
        We are pleased to inform you that your Bakerï Vendor Application has been accepted.
        You can get started right away — on iPhone, Android, or any computer.
      </p>

      <p>
        Getting set up takes about two minutes — just follow the three steps below.
      </p>

      <!-- Steps -->
      <div class="steps">

        <table class="step-table">
          <tr>
            <td class="step-number-cell"><span class="step-number">1</span></td>
            <td>
              <div class="step-title">Create your Bakerï account</div>
              <p class="step-desc">Use the button below — it's already set up with your email address.</p>
              <a class="step-link" href="{{signup_url}}">Create my account →</a>
            </td>
          </tr>
        </table>

        <table class="step-table">
          <tr>
            <td class="step-number-cell"><span class="step-number">2</span></td>
            <td>
              <div class="step-title">Pick your plan — free for 14 days</div>
              <p class="step-desc">Starter is $3 a month for custom orders, with customers paying you directly. Creator is $10 a month plus a 5% Bakerï fee per sale. Creator Pro is $30 a month with no Bakerï fee. Every plan is free for your first 14 days, and you can switch or cancel any time.</p>
            </td>
          </tr>
        </table>

        <table class="step-table">
          <tr>
            <td class="step-number-cell"><span class="step-number">3</span></td>
            <td>
              <div class="step-title">Get the iPhone app, or use Bakerï on the web</div>
              <p class="step-desc">On iPhone, install Apple's free <a href="https://apps.apple.com/app/testflight/id899247664">TestFlight</a> app, then <a href="https://testflight.apple.com/join/Vbvma852">get Bakerï</a> and sign in with the account you just made. On Android or a computer, Bakerï works right in your browser at bakeriapp.com/app.</p>
              <p class="step-desc">If you run into a problem, find something confusing, or want to suggest a feature, reply to this email or find us at @joinbakeri on Instagram.</p>
            </td>
          </tr>
        </table>

      </div>

      <!-- CTA -->
      <div class="cta-section">
        <h2>Ready to start using Bakerï?</h2>
        <p>Create your account to start your 14-day free trial.</p>
        <a class="cta-button" href="{{signup_url}}">
          Create my account →
        </a>
        <p class="cta-note">iPhone, Android or computer · 14 days free · No charge until your trial ends</p>
      </div>

      <hr class="divider"/>

      <p>
        We are always striving to improve the Bakerï experience. If anything catches
        your eye or you have thoughts along the way, we're always happy to hear from you.
        Just hit reply.
      </p>

      <p>We are thrilled to have you as part of this rapidly growing community of talented bakers.</p>

      <!-- Sign-off -->
      <p class="signoff-name">Sincerely,</p>
      <p class="signoff-title">The Bakerï Team</p>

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
