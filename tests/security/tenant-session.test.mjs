// Aktiver Tenant je Sitzung (Sicherheitsanalyse F-06): Ein Wechsel in der Browser-Erweiterung zieht die Web-Sitzung
// desselben System-Admins nicht mit, und umgekehrt.
import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';
import { as, signedIn, T, U } from './lib/state.mjs';

const extLogin = async (key) => {
  const ext = as(key);
  await ext.login({ headers: { 'x-bastion-client': 'extension', origin: 'chrome-extension://abcdef' }, body: { deviceLabel: 'Test' } });
  return ext;
};
const activeTenant = async (actor) => (await actor.get('/auth/session')).data.tenant?.id ?? null;

describe('Aktiver Tenant je Sitzung (F-06)', () => {
  let web;
  before(async () => {
    // S2 tritt mit Zustimmung der Tenant-Admins beiden Tenants bei
    web = await signedIn('S2');
    for (const [tenant, adminKey] of [[T.t1, 'A'], [T.t2, 'B']]) {
      assert.equal((await web.post(`/system/tenants/${tenant.id}/join`)).data.requested, true);
      const admin = await signedIn(adminKey);
      const req = (await admin.get('/tenant/join-requests')).data.find((r) => r.userId === U.S2.id);
      assert.equal((await admin.post(`/tenant/join-requests/${req.id}/approve`)).status, 200);
    }
  });
  after(async () => {
    const s = await signedIn('S2');
    for (const tenant of [T.t1, T.t2]) await s.post(`/system/tenants/${tenant.id}/leave`);
  });

  it('ein Wechsel in der Erweiterung ändert nicht den Tenant der Web-Sitzung', async () => {
    assert.equal((await web.post(`/system/tenants/${T.t1.id}/switch`)).status, 200);
    assert.equal(await activeTenant(web), T.t1.id);
    const ext = await extLogin('S2');
    assert.equal(await activeTenant(ext), T.t1.id, 'neue Sitzung startet im zuletzt gewählten Tenant');
    assert.equal((await ext.post(`/system/tenants/${T.t2.id}/switch`)).status, 200);
    assert.equal(await activeTenant(ext), T.t2.id);
    assert.equal(await activeTenant(web), T.t1.id, 'Web-Sitzung bleibt im eigenen Tenant');
  });

  it('ein Wechsel im Web ändert nicht den Tenant der Erweiterung', async () => {
    const ext = await extLogin('S2');
    const before = await activeTenant(ext);
    const target = before === T.t1.id ? T.t2.id : T.t1.id;
    assert.equal((await web.post(`/system/tenants/${target}/switch`)).status, 200);
    assert.equal(await activeTenant(web), target);
    assert.equal(await activeTenant(ext), before);
  });

  it('nach Austritt aus dem Tenant der Sitzung gilt wieder der Tenant des Kontos', async () => {
    const s = await signedIn('S2');
    assert.equal((await s.post(`/system/tenants/${T.t2.id}/switch`)).status, 200);
    const other = await signedIn('S2');
    assert.equal(await activeTenant(other), T.t2.id);
    assert.equal((await s.post(`/system/tenants/${T.t2.id}/leave`)).status, 200);
    assert.notEqual(await activeTenant(other), T.t2.id);
    // für after(): wieder beitreten nicht nötig, Austritt aus t2 ist bereits erfolgt
  });
});
