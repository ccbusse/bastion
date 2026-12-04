// Öffentlich erreichbare Endpunkte verraten keine genaue Version (Sicherheitsanalyse F-08)
import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { BASE } from './lib/client.mjs';

describe('Öffentliche Versionsangaben (F-08)', () => {
  it('/api/health meldet nur den Zustand', async () => {
    const r = await fetch(`${BASE}/api/health`);
    assert.equal(r.status, 200);
    assert.deepEqual(await r.json(), { status: 'ok' });
  });
  it('/api/auth/status nennt nur die Hauptversion (ältere Erweiterungen brauchen den Wert als Text)', async () => {
    const r = await fetch(`${BASE}/api/auth/status`);
    assert.equal(r.status, 200);
    const body = await r.json();
    assert.equal(typeof body.version, 'string');
    assert.match(body.version, /^\d+$/);
  });
});
