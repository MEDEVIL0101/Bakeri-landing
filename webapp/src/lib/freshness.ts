import { useEffect } from 'react';
import { useLocation } from 'react-router-dom';

/**
 * Keeps an open tab on the current release (2026-12-21). GitHub Pages lets
 * browsers cache /app/index.html for 10 minutes, so a tab could keep running
 * an old build long after a deploy — even across a refresh. We re-check the
 * live index.html (no-store) on load, when the tab comes back into view and
 * every 5 minutes; if its bundle differs from ours, the next page change
 * loads the new version (never mid-form on the page you're on).
 */
let stale = false;

// The running bundle's own file (this module is built into it). In dev it
// isn't an index-*.js file, so nothing is ever compared.
function currentBundle(): string | null {
  const p = new URL(import.meta.url).pathname;
  return /\/assets\/index-[^/]+\.js$/.test(p) ? p : null;
}

async function check() {
  if (stale) return;
  try {
    const res = await fetch(`${import.meta.env.BASE_URL}index.html?fresh=${Date.now()}`, { cache: 'no-store' });
    if (!res.ok) return;
    const live = (await res.text()).match(/\/app\/assets\/index-[^"']+\.js/)?.[0];
    const mine = currentBundle();
    if (live && mine && live !== mine) stale = true;
  } catch { /* offline — try again later */ }
}

export function useFreshBuild() {
  const { pathname } = useLocation();
  useEffect(() => {
    check();
    const onVis = () => { if (document.visibilityState === 'visible') check(); };
    document.addEventListener('visibilitychange', onVis);
    const t = window.setInterval(check, 5 * 60_000);
    return () => { document.removeEventListener('visibilitychange', onVis); window.clearInterval(t); };
  }, []);
  useEffect(() => {
    if (stale) window.location.reload();
  }, [pathname]);
}
