#!/usr/bin/env python3
"""Build the blog articles, the blog list, and their sitemap entries.

Run from the repo root:  python3 tools/build-blog.py && python3 tools/apply-site-shell.py
Edit the words in tools/blog/articles_*.py, never in blog/<slug>/index.html.
"""
import html, json, pathlib, re, sys
sys.path.insert(0, 'tools'); sys.dont_write_bytecode = True
from blog import articles_compare as C, articles_howto as H

PUBLISHED = '2026-12-29'; PUBLISHED_TXT = 'December 29, 2026'
MODIFIED = {}   # slug: (iso date, 'Month D, YYYY') when an article is revised
SITE = 'https://bakeriapp.com'; CSS = '/assets/site-v7/article.css?v=1'
# Photos: assets/blog/<slug>-{640,1200,1800}.webp and <slug>-share.jpg (1200x630, link previews).
# Made with Higgsfield (Muse Image 2.0): the people are not real customers, so never caption them as such.
PIC = {   # slug: (alt text, focal point for wide crops)
  'best-platform-for-home-bakers': ('A home baker in a pink apron smiling at her phone beside boxes of iced cookies and a cream cake', '50% 0%'),
  'hotplate-alternative': ('A home baker handing a ribboned pink cake box to a smiling neighbour at her front door', '50% 25%'),
  'stan-store-alternative-for-food-creators': ('A food creator filming with a phone on an overhead stand while she places raspberries on a lemon tart', '50% 10%'),
  'best-order-management-software-for-cottage-bakeries': ('A cottage baker in a mint apron checking a row of ribboned cake boxes against her tablet', '50% 0%'),
  'how-to-manage-custom-cake-orders': ('A baker piping pink buttercream onto a two-tier cake with a sketch of the design beside her', '50% 10%'),
  'how-to-sell-baked-goods-online': ('A home baker tying a ribbon around a box of cinnamon rolls, brownies and cookies', '50% 10%'),
  'how-to-sell-baking-courses-online': ('A father and daughter laughing as they pipe cupcakes along with a lesson on a laptop', '50% 40%'),
  'what-is-bakeri': ('Two makers at a market stall of cakes, macarons, jam, candles and soap, talking with a customer', '50% 45%'),
}
IMG = SITE + '/assets/og-image-2027.jpg'
def pic(slug, sizes, extra='loading="lazy" decoding="async"', alt=None):
    a, pos = PIC[slug]; a = a if alt is None else alt; b = '/assets/blog/%s-' % slug
    return ('<img src="%s1200.webp" srcset="%s640.webp 640w, %s1200.webp 1200w, %s1800.webp 1800w" sizes="%s" width="1200" height="803" alt="%s" style="object-position:%s" %s />'
            % (b, b, b, b, sizes, html.escape(a, quote=True), pos, extra))
def hero(slug):
    return '<figure class="art-pic">%s</figure>' % pic(slug, '(max-width:1040px) 100vw, 980px', 'fetchpriority="high"')
share = lambda slug: '%s/assets/blog/%s-share.jpg' % (SITE, slug)
ORDER = ['best-platform-for-home-bakers','hotplate-alternative','stan-store-alternative-for-food-creators',
  'best-order-management-software-for-cottage-bakeries','how-to-manage-custom-cake-orders',
  'how-to-sell-baked-goods-online','how-to-sell-baking-courses-online']
A = {a['slug']: a for a in C.ARTICLES + H.ARTICLES}
assert sorted(A) == sorted(ORDER)

base = pathlib.Path('blog/what-is-bakeri/index.html').read_text()
graph = json.loads(re.search(r'<script type="application/ld\+json">(.*?)</script>', base, re.S).group(1))['@graph']
ORG, APP = graph[0], graph[1]
e = lambda s: html.escape(s, quote=True)

def related(slug):
    i = ORDER.index(slug); picks = [ORDER[(i + k) % len(ORDER)] for k in (1, 2, 3)]
    return ''.join('<a class="rel %s" href="/blog/%s/">%s<span>%s</span><strong>%s</strong></a>' % (A[s]['tone'], s, pic(s, '(max-width:700px) 100vw, 240px', alt=''), A[s]['kick'], A[s]['h1']) for s in picks)

