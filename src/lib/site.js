/* Which of our sites a request came from.

   One API serves more than one front end (Kivo, Zeny and Vera),
   and the console needs to say which site an account
   was opened on and which site a deposit was made through. The browser
   sends the page's origin with every cross-site call, so that is what is
   read. It is only trusted when it is an origin we already allow: any
   other value is something a script typed, not one of our sites. */
import { originKnown } from './origins.js';
import { admin } from './supabase.js';

/* The site everything belonged to before a second one existed. A row
   with no host recorded is read as this one. */
export const PRIMARY_HOST = process.env.PRIMARY_HOST || 'kivobinary.com';

export function siteHost(req) {
  const raw = req.get('origin') || req.get('referer') || '';
  let url;
  try { url = new URL(raw); } catch { return null; }
  if (!originKnown(url.origin)) return null;
  const host = url.hostname.toLowerCase().replace(/^www\./, '');
  /* A developer's machine is not a site anyone signed up on. */
  if (host === 'localhost' || host === '127.0.0.1') return null;
  return host;
}

/* The site an account was opened on, for choosing that site's SMS app
   when there is no request to read an origin from (a wallet text sent
   after a movement). Null means the primary site's settings. */
export async function userSite(userId) {
  if (!userId) return null;
  try {
    const { data } = await admin.from('profiles').select('domain_host').eq('id', userId).maybeSingle();
    return data?.domain_host || null;
  } catch { return null; }
}

/* ---------- consoles ----------
   Each site has its own admin console on a subdomain of it
   (superadmin.zenytrade.com, superadmin.verabinary.com, ...). A console
   only shows its own site's data, and a staff account is bound to one
   site. The developer account (role super_admin) is the only one that
   is not. */
export const SITES = [...new Set([PRIMARY_HOST, 'zenytrade.com', 'verabinary.com'])];

/* "superadmin.zenytrade.com" and "zenytrade.com" are both zenytrade.com.
   Anything that is not one of ours is null. */
export function canonSite(host) {
  const h = String(host || '').toLowerCase().replace(/^www\./, '');
  if (!h) return null;
  return SITES.find(s => h === s || h.endsWith('.' + s)) || null;
}

/* Which site's console made this request, read from the browser's
   Origin (it cannot be set by page script). Null for a request with no
   Origin, such as a server-to-server call. */
export function consoleSite(req) {
  const raw = req.get('origin') || '';
  try { return canonSite(new URL(raw).hostname); } catch { return null; }
}

/* A profile with no recorded site belongs to the primary site. */
export function profileSite(host) {
  return canonSite(host) || PRIMARY_HOST;
}

/* Restrict a query to one site's rows. The primary site also owns rows
   with no host recorded. site null = no restriction (developer, no
   console). */
export function inSite(q, site, col = 'domain_host') {
  if (!site) return q;
  return site === PRIMARY_HOST
    ? q.or(`${col}.is.null,${col}.eq.${site}`)
    : q.eq(col, site);
}

/* Throws unless this customer belongs to the console's site. */
export async function assertUserInSite(req, userId, forbidden) {
  if (!req.site) return;
  const { data } = await admin.from('profiles').select('domain_host').eq('id', userId).maybeSingle();
  if (!data) return;                      /* let the route 404 as it did */
  if (profileSite(data.domain_host) !== req.site) {
    throw forbidden('That account belongs to a different site.');
  }
}
