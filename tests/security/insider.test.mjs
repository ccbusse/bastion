// Lücken aus dem Penetrationstest vom 2026-12-05 (Angriffe aus der eigenen Organisation), siehe docs/SECURITY.md Abschnitt 9:
// P-01 Ordner anlegen ohne eigenen Zugriff (Schlüssel bekannt), P-02 Schutzeinstellungen ohne Tenant-Admin abschalten,
// P-03 Vertrauensanker mit einer übernommenen Sitzung ersetzen.
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { after, before, describe, it } from 'node:test';
import { anchorOf, C, FAKE_ENC, ok, wrapSigned } from './lib/client.mjs';
import { signedIn, T, U } from './lib/state.mjs';

const t1 = T.t1;

/** Ordner anlegen wie der Web-Client: Empfänger abfragen, Schlüssel erzeugen, signiert verpacken. */
async function createFolder(a, { parentId, inherit }) {
  const q = `inherit=${inherit}${parentId ? `&parentId=${parentId}` : ''}`;
  const rec = await a.get(`/departments/${t1.dept}/recipients?${q}`);
  const id = randomUUID();
  if (rec.status !== 200) return { id, rec, res: rec };
  const raw = C.randomBytes(32);
  const secretRaw = C.randomBytes(32);
  const keys = [];
  for (const r of rec.data) keys.push({ userId: r.userId, ...(await wrapSigned(a, id, r.userId, r.publicKey, raw, r.reveal ? secretRaw : null)) });
  const res = await a.post('/folders', { id, departmentId: t1.dept, ...(parentId ? { parentId } : {}), name: `P01-${id.slice(0, 8)}`, inheritPermissions: inherit, keys });
  return { id, rec, res };
}

describe('P-01: Wer einen Ordner anlegt, muss ihn selbst sehen dürfen (er kennt dessen Schlüssel)', () => {
  let A, DM;
  before(async () => {
    A = await signedIn('A');
    DM = await signedIn('DM');
  });

  it('Abteilungs-Manager: kein Unterordner im gesperrten Ordner, weder Empfänger noch Anlegen', async () => {
    const rec = await DM.get(`/departments/${t1.dept}/recipients?inherit=true&parentId=${t1.f2}`);
    assert.equal(rec.status, 403);
    assert.equal(rec.data.message, 'FOLDER_ACCESS_REQUIRED');
    // Direkt angelegt (ohne vorherige Empfängerabfrage), mit einem Schlüssel für den Admin
    const id = randomUUID();
    const pk = (await A.get('/auth/session')).data.keys.publicKey;
    const key = await wrapSigned(DM, id, U.A.id, pk, C.randomBytes(32), C.randomBytes(32));
    const res = await DM.post('/folders', { id, departmentId: t1.dept, parentId: t1.f2, name: 'Unterordner', inheritPermissions: true, keys: [{ userId: U.A.id, ...key }] });
    assert.equal(res.status, 403);
    assert.equal(res.data.message, 'FOLDER_ACCESS_REQUIRED');
  });

  it('Abteilungs-Manager: kein gesperrter Ordner ohne eigenen Zugriff', async () => {
    const { res } = await createFolder(DM, { inherit: false });
    assert.equal(res.status, 403);
    assert.equal(res.data.message, 'FOLDER_ACCESS_REQUIRED');
  });

  it('Abteilungs-Manager: Ordner mit Vererbung weiterhin möglich (er sieht ihn selbst)', async () => {
    const { id, res } = await createFolder(DM, { inherit: true });
    assert.equal(res.status, 201, JSON.stringify(res.data));
    assert.equal((await A.del(`/folders/${id}`)).status, 200);
  });

  it('Tenant-Admin: Unterordner im gesperrten Ordner weiterhin möglich', async () => {
    const { id, res } = await createFolder(A, { parentId: t1.f2, inherit: true });
    assert.equal(res.status, 201, JSON.stringify(res.data));
    assert.equal((await A.del(`/folders/${id}`)).status, 200);
  });

  describe('Strukturverwalter ohne Tresorrechte', () => {
    let role, assignment, RV;
    before(async () => {
      role = ok(await A.post('/roles', { name: `Struktur-${randomUUID().slice(0, 6)}`, description: '', permissions: ['tenant.structure.manage'] }), 'role');
      assignment = ok(await A.post('/assignments', { userId: U.RV.id, roleId: role.id, scopeType: 'TENANT' }), 'assign');
      RV = await signedIn('RV');
    });
    after(async () => {
      await A.del(`/assignments/${assignment.id}`);
      await A.del(`/roles/${role.id}`);
    });

    it('kann keinen Ordner anlegen, den er nicht sehen darf', async () => {
      for (const opts of [{ inherit: true }, { inherit: false }, { parentId: t1.f2, inherit: true }]) {
        const { res } = await createFolder(RV, opts);
        assert.equal(res.status, 403, JSON.stringify(opts));
        assert.equal(res.data.message, 'FOLDER_ACCESS_REQUIRED');
      }
    });
  });
});

