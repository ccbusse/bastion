// Änderung und Audit-Eintrag gelingen oder scheitern gemeinsam (Sicherheitsanalyse F-02).
// Nachgestellt mit einem Test-Trigger, der den Audit-Eintrag einer bestimmten Aktion scheitern lässt.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { describe, it } from 'node:test';
import { signedIn } from './lib/state.mjs';
import { WRONG_HASH } from './lib/client.mjs';

const dbContainer = process.env.BASTION_TEST_DB_CONTAINER;
const sql = (statement) =>
  execFileSync('docker', ['exec', '-i', dbContainer, 'psql', '-U', 'bastion', '-d', 'bastion', '-v', 'ON_ERROR_STOP=1', '-At', '-c', statement], { encoding: 'utf8' }).trim();
const needsDb = { skip: dbContainer ? false : 'BASTION_TEST_DB_CONTAINER fehlt (nur über run.sh)' };

async function withFailingAudit(name, fn) {
  sql(`CREATE OR REPLACE FUNCTION sectest_fail_audit() RETURNS trigger LANGUAGE plpgsql AS $$
       BEGIN
         IF NEW.action = 'department.created' AND NEW.metadata->>'name' = '${name}' THEN RAISE EXCEPTION 'sectest: audit failure'; END IF;
         RETURN NEW;
       END $$`);
  sql('CREATE TRIGGER sectest_fail_audit BEFORE INSERT ON audit_logs FOR EACH ROW EXECUTE FUNCTION sectest_fail_audit()');
  try {
    await fn();
  } finally {
    sql('DROP TRIGGER IF EXISTS sectest_fail_audit ON audit_logs');
    sql('DROP FUNCTION IF EXISTS sectest_fail_audit()');
  }
}

describe('Audit atomar (F-02)', () => {
  it('scheitert der Audit-Eintrag, wird die Änderung zurückgerollt', needsDb, async () => {
    const A = await signedIn('A');
    const name = `Audit-Fehler-${Date.now()}`;
    await withFailingAudit(name, async () => {
      const r = await A.post('/departments', { name, description: '' });
      assert.equal(r.status, 500);
      assert.equal(sql(`SELECT count(*) FROM departments WHERE name = '${name}'`), '0', 'Abteilung darf ohne Audit-Eintrag nicht bestehen');
      // Andere Aktionen sind nicht betroffen: Änderung und Eintrag landen gemeinsam
      const other = `${name}-ok`;
      assert.equal((await A.post('/departments', { name: other, description: '' })).status, 201);
      assert.equal(sql(`SELECT count(*) FROM departments WHERE name = '${other}'`), '1');
      assert.equal(sql(`SELECT count(*) FROM audit_logs WHERE action = 'department.created' AND metadata->>'name' = '${other}'`), '1');
    });
  });

  it('erwartete Fehler werden weiter protokolliert, auch wenn die Anfrage scheitert', needsDb, async () => {
    const A = await signedIn('A');
    const count = () => Number(sql(`SELECT count(*) FROM audit_logs WHERE action = 'auth.reauth_failed' AND actor_id = '${A.info.user.id}'`));
    const before = count();
    // Falsches Masterpasswort bei der erneuten Bestätigung: 4xx, der Fehlversuch landet trotzdem im Audit-Log
    const r = await A.post('/auth/verify', { authHash: WRONG_HASH });
    assert.ok(r.status >= 400 && r.status < 500, `Status ${r.status}`);
    assert.equal(count(), before + 1, 'Fehlversuch fehlt im Audit-Log');
    // Zähler für Fehlversuche wieder zurücksetzen, damit spätere Tests nicht in eine Sperre laufen
    assert.equal((await A.post('/auth/verify', { authHash: await A.authHash() })).status, 200);
  });

  it('scheitert das Schreiben nach einem erwarteten Fehler, wird der Eintrag eigenständig nachgetragen (Nachprüfung F-02)', needsDb, async () => {
    const A = await signedIn('A');
    const id = A.info.user.id;
    const count = () => Number(sql(`SELECT count(*) FROM audit_logs WHERE action = 'auth.reauth_failed' AND actor_id = '${id}'`));
    // Nur der erste Versuch (in der Transaktion der Anfrage) scheitert; die Sequenz zählt auch über das Zurückrollen hinweg
    sql('CREATE SEQUENCE IF NOT EXISTS sectest_audit_once');
    // SECURITY DEFINER: Die Anwendung schreibt mit eingeschränktem Konto, das die Test-Sequenz sonst nicht nutzen darf
    sql(`CREATE OR REPLACE FUNCTION sectest_fail_audit_once() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER AS $$
         BEGIN
           -- verschachtelt: nextval nur für genau diesen Eintrag (AND wertet nicht zwingend der Reihe nach aus)
           IF NEW.action = 'auth.reauth_failed' AND NEW.actor_id = '${id}' THEN
             IF nextval('sectest_audit_once') = 1 THEN
               RAISE EXCEPTION 'sectest: audit failure once';
             END IF;
           END IF;
           RETURN NEW;
         END $$`);
    sql('CREATE TRIGGER sectest_fail_audit_once BEFORE INSERT ON audit_logs FOR EACH ROW EXECUTE FUNCTION sectest_fail_audit_once()');
    try {
      const before = count();
      const r = await A.post('/auth/verify', { authHash: WRONG_HASH });
      assert.ok(r.status >= 400 && r.status < 500, `Status ${r.status}`);
      assert.equal(count(), before + 1, 'Fehlversuch nach gescheitertem ersten Schreibversuch nicht nachgetragen');
      // Belegt, dass der Fehlerpfad wirklich durchlaufen wurde: erster Versuch gescheitert (1), Nachtrag gelungen (2)
      assert.equal(sql('SELECT last_value FROM sectest_audit_once'), '2');
    } finally {
      sql('DROP TRIGGER IF EXISTS sectest_fail_audit_once ON audit_logs');
      sql('DROP FUNCTION IF EXISTS sectest_fail_audit_once()');
      sql('DROP SEQUENCE IF EXISTS sectest_audit_once');
    }
    assert.equal((await A.post('/auth/verify', { authHash: await A.authHash() })).status, 200);
  });

  it('die Hash-Kette bleibt intakt', async () => {
    const S = await signedIn('S');
    assert.equal((await S.get('/system/audit/verify')).data.ok, true);
  });
});
