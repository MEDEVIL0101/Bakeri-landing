// "Where you ship" for the guest checkout pages (physical-checkout.html and
// checkout.html's ship leg). A shop can limit shipped orders to some
// countries, each with an extra charge per order (profiles.shipping_countries,
// read via get_shop_shipping_countries). create-payment-intent enforces the
// same rule and prices the real charge — this only shapes the form/preview.
(function () {
  // Common destinations, US/Canada first, rest alphabetical. Values are the
  // names the server maps back to codes (_shared/shipping.ts).
  var COUNTRIES = [
    ['US', 'United States'], ['CA', 'Canada'],
    ['AU', 'Australia'], ['AT', 'Austria'], ['BE', 'Belgium'], ['BR', 'Brazil'], ['DK', 'Denmark'], ['FI', 'Finland'], ['FR', 'France'],
    ['DE', 'Germany'], ['IE', 'Ireland'], ['IT', 'Italy'], ['JP', 'Japan'], ['MX', 'Mexico'], ['NL', 'Netherlands'], ['NZ', 'New Zealand'],
    ['NO', 'Norway'], ['PL', 'Poland'], ['PT', 'Portugal'], ['SG', 'Singapore'], ['KR', 'South Korea'], ['ES', 'Spain'], ['SE', 'Sweden'],
    ['CH', 'Switzerland'], ['AE', 'United Arab Emirates'], ['GB', 'United Kingdom']
  ];
  var allowed = null; // null = ships anywhere; else [{country, extra_fee}]
  var resolveReady;
  var ready = new Promise(function (r) { resolveReady = r; });

  function codeFor(name) {
    var hit = COUNTRIES.find(function (c) { return c[1] === name || c[0] === name; });
    return hit ? hit[0] : null;
  }
  function options() {
    if (!allowed) return COUNTRIES;
    return COUNTRIES.filter(function (c) { return allowed.some(function (a) { return a.country === c[0]; }); });
  }

  window.BakeriShip = {
    ready: ready,
    load: function (bakerId, url, key) {
      fetch(url + '/rest/v1/rpc/get_shop_shipping_countries', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'apikey': key },
        body: JSON.stringify({ p_user_id: bakerId })
      })
      .then(function (r) { return r.ok ? r.json() : null; })
      .then(function (v) { allowed = Array.isArray(v) ? v : null; })
      .catch(function () { allowed = null; })
      .then(function () { resolveReady(); });
      return ready;
    },
    selectHtml: function (id, style) {
      var opts = options();
      var only = opts.length === 1;
      return '<select id="' + id + '" autocomplete="country"' + (style ? ' style="' + style + '"' : '') + '>' +
        (only ? '' : '<option value="" disabled selected>Select country</option>') +
        opts.map(function (c) { return '<option value="' + c[1] + '"' + (only ? ' selected' : '') + '>' + c[1] + '</option>'; }).join('') +
        '</select>';
    },
    /** One line under the address heading when the shop limits countries, else ''. */
    noteHtml: function () {
      if (!allowed) return '';
      var names = options().map(function (c) { return c[1]; });
      if (names.length === 0) return '<p class="ship-note" style="color:var(--muted);font-size:13px;margin-top:6px;">This shop isn\'t shipping orders right now.</p>';
      var list = names.length === 1 ? names[0] : names.slice(0, -1).join(', ') + ' and ' + names[names.length - 1];
      return '<p class="ship-note" style="color:var(--muted);font-size:13px;margin-top:6px;">Ships to ' + list + ' only.</p>';
    },
    /** Extra shipping (dollars) for the chosen country name; 0 when none. */
    extraFor: function (name) {
      if (!allowed || !name) return 0;
      var code = codeFor(name);
      var hit = allowed.find(function (a) { return a.country === code; });
      return hit ? (Number(hit.extra_fee) || 0) : 0;
    }
  };
})();
