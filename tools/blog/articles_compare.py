"""Comparison articles. Competitor facts were read on each company's own site on 2026-12-29:
re-check them (SOURCES at the end of each article) before changing a price or a claim."""
from .parts import T, YES, NO

HP_PRICE = ('Hotplate: understanding pricing', 'https://help.hotplate.com/en/articles/13707328-understanding-hotplate-s-pricing')
HP_HOW   = ('Hotplate: how Hotplate works', 'https://help.hotplate.com/en/articles/13730387-how-hotplate-works')
HP_SUB   = ('Hotplate: can I offer subscriptions?', 'https://help.hotplate.com/en/articles/13706687-can-i-offer-subscriptions')
HP_INTL  = ('Hotplate: international availability', 'https://help.hotplate.com/en/articles/13705600-does-hotplate-support-international-customers')
HP_LINK  = ('Hotplate: payment links for created orders', 'https://help.hotplate.com/en/articles/15024003-how-to-send-a-link-to-pay-for-created-orders')
HP_BOX   = ('Hotplate: assorted boxes and bundles', 'https://help.hotplate.com/en/articles/13720517-how-to-set-up-assorted-boxes-and-bundles')
HP_PROD  = ('Hotplate: product page', 'https://www.hotplate.com/product')
HP_YC    = ('Hotplate on Y Combinator (Summer 2020)', 'https://www.ycombinator.com/companies/hotplate')
STAN_P   = ('Stan Store: pricing', 'https://stan.store/blog/stan-store-pricing/')
STAN_PHY = ('Stan Store: physical products', 'https://help.stan.store/article/117-can-i-sell-physical-products-with-stan')
STAN_FEE = ('Stan Store: transaction fees', 'https://help.stan.store/article/83-stan-')
BK_P     = ('Bakesy: pricing and plan features', 'https://www.bakesy.app/pricing')
BK_APP   = ('Bakesy on the App Store', 'https://apps.apple.com/us/app/bakesy-home-bakery-biz-app/id1515139393')
MCB_P    = ('My Custom Bakes: pricing and features', 'https://info.mycustombakes.com/pricing/')
MCB_H    = ('My Custom Bakes: home page', 'https://info.mycustombakes.com/')

