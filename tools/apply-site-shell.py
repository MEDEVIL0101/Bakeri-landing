"""Give every sub-page the homepage's header, footer and skin.

Run from the repo root:  python3 tools/apply-site-shell.py
Safe to re-run: pages that already have the shell are refreshed in place.
"""
import re, pathlib

FONT = '<link href="https://fonts.googleapis.com/css2?family=Figtree:wght@300;400;500;600;700&display=swap" rel="stylesheet" />'
CSS = '<link rel="stylesheet" href="/assets/site-v4/site-pages.css?v=5" />'

HEADER = '''<!-- bk-shell:header -->
<div class="bk-announce" role="note"><span class="star">✦</span>The Holiday Edit<span class="star">✦</span><span class="hide-sm">Open your storefront in time for the season. </span>14 days free<a data-ref href="https://bakeriapp.com/app/plan?all">Start now</a></div>
<header class="bk-nav" id="bk-nav"><div class="bk-nav-in">
<nav class="bk-links" aria-label="Main"><a href="/#why">Why Bakerï</a><a href="/#link">Link in bio</a><a href="/#checkout">Checkout</a></nav>
<a class="bk-brand" href="/" aria-label="Bakerï home"><img src="/assets/brand/bakeri-wordmark-filigree.png" alt="Bakerï" width="1100" height="582" /></a>
<div class="bk-auth"><a class="bk-signin" href="https://bakeriapp.com/app/login">Sign in</a><a class="bk-signup" data-ref href="https://bakeriapp.com/app/plan?all">Sign up</a></div>
</div></header>
<script>(function(){var n=document.getElementById('bk-nav');if(!n)return;var f=function(){n.classList.toggle('scrolled',scrollY>8)};f();addEventListener('scroll',f,{passive:true})})();</script>
<!-- /bk-shell:header -->'''

FOOTER = '''<!-- bk-shell:footer -->
<footer class="bk-foot"><div class="bk-foot-in">
<div class="bk-foot-top">
<a class="bk-foot-mark" href="/" aria-label="Bakerï home"></a>
<nav class="bk-foot-links" aria-label="Footer"><a href="https://bakeriapp.com/app/login">Sign in</a><a href="/referral-program.html">Referral program</a><a href="/community-growth-partners.html">Growth partners</a><a href="https://bakeriapp.com/app/partner/login">Partner login</a><a href="/blog/">Blog</a><a href="mailto:hello@bakeriapp.com">Help</a><a href="/privacy-policy.html">Privacy policy</a><a href="/terms-of-service.html">Terms and conditions</a><a href="/vendor-terms.html">Vendor terms</a><a href="/accessibility.html">Accessibility</a></nav>
</div>
<div class="bk-foot-bot"><span class="bk-foot-greet">Happy holidays from all of us at Bakerï</span><span>© 2026 Bakerï — All rights reserved</span><span>*Vendors are responsible for complying with all applicable food laws when selling food locally or shipping any food products.</span></div>
</div></footer>
<!-- /bk-shell:footer -->'''

LEGAL_TABS = [('privacy-policy.html','Privacy'),('terms-of-service.html','Terms'),('vendor-terms.html','Vendor terms'),('accessibility.html','Accessibility')]

PAGES = {
  'referral-program.html':'bk-page','community-growth-partners.html':'bk-page',
  'blog/index.html':'bk-page','blog/what-is-bakeri/index.html':'bk-page',
  'privacy-policy.html':'bk-legal','terms-of-service.html':'bk-legal',
  'vendor-terms.html':'bk-legal','accessibility.html':'bk-legal','404.html':'bk-404',
}

def strip_shell(s):
    s = re.sub(r'<!-- bk-shell:(\w+) -->.*?<!-- /bk-shell:\1 -->\n?', '', s, flags=re.S)
    s = re.sub(r'\s*<link[^>]*site-pages\.css[^>]*>', '', s)
    return s

for path, kind in PAGES.items():
    p = pathlib.Path(path); s = strip_shell(p.read_text())
    # fonts: swap the old Google Fonts link for Figtree, or add it
    if 'family=Figtree' not in s:
        s, n = re.subn(r'<link[^>]*fonts\.googleapis\.com/css2[^>]*>', FONT, s, count=1)
        if not n: s = s.replace('</head>', '  ' + FONT + '\n</head>', 1)
    s = s.replace('</head>', '  ' + CSS + '\n</head>', 1)
    # body class
    s = re.sub(r'<body(?![^>]*\bbk-)([^>]*)>', lambda m: '<body class="%s"%s>' % (kind, m.group(1)) if 'class=' not in m.group(1)
               else '<body%s>' % m.group(1).replace('class="', 'class="%s ' % kind), s, count=1)
    s = re.sub(r'(<body[^>]*>)', r'\1\n' + HEADER.replace('\\', '\\\\'), s, count=1)
    if kind == 'bk-404':
        s = re.sub(r'<body([^>]*)>\n(<!-- bk-shell:header -->.*?<!-- /bk-shell:header -->)\s*<div>.*?</div>\s*</body>',
                   lambda m: '<body%s>\n%s\n<main><span class="kick">Page not found</span><h1>This page has been eaten.</h1><p>The link may be old or mistyped. Let\'s get you back to the good stuff.</p><a class="btn" href="/">Back to Bakerï</a></main>\n%s\n</body>' % (m.group(1), m.group(2), FOOTER), s, count=1, flags=re.S)
        s = re.sub(r'\n\s*<style>\s*body \{ font-family: -apple-system.*?</style>', '', s, count=1, flags=re.S)
        if '<!-- bk-shell:footer -->' not in s:
            i = s.rfind('</body>'); s = s[:i] + FOOTER + '\n' + s[i:]
    else:
        i = s.rfind('</body>'); s = s[:i] + FOOTER + '\n' + s[i:]
    if kind == 'bk-legal':
        s = re.sub(r'<nav class="bk-legal-tabs".*?</nav>\n?', '', s, flags=re.S)
        tabs = ''.join('<a href="/%s"%s>%s</a>' % (h, ' aria-current="page"' if h == path else '', t) for h, t in LEGAL_TABS)
        s = s.replace('<div class="wrapper">', '<div class="wrapper">\n<nav class="bk-legal-tabs" aria-label="Legal">%s</nav>' % tabs, 1)
    p.write_text(s); print('ok', path)