describe('P-02: Schutzeinstellungen des Tenants schalten nur Tenant-Admins ab', () => {
  let A, RV, role, assignment;
  before(async () => {
    A = await signedIn('A');
    ok(await A.patch('/tenant', { requireJoinApproval: true }), 'baseline');
    role = ok(await A.post('/roles', { name: `Einstellungen-${randomUUID().slice(0, 6)}`, description: '', permissions: ['tenant.settings.manage'] }), 'role');
    assignment = ok(await A.post('/assignments', { userId: U.RV.id, roleId: role.id, scopeType: 'TENANT' }), 'assign');
    RV = await signedIn('RV');
  });
  after(async () => {
    await A.patch('/tenant', { requireJoinApproval: true });
    await A.del(`/assignments/${assignment.id}`);
    await A.del(`/roles/${role.id}`);
  });

  it('Einstellungsverwalter kann die Zustimmungspflicht für System-Admins nicht abschalten', async () => {
    const r = await RV.patch('/tenant', { requireJoinApproval: false });
    assert.equal(r.status, 403);
    assert.equal(r.data.message, 'TENANT_ADMIN_REQUIRED');
    assert.equal((await A.get('/tenant')).data.requireJoinApproval, true);
  });

  it('andere Einstellungen und das Einschalten bleiben erlaubt', async () => {
    const name = (await A.get('/tenant')).data.name;
    assert.equal((await RV.patch('/tenant', { name, requireJoinApproval: true })).status, 200);
  });

  it('Tenant-Admin kann sie weiterhin abschalten', async () => {
    assert.equal((await A.patch('/tenant', { requireJoinApproval: false })).status, 200);
    assert.equal((await A.patch('/tenant', { requireJoinApproval: true })).status, 200);
  });
});

describe('P-03: Vertrauensanker nur mit dem privaten Kontoschlüssel ersetzen', () => {
  let ED, VW, original;
  before(async () => {
    ED = await signedIn('ED');
    VW = await signedIn('VW');
    original = ok(await ED.get('/keys/anchor'), 'anchor').anchor;
  });
  const current = async () => (await ED.get('/keys/anchor')).data.anchor;

  it('ohne Signatur abgewiesen', async () => {
    const r = await ED.post('/keys/folders/attest', { attestations: [], anchor: FAKE_ENC });
    assert.equal(r.status, 400);
    assert.equal(await current(), original);
  });

  it('mit ungültiger Signatur abgewiesen (übernommene Sitzung ohne Masterpasswort)', async () => {
    const r = await ED.post('/keys/folders/attest', { attestations: [], anchor: FAKE_ENC, anchorSignature: 'A'.repeat(684) });
    assert.equal(r.status, 400);
    assert.equal(r.data.message, 'INVALID_ANCHOR_SIGNATURE');
    assert.equal(await current(), original);
  });

  it('Signatur über einen anderen Anker oder von einem anderen Konto abgewiesen', async () => {
    const tenantId = ED.info.tenant.id;
    const forOther = await C.signAnchorUpdate(ED.keys.signKey, tenantId, U.ED.id, original);
    assert.equal((await ED.post('/keys/folders/attest', { attestations: [], anchor: FAKE_ENC, anchorSignature: forOther })).status, 400);
    const byOther = await C.signAnchorUpdate(VW.keys.signKey, tenantId, U.ED.id, FAKE_ENC);
    assert.equal((await ED.post('/keys/folders/attest', { attestations: [], anchor: FAKE_ENC, anchorSignature: byOther })).status, 400);
    assert.equal(await current(), original);
    assert.ok(await anchorOf(ED), 'Anker bleibt für den Client lesbar');
  });

  it('der eigene Browser kann den Anker weiterhin vermerken', async () => {
    const sig = await C.signAnchorUpdate(ED.keys.signKey, ED.info.tenant.id, U.ED.id, original);
    const r = await ED.post('/keys/folders/attest', { attestations: [], anchor: original, anchorSignature: sig });
    assert.equal(r.status, 200, JSON.stringify(r.data));
    assert.equal(await current(), original);
  });
});