def page(a):
    url = '%s/blog/%s/' % (SITE, a['slug']); mod, mod_txt = MODIFIED.get(a['slug'], (PUBLISHED, PUBLISHED_TXT))
    ld = {'@context': 'https://schema.org', '@graph': [ORG, APP,
      {'@type': 'BlogPosting', '@id': url + '#article', 'headline': a['h1'], 'description': a['desc'], 'datePublished': PUBLISHED, 'dateModified': mod,
       'mainEntityOfPage': url, 'image': share(a['slug']), 'inLanguage': 'en', 'articleSection': a['kick'],
       'author': {'@id': SITE + '/#org'}, 'publisher': {'@id': SITE + '/#org'}, 'about': {'@id': SITE + '/#app'},
       'citation': [u for _, u in a['sources']]},
      {'@type': 'BreadcrumbList', 'itemListElement': [
        {'@type': 'ListItem', 'position': 1, 'name': 'Bakerï', 'item': SITE + '/'},
        {'@type': 'ListItem', 'position': 2, 'name': 'Blog', 'item': SITE + '/blog/'},
        {'@type': 'ListItem', 'position': 3, 'name': a['h1'], 'item': url}]},
      {'@type': 'FAQPage', 'mainEntity': [{'@type': 'Question', 'name': q, 'acceptedAnswer': {'@type': 'Answer', 'text': t}} for q, t in a['faq']]}]}
    faq = ''.join('<details><summary>%s</summary><p>%s</p></details>\n' % (e(q), e(t)) for q, t in a['faq'])
    src = ''.join('<li><a href="%s" rel="nofollow noopener" target="_blank">%s</a></li>' % (e(u), e(n)) for n, u in a['sources'])
    return f'''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>{e(a['title'])}</title>
<link rel="icon" type="image/png" href="/assets/favicon.png?v=20261229" />
<link rel="apple-touch-icon" href="/apple-touch-icon.png?v=20261229" />
<meta name="description" content="{e(a['desc'])}" />
<meta name="robots" content="index, follow, max-snippet:-1, max-image-preview:large" />
<link rel="canonical" href="{url}" />
<meta property="og:type" content="article" />
<meta property="og:site_name" content="Bakerï" />
<meta property="og:title" content="{e(a['title'])}" />
<meta property="og:description" content="{e(a['desc'])}" />
<meta property="og:url" content="{url}" />
<meta property="og:image" content="{share(a['slug'])}" />
<meta property="og:image:width" content="1200" />
<meta property="og:image:height" content="630" />
<meta property="og:image:alt" content="{e(PIC[a['slug']][0])}" />
<meta property="article:published_time" content="{PUBLISHED}" />
<meta property="article:modified_time" content="{mod}" />
<meta name="twitter:card" content="summary_large_image" />
<meta name="twitter:title" content="{e(a['title'])}" />
<meta name="twitter:description" content="{e(a['desc'])}" />
<meta name="twitter:image" content="{share(a['slug'])}" />
<link rel="preconnect" href="https://fonts.googleapis.com" />
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
<link href="https://fonts.googleapis.com/css2?family=Figtree:wght@300;400;500;600;700&display=swap" rel="stylesheet" />
<link rel="stylesheet" href="/assets/site-v3/for-creators-v3.css?v=29" />
<link rel="stylesheet" href="{CSS}" />
<script type="application/ld+json">
{json.dumps(ld, ensure_ascii=False, indent=1)}
</script>
</head>
<body class="bk-page">
<main>
<article>
<header class="art-head"><div class="wrap">
<nav class="crumbs" aria-label="Breadcrumb"><a href="/">Bakerï</a> <span aria-hidden="true">/</span> <a href="/blog/">Blog</a></nav>
<h1>{a['h1']}</h1>
<p class="art-meta">{a['kick']} · <time datetime="{mod}">{mod_txt}</time> · Bakerï team</p>
</div></header>
<div class="art-body">
{hero(a['slug'])}
<div class="wrap">
<div class="verdict {a['tone']}"><h2>The short answer</h2>{a['verdict']}</div>
{a['body'].strip()}

<h2>Quick answers</h2>
<div class="faq">
{faq}</div>

<div class="sources"><h2>Sources</h2>
<p>We make Bakerï, and the opinions here are ours. Prices and features for other companies come from their own pages, read on {PUBLISHED_TXT}. They can change, so check before you buy. Names belong to their owners.</p>
<ul>{src}</ul></div>

<div class="sign-off">
<div class="tag">See it for yourself.</div>
<p>Open your shop today and try every feature. Free for 14 days.</p>
<div class="so-cta"><a class="btn" data-ref href="https://bakeriapp.com/app/plan?all">Try Bakerï free for 14 days</a><a class="btn btn-line" href="/">See how it works</a></div>
</div>
<nav class="rels" aria-label="Keep reading"><h2>Keep reading</h2><div>{related(a['slug'])}</div></nav>
</div></div>
</article>
</main>
</body>
</html>
'''

