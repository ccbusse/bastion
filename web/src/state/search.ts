import { useMemo, useSyncExternalStore } from 'react';
import { useLocation } from 'react-router';
import { buildVaultSearch } from '../lib/search';
import { useStructure, useVaultItems } from './vault';

/**
 * Suchbegriff der Tresorsuche, nur im Arbeitsspeicher dieser Seite. Bewusst nicht in der Adresse: Sonst stünde er in
 * Browserverlauf, Sitzungswiederherstellung, Screenshots und nach einem Neuladen im Zugriffslog (Sicherheitsanalyse F-05).
 * Eintragsliste und Seitenleiste lesen denselben Wert; die Tresorseite leert ihn, wenn sie verlassen wird.
 */
let current = '';
const listeners = new Set<() => void>();

export function setVaultQuery(value: string) {
  if (value === current) return;
  current = value;
  listeners.forEach((l) => l());
}

const subscribe = (l: () => void) => {
  listeners.add(l);
  return () => {
    listeners.delete(l);
  };
};

export function useVaultQuery() {
  return useSyncExternalStore(subscribe, () => current);
}

/** Aktuelle Tresorsuche über Abteilungen, Ordner und Einträge. Außerhalb von /vault ist keine Suche aktiv. */
export function useVaultSearch() {
  const { pathname } = useLocation();
  const stored = useVaultQuery();
  const query = pathname === '/vault' ? stored : '';
  // Die Seitenleiste ist überall eingeblendet: Einträge nur bei aktiver Suche anfordern (auf /vault sind sie ohnehin geladen)
  const items = useVaultItems(!!query.trim());
  const structure = useStructure();
  return useMemo(() => buildVaultSearch(query, items.data ?? [], structure.data), [query, items.data, structure.data]);
}
