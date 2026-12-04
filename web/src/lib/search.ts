import type { DecryptedItem, StructureInfo } from './types';

/** Suchbegriff wie verglichen: ohne Leerraum am Rand, klein geschrieben. */
export function normalizeQuery(q: string | null | undefined) {
  return (q ?? '').trim().toLowerCase();
}

/** Felder eines Eintrags, die durchsucht werden (Notizen bewusst nicht). */
export function searchableFields(i: DecryptedItem) {
  return [i.overview.name, i.overview.username, i.overview.url, i.overview.service, i.overview.host, i.overview.bankName, i.overview.userId, i.overview.fingerprint];
}

export function textMatches(text: string | null | undefined, q: string) {
  return !!q && !!text && text.toLowerCase().includes(q);
}

export interface VaultSearch {
  q: string;
  /** Abteilungen, deren Name passt */
  deptMatch: Set<string>;
  /** Ordner, deren Name passt */
  folderMatch: Set<string>;
  /** Ordner, deren Einträge wegen eines Namenstreffers (Ordner, übergeordneter Ordner oder Abteilung) vollständig dazugehören */
  folderScope: Set<string>;
  /** Einträge, deren eigene Felder passen */
  itemMatch: Set<string>;
  /** Anzahl selbst passender Einträge je Ordner bzw. Abteilung (für die dezente Markierung) */
  folderHits: Map<string, number>;
  deptHits: Map<string, number>;
  /** Ordner, die aufgeklappt werden: Namenstreffer und alle Ordner auf dem Weg zu einem Treffer */
  folderOpen: Set<string>;
  /** Abteilungen, die aufgeklappt werden */
  deptOpen: Set<string>;
  /** Ist der Eintrag ein Suchergebnis (eigener Treffer oder in einem passenden Ordner)? */
  includes: (i: DecryptedItem) => boolean;
}

/** Durchsucht Abteilungen, Ordner und Einträge; Grundlage für Eintragsliste und Seitenleiste. */
export function buildVaultSearch(query: string, items: DecryptedItem[], structure: StructureInfo | undefined): VaultSearch {
  const q = normalizeQuery(query);
  const deptMatch = new Set<string>();
  const folderMatch = new Set<string>();
  const folderScope = new Set<string>();
  const itemMatch = new Set<string>();
  const folderHits = new Map<string, number>();
  const deptHits = new Map<string, number>();
  const folderOpen = new Set<string>();
  const deptOpen = new Set<string>();
  const folderDept = new Map<string, string>();
  const parent = new Map<string, string | null>();

  if (q) {
    for (const d of structure?.departments ?? []) {
      const children = new Map<string, string[]>();
      for (const f of d.folders) {
        folderDept.set(f.id, d.id);
        parent.set(f.id, f.parentId);
        if (f.parentId) children.set(f.parentId, [...(children.get(f.parentId) ?? []), f.id]);
      }
      const addBranch = (id: string) => {
        folderScope.add(id);
        for (const c of children.get(id) ?? []) addBranch(c);
      };
      if (textMatches(d.name, q)) {
        deptMatch.add(d.id);
        deptOpen.add(d.id);
        for (const f of d.folders) folderScope.add(f.id);
      }
      for (const f of d.folders) {
        if (!textMatches(f.name, q)) continue;
        folderMatch.add(f.id);
        addBranch(f.id);
      }
    }

    for (const i of items) {
      if (i.error || !searchableFields(i).some((v) => textMatches(v, q))) continue;
      itemMatch.add(i.id);
      if (!i.personal && i.folderId) {
        folderHits.set(i.folderId, (folderHits.get(i.folderId) ?? 0) + 1);
        const d = folderDept.get(i.folderId);
        if (d) deptHits.set(d, (deptHits.get(d) ?? 0) + 1);
      }
    }

    // Aufklappen: Namenstreffer selbst, und jeder Ordner auf dem Weg zu einem Namens- oder Eintragstreffer
    const reveal = (id: string, self: boolean) => {
      if (self) folderOpen.add(id);
      for (let p = parent.get(id) ?? null; p; p = parent.get(p) ?? null) folderOpen.add(p);
      const d = folderDept.get(id);
      if (d) deptOpen.add(d);
    };
    for (const id of folderMatch) reveal(id, true);
    for (const id of folderHits.keys()) reveal(id, false);
  }

  return {
    q,
    deptMatch,
    folderMatch,
    folderScope,
    itemMatch,
    folderHits,
    deptHits,
    folderOpen,
    deptOpen,
    includes: (i) => itemMatch.has(i.id) || (!i.personal && !!i.folderId && folderScope.has(i.folderId)),
  };
}

/** Ordner samt aller Unterordner (für die Eingrenzung der Suche auf einen Ordner). */
export function folderWithDescendants(folderId: string, structure: StructureInfo | undefined) {
  const ids = new Set<string>([folderId]);
  for (const d of structure?.departments ?? []) {
    let grew = true;
    while (grew) {
      grew = false;
      for (const f of d.folders) {
        if (f.parentId && ids.has(f.parentId) && !ids.has(f.id)) {
          ids.add(f.id);
          grew = true;
        }
      }
    }
  }
  return ids;
}