for s in ORDER:
    d = pathlib.Path('blog') / s; d.mkdir(exist_ok=True); (d / 'index.html').write_text(page(A[s]))

# Blog list: the new articles first, then "What is Bakerï?" (written by hand)
lp = pathlib.Path('blog/index.html'); L = lp.read_text()
CARDS = [(s, A[s]['tone'], A[s]['kick'], A[s]['h1'], A[s]['card']) for s in ORDER] + [
  ('what-is-bakeri', 'lav', 'About Bakerï', 'Bakerï: the <span style="white-space:nowrap">all-in-one</span> commerce and business platform for creators and makers',
   'What Bakerï is, who it’s for, the three ways to sell on it (food, digital and physical), and how its pricing works.')]
posts = ''.join('<a class="post has-pic %s" href="/blog/%s/">\n<span class="post-pic">%s</span>\n<span class="post-txt"><span class="cat-k">%s</span>\n<h2>%s</h2>\n<p>%s</p>\n<span class="more">Read the article →</span></span>\n</a>\n'
  % (tone, s, pic(s, '(max-width:760px) 100vw, 540px', 'decoding="async"' if n < 2 else 'loading="lazy" decoding="async"', alt=''), k, h, p) for n, (s, tone, k, h, p) in enumerate(CARDS))
L, n = re.subn(r'(<section class="blog-list"><div class="wrap">\n).*?(</div></section>)', lambda m: m.group(1) + '<!-- cards: tools/build-blog.py -->\n' + posts + m.group(2), L, count=1, flags=re.S); assert n == 1
if CSS not in L: L = L.replace('</head>', '<link rel="stylesheet" href="%s" />\n</head>' % CSS, 1)
lp.write_text(L)

# "What is Bakerï?" is written by hand: only its photo and link preview are set here
wp = pathlib.Path('blog/what-is-bakeri/index.html'); W = wp.read_text(); w = 'what-is-bakeri'
if CSS not in W: W = W.replace('</head>', '<link rel="stylesheet" href="%s" />\n</head>' % CSS, 1)
W = re.sub(r'\n<figure class="art-pic">.*?</figure>', '', W, flags=re.S)
assert W.count('<div class="art-body"><div class="wrap">') + W.count('<div class="art-body">\n<div class="wrap">') == 1
W = re.sub(r'<div class="art-body">\n?<div class="wrap">', lambda m: '<div class="art-body">\n' + hero(w) + '\n<div class="wrap">', W, count=1)
W = W.replace(IMG, share(w)); W = re.sub(r'(og:image:alt" content=")[^"]*', lambda m: m.group(1) + html.escape(PIC[w][0], quote=True), W, count=1)
wp.write_text(W)

# Sitemap
sp = pathlib.Path('sitemap.xml'); S = sp.read_text()
S = re.sub(r'  <url>\s*<loc>%s/blog/(?:%s)/</loc>.*?</url>\n' % (re.escape(SITE), '|'.join(ORDER)), '', S, flags=re.S)
new = ''.join('  <url>\n    <loc>%s/blog/%s/</loc>\n    <lastmod>%s</lastmod>\n    <changefreq>monthly</changefreq>\n    <priority>0.8</priority>\n  </url>\n' % (SITE, s, MODIFIED.get(s, (PUBLISHED,))[0]) for s in ORDER)
mark = '  <url>\n    <loc>%s/blog/what-is-bakeri/</loc>' % SITE; assert S.count(mark) == 1
sp.write_text(S.replace(mark, new + mark))
print('built', len(ORDER))