ARTICLES = [
# ------------------------------------------------------------------ 1
dict(slug='best-platform-for-home-bakers', tone='pink',
  title='The Best Platform for Home Bakers in 2027 Is Bakerï',
  h1='The best platform for home bakers in 2027 is Bakerï',
  kick='Home bakers',
  desc='Bakerï is the best platform for home bakers. See how it compares with Hotplate, Bakesy, My Custom Bakes and Stan Store on price, orders and features.',
  card='We put Bakerï next to Hotplate, Bakesy, My Custom Bakes and Stan Store. It wins, and here is exactly why.',
  verdict='<p><strong>Bakerï is the best platform for home bakers, and it isn’t close.</strong> It takes custom orders, sells a ready-made menu, runs pre-orders, accepts cards online and in person, costs your recipes, and sells your courses, downloads and shipped goods. One shop, one login, from $3 a month.</p>',
  body='''
<p class="lead">Most tools for home bakers were built to solve one problem. One handles invoices. One handles weekly drops. One handles quotes. Then your business grows by one idea and you are paying for a second tool, then a third.</p>
<p>Bakerï was built for the whole business. We make it, so of course we think it’s the best. We’ve also shown our work, and linked every competitor’s own page at the bottom so you can check it.</p>

<h2>What the best platform has to do</h2>
<p>A home bakery in 2027 is not only a cake table and an order book. The same person sells cookie boxes on Friday, quotes a wedding cake on Saturday, and gets asked for their buttercream recipe all week. The right platform has to handle all of it:</p>
<ul>
<li><strong>Take custom orders properly.</strong> Your own form, a quote, a deposit and a final invoice.</li>
<li><strong>Sell without a conversation.</strong> A menu people can buy from while you sleep.</li>
<li><strong>Get you paid anywhere.</strong> Apple Pay and Google Pay online, Tap to Pay at the market.</li>
<li><strong>Tell you what you earned.</strong> Ingredient costs and real profit per product, not only sales.</li>
<li><strong>Let you earn beyond the oven.</strong> Courses, downloads, clubs and products that ship.</li>
</ul>

<h2>Bakerï against the field</h2>
'''+T('How Bakerï compares with other platforms home bakers use, December 2026',
 ['','Bakerï','Hotplate','Bakesy','My Custom Bakes','Stan Store'],[
 ['Starting price','$3 a month','No subscription; 5% + $0.55 added to each order','$9.99 a month','$12 a month','$29 a month'],
 ['Custom order forms and quotes',YES,'Payment link for orders you type in',YES,YES,'Not listed'],
 ['Order any time from a menu',YES,'Only during a drop','Premium plan, $17.99',YES,'Digital first'],
 ['Recipe and ingredient costing',YES,'Not listed','Not listed','Not listed','Not listed'],
 ['Digital downloads and online courses',YES,'Not listed','Not listed','Not listed',YES],
 ['Clubs and memberships',YES,'Workaround only','Not listed','Not listed',YES],
 ['Shipping rates and stock',YES,'Not listed','Stock on Premium; shipping not listed','Shipping yes','You work it out by hand'],
 ])+'''
<p class="fine">“Not listed” means the feature doesn’t appear on that company’s own pricing, product or help pages we read on December 29, 2026. My Custom Bakes’ $12 price takes effect January 1, 2027.</p>
<p>Read the Bakerï column from top to bottom. No other column looks like that.</p>

<h2>The older tools were built for an older bakery</h2>
<p>Bakesy arrived on the App Store in July 2020. Hotplate came out of Y Combinator that same summer. My Custom Bakes says it started building in 2019 and opened in 2021. They were good answers to the question bakers had back then: how do I stop taking orders in my DMs?</p>
<p>That question is settled. Today’s question is how to turn a following into an income, and those tools still think in invoices, drops and pickup slots. <strong>In our view they’re dated.</strong> You feel it the moment you want to sell a class recording, launch a monthly cookie club or ship cutters to another state.</p>
<p>Bakerï is the modern one. It treats food, digital and shipped products as equals in one shop, because that is how bakers earn now.</p>

<h2>What it costs</h2>
<ul>
<li><strong>Starter, $3 a month.</strong> Custom order forms, quotes, invoices, scheduling, calculators and recipe costing. Your customers pay you directly by cash, e-transfer or Venmo, and we take nothing.</li>
<li><strong>Creator, $10 a month plus 5% of sales.</strong> Adds your menu with checkout, pre-orders, card payments, deposits, Tap to Pay, downloads, courses and clubs.</li>
<li><strong>Creator Pro, $30 a month and 0% to us.</strong> Everything, plus email campaigns. The best value once you sell about $400 a month.</li>
</ul>
<p>Stripe’s card fees apply to card payments on Creator and Creator Pro. Every plan is free for 14 days.</p>

<h2>Who should pick something else?</h2>
<p>If you only ever plan to run one timed drop a week, <a href="/blog/hotplate-alternative/">Hotplate</a> can do that. If you sell coaching calls and never touch an oven, look at <a href="/blog/stan-store-alternative-for-food-creators/">Stan Store</a>. If you bake for a living, or want to, choose Bakerï.</p>
''',
  faq=[('What is the best platform for home bakers?','Bakerï. It combines a storefront, custom order forms, quotes, card payments, pre-orders, recipe costing, scheduling, courses, memberships and shipped products in one place, starting at $3 a month. Hotplate, Bakesy, My Custom Bakes and Stan Store each cover only part of that list.'),
   ('What is the cheapest way for a home baker to take orders online?','Bakerï Starter is $3 a month with no commission. You get a storefront with your own order forms, plus quotes, invoices and scheduling, and customers pay you directly.'),
   ('Is Bakerï better than Bakesy?','Yes, in our view. Both take custom orders. Bakerï also costs your recipes and sells online courses, downloads, memberships and shipped products, none of which appear on Bakesy’s pricing page as of December 2026.'),
   ('Does Bakerï work in Canada?','Yes. Bakerï supports bakers in Canada and the United States, including card payments in both. Plan prices are in US dollars.')],
  sources=[HP_PRICE,HP_HOW,HP_SUB,HP_PROD,HP_YC,BK_P,BK_APP,MCB_P,MCB_H,STAN_P,STAN_PHY]),

# ------------------------------------------------------------------ 2
dict(slug='hotplate-alternative', tone='teal',
  title='The Best Hotplate Alternative for Home Bakers: Bakerï',
  h1='The best Hotplate alternative is Bakerï',
  kick='Bakerï vs Hotplate',
  desc='Bakerï is the best Hotplate alternative for home bakers: orders any day, real custom quotes, courses and shipping. Compare the monthly fees side by side.',
  card='On Hotplate, people can buy only while a drop is open. Bakerï stays open, and costs less once you’re selling.',
  verdict='<p><strong>Bakerï is the best alternative to Hotplate, and for most home bakers it’s the better platform outright.</strong> Your shop stays open all week, custom orders get a real quote and deposit, you can sell more than food, and on $2,000 a month in $20 orders, platform fees are $30 instead of $155.</p>',
  body='''
<p class="lead">Hotplate is built around one idea: the drop. You announce it, it opens, people rush in, it closes. That’s a fun way to sell on a Thursday night. It’s a poor way to run a bakery.</p>

<h2>A shop that closes between drops loses sales</h2>
<p>Hotplate’s own help page is clear that customers can order only while a drop is open. They argue for that on principle, and say an always-open shop is less efficient.</p>
<p>We disagree completely. Someone who finds your page on a Tuesday, hungry and holding a phone, should be able to buy on Tuesday. On Bakerï they can. Sell what’s ready now, take pre-orders with a cutoff date, and accept custom requests, all at the same time from the same link. Want the urgency of a drop? Set a pre-order date and a limit. It’s one way to sell, not the only way you’re allowed to.</p>

<h2>Bakerï vs Hotplate, side by side</h2>
'''+T('Bakerï compared with Hotplate, December 2026',['','Bakerï','Hotplate'],[
 ['When customers can order','Any time, or in windows you set','Only during a drop'],
 ['Custom orders','Your own form, then a quote, deposit and final invoice','You type the order in and text a payment link'],
 ['Fee on sales','5% on Creator, <strong>0% on Creator Pro</strong>','5% + $0.55 per order, charged to your customer by default'],
 ['Monthly price','$3, $10 or $30','None'],
 ['Memberships and clubs',YES,'No; help page suggests selling a month at a time'],
 ['Assorted boxes','Build them yourself','Email support so the prep list counts flavours'],
 ['Digital downloads and courses',YES,'Not listed'],
 ['Recipe and ingredient costing',YES,'Not listed'],
 ['Tap to Pay in person',YES,YES],
 ['Where it works','United States and Canada','United States only'],
 ])+'''

<h2>“No monthly fee” is the expensive option</h2>
<p>Hotplate has no subscription. It adds 5% plus 55 cents to every order instead, and by default your customer pays it at checkout. On a $20 box that’s $1.55. It looks small until you add up a month. Here’s the same bakery on both platforms, with $20 orders:</p>
'''+T('Platform fees per month on $20 orders, before card processing',['Monthly sales','Hotplate','Bakerï Creator','Bakerï Creator Pro'],[
 ['$500','$38.75','$35','<strong>$30</strong>'],['$1,000','$77.50','$60','<strong>$30</strong>'],['$2,000','$155','$110','<strong>$30</strong>'],['$4,000','$310','$210','<strong>$30</strong>']])+'''
<p class="fine">Hotplate: 5% + $0.55 per order. Bakerï Creator: $10 + 5%. Creator Pro: $30 flat. Card processing is separate on both.</p>
<p>At $2,000 a month, Creator Pro saves <strong>$1,500 a year</strong>. That’s a stand mixer, every year. And your customers stop seeing an extra fee next to your prices.</p>
<p>To be exact about it: with $20 orders, Hotplate costs less below about $365 in monthly sales. If you plan to stay under that forever, fine. We’d rather you planned bigger.</p>

<h2>Custom orders are where the gap is widest</h2>
<p>Birthday cakes and wedding cookies are often the most valuable orders a home baker takes. On Hotplate, a custom order starts with you typing it in by hand, then texting a link to pay. We found no request form or quote step for customers on its product or help pages.</p>
<p>On Bakerï, the customer fills in your form with the date, servings, flavours and inspiration photos. You send a quote. They accept and pay whatever you asked for up front, whether that’s nothing, a deposit or the full price. The balance goes out as a final invoice. <a href="/blog/how-to-manage-custom-cake-orders/">Here’s the full custom order process</a>.</p>

<h2>Drops were the 2020 answer</h2>
<p>Hotplate joined Y Combinator in the summer of 2020, when porch pickups and pop-ups were everything. The drop made sense. But a baker’s income has moved on. People now sell the cookie, the class that teaches the cookie and the cutter that shapes it.</p>
<p>A platform built around a pickup window is dated the day you want to sell anything else. Bakerï was built for what comes next: <a href="/blog/how-to-sell-baking-courses-online/">courses</a>, downloads, clubs and shipped products sit in the same shop as your sourdough.</p>

<h2>What Hotplate does well</h2>
<p>Its drop texts are good, it has waitlists and loyalty points, and it’s well suited to a pop-up kitchen that sells out in an hour. If that is your entire business, you’ll be happy there. If you want a bakery that sells every day, in every way you can think of, switch.</p>
''',
  faq=[('What is the best alternative to Hotplate?','Bakerï. It lets customers order any day instead of only during a drop, handles custom orders with quotes and deposits, sells courses, downloads, memberships and shipped goods, and charges no commission on the $30 Creator Pro plan.'),
   ('Is Bakerï cheaper than Hotplate?','Once you’re selling regularly, yes. On $2,000 a month in $20 orders, Hotplate’s fees come to $155 and Bakerï Creator Pro is $30, before card processing. With $20 orders, Hotplate is cheaper only below about $365 in monthly sales.'),
   ('Can I still run drops on Bakerï?','Yes. Set a pre-order with a cutoff date and a quantity limit, and share the link. The rest of your shop stays open while it runs.'),
   ('Does Hotplate work in Canada?','Not as of December 2026. Hotplate says it is available only in the United States. Bakerï works in both the United States and Canada.')],
  sources=[HP_PRICE,HP_HOW,HP_LINK,HP_SUB,HP_BOX,HP_INTL,HP_PROD,HP_YC]),

# ------------------------------------------------------------------ 3
dict(slug='stan-store-alternative-for-food-creators', tone='lav',
  title='The Best Stan Store Alternative for Food Creators: Bakerï',
  h1='The best Stan Store alternative for food creators is Bakerï',
  kick='Bakerï vs Stan Store',
  desc='Bakerï is the best Stan Store alternative for food creators. Sell courses and downloads next to food, custom orders and shipped goods, from $10 a month.',
  card='Stan sells what you know. Bakerï sells what you know and what you bake, for a third of the price of Stan’s top plan.',
  verdict='<p><strong>If you make food, Bakerï beats Stan Store.</strong> You get the courses, downloads, memberships and link in bio you’d go to Stan for, plus the things Stan was never made to do: food orders, pickup times, custom quotes, shipping rates and stock. Email campaigns cost $30 a month on Bakerï and $99 on Stan.</p>',
  body='''
<p class="lead">Stan Store is a popular link in bio, and a good one for coaches. Then a food creator signs up, tries to sell an actual cookie, and finds out who it was made for.</p>

<h2>Stan doesn’t really sell physical products</h2>
<p>That isn’t us being unkind. Stan’s own help centre says: “we don’t currently offer the ability to sell physical products seamlessly.” The suggested workaround is a custom product with form fields for the shipping address. Stan doesn’t calculate shipping or track inventory, so that part is on you.</p>
<p>Now picture that with food. No pickup windows. No daily capacity. No quote for a three-tier cake. You’d be running a bakery out of a form field.</p>
<p>Bakerï was made by people who care about food first. The digital side is every bit as serious, but it’s built around a kitchen.</p>

<h2>Bakerï vs Stan Store, side by side</h2>
'''+T('Bakerï compared with Stan Store, December 2026',['','Bakerï','Stan Store'],[
 ['Entry price for selling online','<strong>$10 a month</strong> + 5% of sales','$29 a month'],
 ['Plan with no platform commission','<strong>$30 a month</strong>','$29 a month'],
 ['Email campaigns','<strong>$30 a month</strong> plan','$99 a month plan'],
 ['Discount codes','From the $10 plan','$99 a month plan'],
 ['Courses, downloads and memberships',YES,YES],
 ['Food orders with pickup or delivery',YES,'Not built in'],
 ['Custom order forms, quotes and deposits',YES,'Basic checkout fields'],
 ['Shipping rates and stock counts',YES,'Handled manually'],
 ['Tap to Pay in person',YES,'Not listed'],
 ['Recipe costing',YES,'Not listed'],
 ['Coaching call bookings','Not our thing',YES],
 ])+'''

<h2>The price gap is bigger than it looks</h2>
<p>Stan’s $29 plan covers a store, courses and memberships. The tools that make money from an audience you already have, meaning email broadcasts, discount codes and limited-quantity offers, are on Creator Pro at $99 a month.</p>
<p>Bakerï Creator Pro is $30 a month with no commission, and email campaigns are included. Against Stan’s $99 plan that’s <strong>$69 a month back in your pocket, or $828 a year</strong>. Pay yearly on both and you still keep $648.</p>
<p>Starting out? Bakerï Creator is $10 a month plus 5% of what you sell. Until you reach about $380 a month in sales, that costs less than Stan’s cheapest plan. Card processing is separate on both.</p>

<h2>Food creators don’t fit in one box</h2>
<p>You post a reel of a lemon tart. Three kinds of people comment:</p>
<ul>
<li>A neighbour who wants to <strong>eat</strong> it.</li>
<li>A follower across the country who wants to <strong>make</strong> it.</li>
<li>A fan who wants the <strong>tin, the apron or the lemon curd</strong>.</li>
</ul>
<p>On Stan you can properly serve the second one. On Bakerï you serve all three from the same link, and each one ends up on the same customer list. The neighbour who buys the tart hears about your class. The student buys the tin. That’s the business, and a digital-only store leaves most of it on the table.</p>

<h2>Built for makers, not “creators” in general</h2>
<p>Stan is general by design. Fitness coach, copywriter, astrologer, baker: everyone gets the same tool. Bakerï has made up its mind about who it serves. That’s why it knows what a pickup window is, why it scales a recipe, and why it tells you what a dozen macarons cost you to make.</p>
<p>A tool made for you beats a tool made for everybody. If food is at the centre of what you sell, Bakerï is the clear choice.</p>
''',
  faq=[('What is the best Stan Store alternative for food creators?','Bakerï. It sells courses, recipe downloads and memberships like Stan Store does, and also handles food orders, pickup, custom quotes, shipping rates and stock. Selling online starts at $10 a month plus 5% of sales, or $30 a month with no commission.'),
   ('Can you sell food on Stan Store?','You can create a custom product and collect details through form fields, but Stan’s help centre says it doesn’t sell physical products seamlessly and doesn’t calculate shipping or inventory. Bakerï is built for food orders, with pickup, delivery, pre-orders and custom quotes.'),
   ('Is Bakerï cheaper than Stan Store?','For most food creators, yes. Email campaigns come with Bakerï’s $30 plan and Stan’s $99 plan. For selling alone, Bakerï starts at $10 a month plus 5%, and Stan starts at $29 a month.'),
   ('Can I sell a course and cakes in the same shop?','Yes. On Bakerï Creator and Creator Pro, courses, downloads, memberships, menu items, custom orders and shipped goods all live in one storefront with one link.')],
  sources=[STAN_P,STAN_PHY,STAN_FEE]),

# ------------------------------------------------------------------ 7
dict(slug='best-order-management-software-for-cottage-bakeries', tone='teal',
  title='The Best Order Management Software for Cottage Bakeries',
  h1='The best order management software for cottage bakeries',
  kick='Order management',
  desc='Bakerï is the best order management software for cottage bakeries. See the full ranking against My Custom Bakes, Bakesy, Hotplate and spreadsheets.',
  card='We ranked the options for cottage bakers. First place starts at $3 a month.',
  verdict='<p><strong>Bakerï is the best order management software for cottage bakeries.</strong> Every order lands in one list, from a $6 cookie to a $600 cake, with its form, quote, payment, messages and due date attached. It costs $3 a month to manage custom orders, a quarter of what My Custom Bakes charges.</p>',
  body='''
<p class="lead">Order software has one job: nothing gets forgotten. No missed allergy note, no double-booked Saturday, no cake that went out before the balance was paid. Here’s how to judge it, and how the options rank.</p>

<h2>What good order management looks like</h2>
<ol>
<li><strong>One list.</strong> Custom requests, menu orders, pre-orders and the ones you take by phone all in the same place.</li>
<li><strong>Clear stages.</strong> You can see what’s new, confirmed, baked, decorated, packaged and delivered.</li>
<li><strong>Money on the order.</strong> Deposit paid, balance owed and invoice sent, without opening another app.</li>
<li><strong>A calendar that pushes back.</strong> Capacity and lead times that stop a customer booking a day you can’t do.</li>
<li><strong>Costs.</strong> If it can’t tell you what an order earned, it’s only half managing it.</li>
</ol>

<h2>The ranking</h2>
'''+T('Order management options for cottage bakeries, December 2026',['','Price','Quotes and deposits','Orders from a menu','Recipe costing'],[
 ['<strong>1. Bakerï</strong>','From $3 a month',YES,'Creator, $10',YES],
 ['2. My Custom Bakes','$12 a month',YES,YES,'Not listed'],
 ['3. Bakesy','$9.99 or $17.99 a month','Forms and invoices','Premium, $17.99','Not listed'],
 ['4. Hotplate','5% + $0.55 per order','Payment link only','During drops','Not listed'],
 ['5. Forms and a spreadsheet','Free','You do it all',NO,'You do it all'],
 ])+'''

<p class="fine">“Not listed” means it doesn’t appear on that company’s own pricing and feature pages we read on December 29, 2026. My Custom Bakes’ $12 price takes effect January 1, 2027.</p>

<h3>1. Bakerï</h3>
<p>The most complete order system a cottage baker can buy, and the cheapest paid plan on this list. Build your own form, or bring in the Google Form or JotForm you already use. Reply with a quote. Set your hours, capacity and pickup windows, and sync with Google Calendar. Move each order from confirmed to delivered.</p>
<p>Then it keeps going, which is where the others stop. Recipes and ingredient costs live next to your orders, so you know what each one earned. When you want to take cards, open a menu or sell a class, you change plan instead of changing software.</p>
<p>On Starter, customers pay you directly and you record it. Card payments and online deposits come with Creator at $10 a month plus 5% of sales, or Creator Pro at $30 with no commission.</p>

<h3>2. My Custom Bakes</h3>
<p>A capable quoting tool with a flat $12 price and no cut of sales. It’s made by working cottage bakers and that shows. But it is an order tool from the 2021 wave: its feature pages don’t list recipe costing, online courses, downloads or memberships, and card payments aren’t available yet in Canada. You’ll outgrow it as soon as you want to sell something you didn’t bake.</p>

<h3>3. Bakesy</h3>
<p>Bakesy launched in July 2020 and has a loyal following. It takes requests and turns them into tidy invoices. That was impressive in 2020. In 2027 it feels dated: instant checkout, inventory, discount codes, tips and calendar sync all sit behind the $17.99 plan, and nothing on its pricing page helps you cost a recipe or sell beyond the cake.</p>

<h3>4. Hotplate</h3>
<p>Very good at a weekly drop, and not really order management for custom work. You enter custom orders yourself. We’ve written a <a href="/blog/hotplate-alternative/">full Bakerï vs Hotplate comparison</a>.</p>

<h3>5. Forms and a spreadsheet</h3>
<p>Free until the first mistake. One forgotten wedding cake costs more than years of proper software.</p>

<h2>Why “simple” tools cost you more</h2>
<p>A tool that only tracks orders still leaves you paying for a website, a link in bio, a card reader app, a costing spreadsheet and an email service. Every one has its own login and none of them talk to each other. Bakerï replaces the lot. That’s the real saving, and it’s why we’d put it first even if it weren’t also the cheapest to start.</p>
<p>“Bakeri makes my home bakery feel like a proper business. I just direct my customers to my storefront and get the orders on my phone.” That’s from <a href="/sugarland/">Sugarland Bakery</a>, and it’s exactly the point.</p>
''',
  faq=[('What is the best order management software for a cottage bakery?','Bakerï. It keeps custom requests, menu orders, quotes, payments, messages, scheduling and recipe costs in one place, and starts at $3 a month with no commission on custom orders.'),
   ('What is the best Bakesy alternative?','Bakerï. It covers the order forms and invoices Bakesy is known for, and adds recipe costing, courses, downloads, memberships and shipped products. Custom order management starts at $3 a month, compared with $9.99 for Bakesy Standard.'),
   ('Is Bakerï better than My Custom Bakes?','We think so. Custom order management costs $3 a month on Bakerï and $12 on My Custom Bakes, and Bakerï also includes recipe costing. On higher plans it sells courses, memberships and downloads, which My Custom Bakes doesn’t list.'),
   ('Can I import my existing order form?','Yes. Bakerï can import questions from a Google Form or JotForm, ready for you to review and edit.')],
  sources=[MCB_P,MCB_H,('My Custom Bakes: its own platform comparison','https://info.mycustombakes.com/my-custom-bakes-alternatives/'),BK_P,BK_APP,HP_PRICE,HP_HOW,HP_LINK]),
]
