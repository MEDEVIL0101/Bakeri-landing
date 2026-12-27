/* Gift cards at storefront checkout (2026-12-26).
 *
 * The checkout pages' "Gift card or promo code" box: a 12-character code is
 * looked up as one of this shop's gift cards first (gift_card_lookup); any
 * other code — or one that isn't a gift card here — is tried as a promo code.
 * The page sends gift_card_code to create-payment-intent, which works out
 * the real split; this file only previews it. */
(function () {
  var MESSAGES = {
    void: 'That gift card has been cancelled.',
    expired: 'That gift card has expired.',
    empty: 'That gift card has no balance left.'
  };
  function norm(code) { return String(code || '').toUpperCase().replace(/[^A-Z0-9]/g, ''); }
  var labels = {};   // code → 'Gift card' / 'Store credit', from the lookup

  window.BakeriGift = {
    looksLikeCode: function (code) { return norm(code).length === 12; },
    /** Resolves { status, code, available_cents, balance_cents, expires_at }. */
    lookup: function (supabaseUrl, anonKey, shopId, code) {
      return fetch(supabaseUrl + '/rest/v1/rpc/gift_card_lookup', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'apikey': anonKey, 'Authorization': 'Bearer ' + anonKey },
        body: JSON.stringify({ p_user: shopId, p_code: code })
      }).then(function (r) { return r.ok ? r.json() : { status: 'error' }; }).then(function (res) {
        if (res && res.code) labels[norm(res.code)] = res.credit_type === 'store_credit' ? 'Store credit' : 'Gift card';
        return res;
      });
    },
    message: function (status) { return MESSAGES[status] || ''; },
    labelFor: function (code) { return labels[norm(code)] || 'Gift card'; },
    /** Dollars the card would cover of `totalDollars` (the server has the final say). */
    covers: function (availableCents, totalDollars) {
      return Math.max(0, Math.min((availableCents || 0) / 100, totalDollars || 0));
    },
    last4: function (code) { var n = norm(code); return n.slice(-4); },
    rowHTML: function (code, dollars) {
      return '<span>' + window.BakeriGift.labelFor(code) + ' ····' + window.BakeriGift.last4(code) +
        ' <button type="button" class="gift-remove" id="gift-remove" style="border:0;background:none;padding:0 0 0 4px;font:inherit;font-size:12.5px;color:inherit;opacity:.65;text-decoration:underline;cursor:pointer;">Remove</button></span>' +
        '<span>−$' + dollars.toFixed(2) + '</span>';
    }
  };
})();
