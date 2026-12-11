# Bastion – Hinweise für KI-Agenten

> Diese Datei gibt es zweimal: `CLAUDE.md` und `AGENTS.md`. Beide müssen **identisch** sein. Wer eine ändert, ändert die andere im selben Commit mit (`cmp CLAUDE.md AGENTS.md`).

Bastion ist ein selbst gehosteter Zero-Knowledge-Passwortmanager für Teams (Tenants → Abteilungen → Ordner → Einträge). Details: [CONTRIBUTING.md](CONTRIBUTING.md), [docs/DEVELOPMENT.de.md](docs/DEVELOPMENT.de.md), [docs/SECURITY.md](docs/SECURITY.md), [docs/OPERATIONS.de.md](docs/OPERATIONS.de.md).

## Aufbau

| Ordner | Inhalt |
|---|---|
| `server/` | API: C#, .NET 10, ASP.NET Core, EF Core, PostgreSQL 17. Migrationen in `src/Bastion.Server/Data/Migrations/` (nummerierte SQL-Dateien) |
| `web/` | React, TypeScript, Vite, react-query, i18next. Kryptografie in `web/src/lib/crypto/` |
| `web/tool/` | Offline-Notfall-Werkzeug (`bastion-notfall-werkzeug.html`) |
| `extension/` | Browser-Erweiterung (Manifest V3), nutzt die Kryptografie aus `web/` |
| `backup/` | Datenbank-Backup-Image (pg_dump + age) |
| `caddy/` | Reverse-Proxy |
| `scripts/` | `install.sh`, `update.sh`, `release.sh` |
| `tests/` | `common/` (gemeinsame Bausteine), `backup/` (Backup-/Restore-Test der CI) |

## Grundregeln

- **Zero-Knowledge:** Der Server sieht nie Klartext-Geheimnisse oder Masterpasswörter. Ver- und Entschlüsselung nur im Browser, nur mit den vorhandenen Primitiven aus `web/src/lib/crypto/`. Keine neuen Krypto-Bibliotheken.
- **Rechte** vererben sich Tenant → Abteilung → Ordner → Unterordner (`AccessContext`, `PermissionService`). Verliert jemand Zugriff: `PermissionService.PruneKeys` und Schlüsselerneuerung im Browser (`afterAccessChange`, `rotateRecommendedFolders`).
- **Nebenläufigkeit:** Jede schreibende Anfrage läuft in einer Transaktion (`BeginOrJoinTransactionAsync`). Ordnerschlüssel-Erneuerung sperrt mit `FOR UPDATE`, Schlüsselverteilung und Schreiben von Einträgen mit `FOR SHARE`. Neue Schreibpfade folgen diesem Muster.
- **Migrationen** nur vorwärts; veröffentlichte Migrationen nie ändern, immer eine neue nummerierte Datei anlegen.
- **Zwei Sprachen:** Jeder sichtbare Text in `web/src/i18n/de.ts` **und** `en.ts`, Hilfetexte in `web/src/help/de.ts` **und** `en.ts`. Neue Fehlercodes des Servers brauchen eine Übersetzung.
- **Audit:** Sicherheitsrelevante Aktionen schreiben einen Audit-Eintrag (`AuditService`).
- **Changelog:** Alles, was Nutzer oder Betreiber merken, unter `## [Unveröffentlicht]` in `CHANGELOG.md` (Deutsch).
- **Keine Secrets** in Code, Tests oder Commits; in Tests `example.com` / `*.test`.
- Kommentare und Commit-Nachrichten auf Deutsch, Kommentare erklären das *Warum*.

## Prüfen vor dem PR (wie die CI)

```bash
cd server && dotnet format whitespace --verify-no-changes && dotnet build -c Release && dotnet test -c Release
cd web && npm ci && npm run typecheck && npm run build
cd extension && npm ci && npm run typecheck && npm run build
bash tests/backup/run.sh   # braucht Docker und das Image bastion:latest
```

Build-Warnungen sind in der CI Fehler.

## Ablauf: Änderung bis Release

1. Branch von `master`, Änderung, Changelog-Eintrag, PR. CI muss grün sein, dann mergen.
2. Auf `master`: `scripts/release.sh X.Y.Z` (setzt Version überall, macht aus *Unveröffentlicht* den Versionsabschnitt, committet „Bastion X.Y.Z“, Tag `vX.Y.Z`).
3. `git push origin master && git push origin vX.Y.Z`. Der Workflow *Release* wartet auf die grüne CI, baut, scannt und signiert die Images, pinnt sie per Digest in der `compose.yml` des Releases und legt das GitHub-Release an.
4. CI- und Release-Läufe selbst beobachten und das Ergebnis melden.

## Betrieb

- Agenten haben **keinen Zugriff auf die Produktion**. Updates führt der Betreiber selbst aus (`update.sh` aus dem GitHub-Release). Bei Problemen dort Diagnosebefehle vorschlagen, nicht selbst ausführen.
- Die Produktion läuft hinter pfSense/HAProxy mit `TLS_MODE=internal` und `TRUSTED_PROXIES`.
