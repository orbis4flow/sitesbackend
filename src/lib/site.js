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
