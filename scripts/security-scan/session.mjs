// Gibt den Sitzungscookie eines Tenant-Admins der Testinstanz aus (für den angemeldeten ZAP-Scan in security-scan.sh).
// Voraussetzung: tests/security/run.sh hat die Testdaten angelegt (tests/security/.build/state.json).
import { signedIn } from '../../tests/security/lib/state.mjs';

const A = await signedIn('A');
const cookie = Object.values(A.jar).find((c) => /_sid=/.test(c));
if (!cookie) throw new Error('Kein Sitzungscookie erhalten');
process.stdout.write(cookie);
