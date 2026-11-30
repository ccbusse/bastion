import { useMemo } from 'react';
import { useLocation, useSearchParams } from 'react-router';
import { buildVaultSearch } from '../lib/search';
import { useStructure, useVaultItems } from './vault';

/**
 * Aktuelle Tresorsuche. Der Suchbegriff steht in der Adresse (?q=…), damit Eintragsliste und Seitenleiste
 * dieselben Treffer sehen und die Suche beim Wechsel zwischen Ordnern erhalten bleibt. Außerhalb von /vault ist keine Suche aktiv.
 */
export function useVaultSearch() {
  const [params] = useSearchParams();
  const { pathname } = useLocation();
  const query = pathname === '/vault' ? (params.get('q') ?? '') : '';
  // Die Seitenleiste ist überall eingeblendet: Einträge nur bei aktiver Suche anfordern (auf /vault sind sie ohnehin geladen)
  const items = useVaultItems(!!query.trim());
  const structure = useStructure();
  return useMemo(() => buildVaultSearch(query, items.data ?? [], structure.data), [query, items.data, structure.data]);
}
