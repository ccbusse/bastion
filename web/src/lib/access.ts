import type { ScopeType, StructureInfo } from './types';

/** Tresorrechte aufsteigend; jede Stufe schließt die darunter ein (wie P.ExpandVault auf dem Server). */
export const VAULT_LEVELS = ['vault.view', 'vault.reveal', 'vault.edit', 'vault.manage'] as const;

/** Stufe 1–4 aus den Rechten einer Rolle (0 = kein Tresorrecht). */
export function levelOf(permissions: string[]) {
  let level = 0;
  VAULT_LEVELS.forEach((p, i) => {
    if (permissions.includes(p)) level = i + 1;
  });
  return level;
}

export interface AccessGrant {
  id: string;
  scopeType: ScopeType;
  departmentId: string | null;
  folderId: string | null;
  level: number;
}

export interface ScopeRef {
  type: ScopeType;
  id: string | null;
}

export interface AccessSource {
  level: number;
  scope: ScopeRef;
  /** Stufe aus der Rolle Tenant-Administrator (gilt überall, auch in Ordnern ohne Vererbung) */
  tenantAdmin?: boolean;
}

export interface AccessRow<G extends AccessGrant> {
  grant: G;
  /** Höhere Stufe auf demselben Bereich, die diese Vergabe einschließt */
  includedIn?: number;
  /** Höhere Stufe aus einem übergeordneten Bereich, die diese Vergabe überdeckt */
  coveredBy?: AccessSource;
}

export interface AccessGroup<G extends AccessGrant> {
  key: string;
  scope: ScopeRef;
  /** Wirksame Stufe auf diesem Bereich (eigene Vergaben und geerbte) */
  effective: number;
  /** Die wirksame Stufe kommt aus einem übergeordneten Bereich */
  inherited: boolean;
  /** Herkunft der wirksamen Stufe, wenn sie nicht aus diesem Bereich stammt */
  source?: AccessSource;
  rows: AccessRow<G>[];
}

const best = (sources: AccessSource[]) => sources.reduce<AccessSource | null>((b, s) => (!b || s.level > b.level ? s : b), null);

/**
 * Vergaben je Bereich mit der wirksamen Stufe. Bildet AccessContext.RawFolder des Servers nach:
 * Ordner erben vom übergeordneten Ordner, oberste Ordner von Abteilung und „Alle Abteilungen“;
 * ein Ordner ohne Vererbung zählt nur eigene Vergaben, ein unbekannter Elternordner vererbt nichts.
 * Reihenfolge: Alle Abteilungen, dann je Abteilung erst sie selbst, dann ihre Ordner (wie in der Struktur).
 */
export function accessGroups<G extends AccessGrant>(grants: G[], structure: StructureInfo | undefined, opts: { tenantAdmin?: boolean } = {}): AccessGroup<G>[] {
  const keyOf = (g: AccessGrant) => (g.scopeType === 'TENANT' ? 'TENANT' : g.scopeType === 'DEPARTMENT' ? `DEPARTMENT:${g.departmentId}` : `FOLDER:${g.folderId}`);
  const byKey = new Map<string, G[]>();
  for (const g of grants) byKey.set(keyOf(g), [...(byKey.get(keyOf(g)) ?? []), g]);
  const own = (key: string, scope: ScopeRef): AccessSource[] => (byKey.get(key) ?? []).map((g) => ({ level: g.level, scope }));

  const folders = new Map<string, { parentId: string | null; inherit: boolean; departmentId: string }>();
  for (const d of structure?.departments ?? []) for (const f of d.folders) folders.set(f.id, { parentId: f.parentId, inherit: f.inheritPermissions, departmentId: d.id });

  const tenantScope: ScopeRef = { type: 'TENANT', id: null };
  // Tenant-Admins haben auf dem Server überall alle Tresorrechte (AccessContext.FolderVault), unabhängig von Vererbung
  const implicit: AccessSource[] = opts.tenantAdmin ? [{ level: VAULT_LEVELS.length, scope: tenantScope, tenantAdmin: true }] : [];
  const deptSources = (deptId: string) => [...own('TENANT', tenantScope), ...own(`DEPARTMENT:${deptId}`, { type: 'DEPARTMENT', id: deptId })];
  // Alle Rechte, die in einem Ordner wirken (eigene und geerbte), mit ihrer Herkunft
  const folderSources = (id: string, depth = 0): AccessSource[] => {
    const f = folders.get(id);
    const mine = own(`FOLDER:${id}`, { type: 'FOLDER', id });
    if (!f || !f.inherit || depth > 64) return mine;
    return [...inheritedSources({ type: 'FOLDER', id }, depth), ...mine];
  };
  const inheritedSources = (scope: ScopeRef, depth = 0): AccessSource[] => {
    if (scope.type === 'TENANT') return [];
    if (scope.type === 'DEPARTMENT') return own('TENANT', tenantScope);
    const f = folders.get(scope.id!);
    if (!f || !f.inherit) return [];
    if (f.parentId) return folders.has(f.parentId) ? folderSources(f.parentId, depth + 1) : [];
    return deptSources(f.departmentId);
  };

  const order: string[] = ['TENANT'];
  for (const d of structure?.departments ?? []) {
    order.push(`DEPARTMENT:${d.id}`);
    for (const f of d.folders) order.push(`FOLDER:${f.id}`);
  }
  const keys = [...order.filter((k) => byKey.has(k)), ...[...byKey.keys()].filter((k) => !order.includes(k))];

  return keys.map((key) => {
    const list = byKey.get(key)!;
    const scope: ScopeRef = { type: list[0].scopeType, id: list[0].scopeType === 'TENANT' ? null : list[0].scopeType === 'DEPARTMENT' ? list[0].departmentId : list[0].folderId };
    const ownMax = Math.max(...list.map((g) => g.level));
    const inh = best([...implicit, ...inheritedSources(scope)]);
    const effective = Math.max(ownMax, inh?.level ?? 0);
    const rows = [...list]
      .sort((a, b) => b.level - a.level)
      .map((grant): AccessRow<G> => {
        if (grant.level >= effective) return { grant };
        if (inh && inh.level === effective && inh.level > ownMax) return { grant, coveredBy: inh };
        return { grant, includedIn: ownMax };
      });
    const inherited = !!inh && inh.level > ownMax;
    return { key, scope, effective, inherited, source: inherited ? inh : undefined, rows };
  });
}
