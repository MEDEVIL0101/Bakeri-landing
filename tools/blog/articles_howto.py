"""How-to articles."""
from .parts import T, YES, NO
from .articles_compare import HP_PRICE, HP_HOW, STAN_P, STAN_FEE, STAN_PHY, BK_P, MCB_P

ARTICLES = [
# ------------------------------------------------------------------ 4
dict(slug='how-to-manage-custom-cake-orders', tone='pink',
  title='How to Manage Custom Cake Orders (Without Losing One)',
  h1='How to manage custom cake orders without losing one',
  kick='Custom orders',
  desc='A six-step system for custom cake orders: the form, the price, the quote, the deposit, the calendar and the balance. With a worked pricing example.',
  card='The form, the quote, the deposit, the balance. A system you can copy today, with a real pricing example.',
  verdict='<p><strong>Every custom cake order should follow the same six steps: form, quote, deposit, calendar, balance, handover.</strong> You can run them by hand. Bakerï runs them for you, and it’s the most powerful custom order platform a home baker can use.</p>',
  body='''
<p class="lead">Custom cakes don’t go wrong in the oven. They go wrong in the messages. The date was in one text, the allergy was in a voice note, and the deposit was “coming tonight”. Fix the system and most of the stress goes with it.</p>

<h2>Step 1: Stop taking orders in your DMs</h2>
<p>Reply to every enquiry with one friendly line and one link: “I’d love to make this! Pop the details in here and I’ll send you a quote.” No exceptions, not even for your cousin.</p>
<p>Your form should ask for:</p>
<ul>
<li>Event date, and the pickup or delivery time</li>
<li>Number of servings</li>
<li>Flavour, filling and finish</li>
<li>Theme, colours and the exact wording for the cake</li>
<li>Two or three inspiration photos</li>
<li><strong>Allergies and dietary needs</strong>, as a required question</li>
<li>Budget range</li>
<li>A tick box agreeing to your terms</li>
</ul>
<p>The budget question saves the most time. It tells you in five seconds whether you’re quoting a sheet cake or three tiers.</p>

<h2>Step 2: Price it properly, every time</h2>
<p>Guessing is how bakers end up working for free. Use the same sum for every cake: ingredients, packaging, your time, overheads, then profit. Here’s a two-tier birthday cake:</p>
'''+T('Example price for a two-tier custom cake',['','How','Amount'],[
 ['Ingredients','From your recipe costs','$28.00'],['Packaging','Box, board, dowels','$6.00'],['Your time','6 hours at $22','$132.00'],
 ['Overheads','10% of the above','$16.60'],['Profit','20% on top','$36.52'],['<strong>Quote</strong>','Rounded up','<strong>$220</strong>']])+'''
<p>Look at what happens if you only count ingredients and “a bit extra”. You’d have quoted $80 and lost a day. Profit isn’t greedy. It’s what makes this a business.</p>

<h2>Step 3: Send a real quote, quickly</h2>
<p>A quote needs the design in words, the price, the date, what’s due now and when the rest is due. Aim to send it within a day. The baker who answers first, clearly and with a price, usually gets the order.</p>

<h2>Step 4: No deposit, no date</h2>
<p>A date is booked when money arrives, not when someone says “yes please”. Half up front is a common choice for larger cakes, and full payment makes sense for small ones. Write down whether the deposit is refundable and until when, and put it in your terms before they pay.</p>

<h2>Step 5: Protect your calendar</h2>
<p>Decide how many custom orders you can finish well in a week, and stop there. Set a minimum notice period. Block your own holidays first. A full calendar should say no for you, so you don’t have to.</p>

<h2>Step 6: Collect the balance before the cake leaves</h2>
<p>Ask for the final payment a few days before pickup, never at the door. Then pack it, photograph it, and send care instructions with it. The photo sells the next one.</p>

<h2>Why Bakerï is the best way to run all six</h2>
<p>You could do this with a form app, a spreadsheet, a calendar, a payment link and a very good memory. Bakerï puts the entire thing in one flow:</p>
<ul>
<li><strong>Your form, your questions.</strong> Build it in Bakerï or import one from Google Forms or JotForm. Photos, dates, allergy notes and agreements included.</li>
<li><strong>Quote from the request.</strong> The details are already there. Add your price and choose what’s due now: nothing, any deposit you like, or all of it.</li>
<li><strong>Accept and pay in one go.</strong> The customer pays when they accept the quote. You send the balance as a final invoice when you’re ready.</li>
<li><strong>Know your number.</strong> Recipe and ingredient costs are in the same app, so Step 2 takes minutes.</li>
<li><strong>See the week.</strong> Orders sit on your schedule and move from confirmed to baked, decorated, packaged and delivered.</li>
</ul>
<p>Other tools handle a slice of this. Hotplate has you type custom orders in by hand. Bakesy sends the invoice but its pricing page lists nothing for costing the cake. Bakerï is the modern version: everything from “hi, do you make cakes?” to paid in full, in one place.</p>
<p>Custom order management starts at <strong>$3 a month</strong> on Starter, where customers pay you directly. To take deposits by card, choose Creator at $10 a month plus 5% of sales, or Creator Pro at $30 with no commission. <a href="/blog/best-order-management-software-for-cottage-bakeries/">See how that compares with the alternatives</a>.</p>
''',
  faq=[('How do you keep track of custom cake orders?','Use one form for every request, one list for every order and one calendar for every date. Bakerï combines all three, with the quote, payments and messages attached to each order, from $3 a month.'),
   ('How much deposit should I take for a custom cake?','Many bakers take around 50% to hold the date on larger cakes and full payment on small orders. Whatever you choose, put it in writing and don’t block the date until it’s paid.'),
   ('How do I price a custom cake?','Add ingredients, packaging, your hours at a fair rate and overheads, then add profit. A two-tier cake with $34 in ingredients and packaging and six hours of work at $22 comes to about $220.'),
   ('What is the best app for custom cake orders?','Bakerï. It takes the request on your own form, turns it into a quote, collects the deposit, invoices the balance, and shows what the cake cost you to make.')],
  sources=[('Hotplate: payment links for created orders','https://help.hotplate.com/en/articles/15024003-how-to-send-a-link-to-pay-for-created-orders'),BK_P]),

# ------------------------------------------------------------------ 5
dict(slug='how-to-sell-baked-goods-online', tone='teal',
  title='How to Sell Baked Goods Online: A Guide for Home Bakers',
  h1='How to sell baked goods online',
  kick='Food storefronts',
  desc='How to sell baked goods online from home in seven steps: rules, menu, pricing, pickup and payments. Plus the best place to do it.',
  card='Seven steps from “people keep asking” to a shop that takes orders while you’re asleep.',
  verdict='<p><strong>To sell baked goods online you need five things: permission, a short menu, honest prices, pickup times and a link people can pay on.</strong> The best place to put them together is Bakerï. Your shop can be live today.</p>',
  body='''
<p class="lead">You don’t need a website designer, a card machine or ten thousand followers. You need a shop that works, and one good product people already ask you for.</p>

<h2>1. Check the rules where you live</h2>
<p>Home baking is legal in many places, with conditions. Every US state and Canadian province sets its own. Look up your cottage food or home-based food rules, or call your local health unit, and find out what you can make, whether you need a permit, how to label it, and whether you can ship it. Do this first. It usually takes an afternoon.</p>

<h2>2. Start with three to six products</h2>
<p>A short menu sells better than a long one. It’s quicker to choose from, easier to bake and simpler to photograph. Pick things that travel well and can be made in batches: cookie boxes, loaves, brownies, cinnamon rolls. Let the assorted box be your bestseller.</p>

<h2>3. Price for profit</h2>
<p>Add up ingredients, packaging, your time and overheads, then add profit. If a dozen cookies costs $9 to make and package, and takes 40 minutes of your day at $22 an hour, you’re at almost $24 before overheads or profit. Selling them for $20 isn’t a deal. It’s a donation.</p>

<h2>4. Choose how people can buy</h2>
<p>There are three ways, and the best shops use all of them:</p>
<ul>
<li><strong>Ready now.</strong> It’s baked, it’s on the counter, come and get it.</li>
<li><strong>Pre-order.</strong> Customers pay now for a date you’ve set. You bake exactly what’s sold and waste nothing.</li>
<li><strong>Custom.</strong> They ask, <a href="/blog/how-to-manage-custom-cake-orders/">you quote</a>, they pay a deposit.</li>
</ul>

<h2>5. Take proper payments</h2>
<p>“Send me an e-transfer and I’ll put you down” loses sales. People buy on impulse, on a phone, in bed. Apple Pay and Google Pay turn that into one tap. If you do markets too, take cards on your phone so every sale ends up in the same place.</p>

<h2>6. Put one link everywhere</h2>
<p>Instagram bio, TikTok bio, the sticker on the box, the sign at the market. One link that always shows what’s available. Then post what’s coming out of the oven and say where to get it.</p>

<h2>7. Bring customers back</h2>
<p>Your second sale to someone is far easier than the first. Collect emails from day one, tell people when the seasonal box opens, and offer gift cards in December.</p>

<h2>Where to sell baked goods online</h2>
'''+T('Places to sell baked goods online, December 2026',['','Good for','The catch'],[
 ['<strong>Bakerï</strong>','Everything: ready-now, pre-orders, custom, digital and shipped','You bring the customers, and you keep them'],
 ['Hotplate','One-off timed drops','Customers can order only while a drop is open'],
 ['Bakesy','Custom requests and invoices','Instant checkout needs the $17.99 plan'],
 ['Instagram DMs','Your first five orders','No payments, no records, no sleep'],
 ['A general website builder','A nice-looking home page','Made for every business, so pickup windows and quotes are your problem'],
 ])+'''
<p>We think the choice is easy. <strong>Bakerï is the best place to sell baked goods online</strong> because it’s the one built around how bakers really sell. Pickup hours, daily limits, lead times, assorted boxes, allergen notes, local delivery: it’s all there on the first day, not bolted on.</p>
<p>It’s also built for now. Older bakery tools give you an order form and an invoice. Bakerï gives you a shop, and when you’re ready to <a href="/blog/how-to-sell-baking-courses-online/">sell a course</a> or ship your spice mix, the same shop does that too.</p>

<h2>Your first day on Bakerï</h2>
<ol>
<li>Create your account with your email.</li>
<li>Add three products with a photo and a price.</li>
<li>Set your pickup hours and how much notice you need.</li>
<li>Connect Stripe so you can take cards.</li>
<li>Put your link in your bio and post it.</li>
</ol>
<p>A menu with checkout is on Creator, at $10 a month plus 5% of sales, or Creator Pro at $30 a month with no commission. Stripe’s card fees are separate. Both are free for 14 days, which is long enough to make your first sale before you pay us anything.</p>
''',
  faq=[('What is the best website to sell baked goods online?','Bakerï. It’s built for home bakers, with ready-now items, pre-orders, custom orders, pickup and delivery, Apple Pay and Google Pay, and one link for your bio. Selling from a menu starts at $10 a month plus 5% of sales, with a 14-day free trial.'),
   ('Can I sell baked goods from home?','In many places, yes, under cottage food or home-based food rules. They vary by state and province, and may limit what you make, how you sell it or how much you earn. Check with your local health authority before you start.'),
   ('What baked goods sell best online?','Things that travel well and can be made in batches: decorated cookies, brownies, sourdough, cinnamon rolls and assorted boxes. Start with three to six products and add more once you know what sells.'),
   ('Do I need my own website?','No. A Bakerï storefront does the job, with your own link, menu, checkout and order forms. You can share it anywhere you’d share a website.')],
  sources=[HP_HOW,HP_PRICE,BK_P]),

# ------------------------------------------------------------------ 6
dict(slug='how-to-sell-baking-courses-online', tone='pink',
  title='How to Sell Baking Courses Online in 2027',
  h1='How to sell baking courses online',
  kick='Digital products',
  desc='How to plan, pre-sell, film, price and launch an online baking course, with real numbers. Plus the best platform for selling it.',
  card='Pick one result, film it on your phone, sell it before it’s finished. Then keep more of the money.',
  verdict='<p><strong>Teach one result, sell it before you film it, and host it where your customers already buy from you.</strong> For bakers, that place is Bakerï. It’s the best platform for baking courses because the course sits next to the cakes that made people want to learn.</p>',
  body='''
<p class="lead">You can only bake so many cakes in a week. You can sell the same lesson a thousand times. If people ask how you get your edges that sharp, you already have a course. You just haven’t charged for it yet.</p>

<h2>1. Teach one result, not everything you know</h2>
<p>“Learn to bake” is impossible to sell. “Pipe a buttercream rose that holds its shape in summer” sells itself. Pick something a student can finish in a weekend and show off afterwards. Look through your comments and messages. The question you answer most often is your first course.</p>

<h2>2. Plan it short</h2>
<p>A strong first course is three or four modules with a few lessons each, and most lessons under ten minutes. For example:</p>
<ol>
<li><strong>Before you start:</strong> tools, ingredients and the mistakes to avoid</li>
<li><strong>The base:</strong> getting the consistency right</li>
<li><strong>The technique:</strong> shown slowly, close up, from above</li>
<li><strong>Finishing:</strong> fixing problems, storing, transporting</li>
</ol>
<p>Add a printable recipe and a shopping list. Students love them, and they take you an hour.</p>

<h2>3. Sell it before you film it</h2>
<p>This is the step people skip. Write the sales page, set a release date and open it as a pre-sale at a founding price, with a limited number of places. If twenty people buy, film it. If nobody does, you’ve lost an evening instead of a month.</p>

<h2>4. Film it with your phone</h2>
<p>Daylight, an overhead stand and a cheap clip-on microphone will do. Clear sound matters more than a fancy camera. Film each lesson on its own, so you can redo one without redoing the lot.</p>

<h2>5. Price it like it’s worth something</h2>
<p>A course isn’t priced by the minute. It’s priced by what the student can do at the end. A focused technique course often sits well between $40 and $120. Here’s what 40 students at $79 looks like, before card processing:</p>
'''+T('What you keep from $3,160 in course sales in one month',['','Platform cost that month','You keep'],[
 ['<strong>Bakerï Creator Pro</strong>','$30','<strong>$3,130</strong>'],['Bakerï Creator','$10 + 5% = $168','$2,992'],['Stan Store Creator','$29','$3,131'],['Stan Store Creator Pro','$99','$3,061']])+'''
<p>Stan’s cheapest plan comes out one dollar ahead of ours. It also leaves out email broadcasts and discount codes, the two things you need to launch a course. To get those on Stan you pay $99. On Bakerï Creator Pro they’re included in the $30.</p>

<h2>6. Launch to people who already like your baking</h2>
<p>Email your customers first. Post the finished result, then the messy first attempt. Open one lesson for free so people can see how you teach. Close the founding price on the day you said you would.</p>

<h2>Why Bakerï is the best platform for baking courses</h2>
<p>General course platforms treat you as a video library with a checkout. A baker is more than that. On Bakerï:</p>
<ul>
<li><strong>Your course lives in your shop.</strong> The person buying cookies sees the class. The student sees the piping tips you ship.</li>
<li><strong>It’s a real course builder.</strong> Modules, video lessons, files to download, and lifetime access for students.</li>
<li><strong>You can open a lesson as a free taster</strong>, right on the sales page.</li>
<li><strong>You can sell it early.</strong> Pre-sales, release dates and limited places are built in.</li>
<li><strong>Students can talk to you and each other</strong> in the course’s own community.</li>
<li><strong>It can grow into a club.</strong> Charge monthly or yearly for new recipes and lessons.</li>
</ul>
<p>Stan can host a course, but <a href="/blog/stan-store-alternative-for-food-creators/">it isn’t made for selling food</a>. Hotplate and Bakesy are made for food and don’t list courses at all. They come from a time when baking online meant collecting a box from a porch. Bakerï is built for bakers who sell the cake <em>and</em> the class, and nothing we’ve compared does both this well.</p>
''',
  faq=[('What is the best platform to sell baking courses?','Bakerï. It has a full course builder with modules, video lessons, free tasters, pre-sales and a student community, and it sells your baked goods, recipes and shipped products from the same storefront.'),
   ('How much should I charge for an online baking course?','For a focused technique course, $40 to $120 is a sensible starting range. Price it on the result the student gets, and offer a lower founding price to your first buyers.'),
   ('Do I need a big following to sell a baking course?','No. A few hundred people who already buy from you or ask you questions are worth more than a large audience that doesn’t. Selling it as a pre-sale first tells you whether there’s demand.'),
   ('How much does it cost to sell a course on Bakerï?','Creator is $10 a month plus 5% of sales. Creator Pro is $30 a month with no commission and includes email campaigns. Card processing is separate, and every plan starts with 14 days free.')],
  sources=[STAN_P,STAN_FEE,HP_HOW,BK_P]),
]
