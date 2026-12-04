import type { DecryptedItem } from '../../../web/src/lib/types';

/**
 * Herkunft (Origin) einer Adresse: Protokoll, Host und Port, wie der Browser sie vergleicht.
 * Ohne Protokoll gilt https (so werden Adressen meist eingetragen). Umlaut-Domains werden von URL in Punycode
 * normalisiert, Standard-Ports entfallen. Nur http und https; alles andere ergibt null.
 */
export function originFromUrl(url?: string): string | null {
  if (!url) return null;
  try {
    const u = new URL(url.includes('://') ? url : `https://${url}`);
    return u.protocol === 'http:' || u.protocol === 'https:' ? u.origin : null;
  } catch {
    return null;
  }
}

/**
 * Passt ein Eintrag zur Seite? Nur bei exakt gleicher Herkunft (Sicherheitsanalyse F-04):
 * - gleicher Host, ohne Subdomains: Unter vielen Domains können Dritte eigene Subdomains betreiben
 *   (Hosting-Anbieter, Kundenbereiche, übernommene DNS-Einträge), die sonst das Passwort erhielten;
 * - "www." ist eine eigene Herkunft und wird nicht gleichgesetzt;
 * - gleicher Port und gleiches Protokoll: Auf einem anderen Port kann ein anderer Dienst laufen.
 */
export function matchesPage(item: DecryptedItem, pageUrl: string): boolean {
  if (item.type !== 'LOGIN') return false;
  const page = originFromUrl(pageUrl);
  return !!page && page === originFromUrl(item.overview.url);
}

/** Ausfüllen nur auf verschlüsselten Seiten; unverschlüsselt ausschließlich lokal (Entwicklung). */
export function isFillableUrl(pageUrl: string): boolean {
  try {
    const u = new URL(pageUrl);
    if (u.protocol === 'https:') return true;
    return !__STORE_BUILD__ && u.protocol === 'http:' && (u.hostname === 'localhost' || u.hostname === '127.0.0.1');
  } catch {
    return false;
  }
}
