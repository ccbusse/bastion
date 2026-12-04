<p align="center"><img src="branding/bastion-logo.svg" alt="Bastion" width="320"></p>

<p align="center"><b>Ihre Schlüssel. Ihre Festung.</b><br>Ein selbst gehosteter Passwort-Tresor mit Zero-Knowledge-Architektur, für Teams, Familien und dich selbst.</p>

<p align="center"><a href="README.md">English</a> · <a href="docs/OPERATIONS.de.md">Betriebsanleitung</a> · <a href="docs/SECURITY.md">Sicherheitskonzept</a> · <a href="https://github.com/ccbusse/bastion/releases">Releases</a></p>

![Bastion-Tresor](docs/screenshots/vault.png)

Alle Einträge werden im Browser verschlüsselt. Der Server sieht weder Passwörter noch Masterpasswörter.

* **Für Unternehmen:** Abteilungen und Ordner, fein abgestufte Rollen, Einladungen mit Fingerprint-Abgleich, Audit-Log mit Hash-Kette, Kontowiederherstellung durch Admins.
* **Privat:** gemeinsame Ordner für den Haushalt, ein persönlicher Tresor für jede Person, Zwei-Faktor-Anmeldung, Browser-Erweiterung.
* **Backups:** tägliches verschlüsseltes Datenbank-Backup und ein Notfall-Backup, das sich offline ohne Bastion öffnen lässt.
* **Einfach zu betreiben:** ein Docker-Compose-Stack mit automatischem TLS. Oberfläche auf Deutsch und Englisch.

| Abteilungen & Ordner | Sicherheitsbericht |
|---|---|
| ![Abteilungen und Ordner](docs/screenshots/structure.png) | ![Sicherheitsbericht](docs/screenshots/report.png) |

## Installation

Du brauchst einen Linux-Server mit Docker, Compose v2 und [cosign](docs/OPERATIONS.de.md#cosign-installieren) (prüft die Signaturen).

```bash
B=https://github.com/ccbusse/bastion/releases/latest/download
curl -fsSLO "$B/install.sh" -O "$B/SHA256SUMS" -O "$B/SHA256SUMS.sigstore.json"
cosign verify-blob --bundle SHA256SUMS.sigstore.json SHA256SUMS \
  --certificate-identity-regexp '^https://github\.com/ccbusse/bastion/\.github/workflows/release\.yml@refs/(tags/v[0-9]+\.[0-9]+\.[0-9]+|heads/master)$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  && grep -E ' [ *]install.sh$' SHA256SUMS | sha256sum -c - && bash install.sh
```

Das Skript lädt die aktuelle Version, fragt nach deiner Domain, erzeugt alle Geheimnisse und startet Bastion. Danach die angezeigte Einrichtungsadresse öffnen und das eigene Masterpasswort festlegen.

Installation von Hand, Signaturprüfung der Images, Betrieb hinter einem Reverse Proxy, Aktualisierung und Backups: siehe **[Betriebsanleitung](docs/OPERATIONS.de.md)**.

## Aktualisieren

Zuerst das [Changelog](CHANGELOG.md) lesen, dann im Ordner der Installation:

```bash
B=https://github.com/ccbusse/bastion/releases/latest/download
curl -fsSLO "$B/update.sh" -O "$B/SHA256SUMS" -O "$B/SHA256SUMS.sigstore.json"
cosign verify-blob --bundle SHA256SUMS.sigstore.json SHA256SUMS \
  --certificate-identity-regexp '^https://github\.com/ccbusse/bastion/\.github/workflows/release\.yml@refs/(tags/v[0-9]+\.[0-9]+\.[0-9]+|heads/master)$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  && grep -E ' [ *]update.sh$' SHA256SUMS | sha256sum -c - && bash update.sh
```

Das Skript prüft die Dateien des Releases (Prüfsummen, mit installiertem [cosign](https://docs.sigstore.dev/cosign/system_config/installation/) auch die Signaturen), erstellt ein Backup und startet die neue Version. Die Images sind darin per Digest festgelegt.

## Mehr

* [Betriebsanleitung](docs/OPERATIONS.de.md): Installation im Detail, Aktualisieren, Datenbank- und Notfall-Backup, Rechtemodell, Browser-Erweiterung
* [Entwicklung](docs/DEVELOPMENT.de.md): Architektur, aus dem Quellcode bauen, Releases
* [Mitwirken](CONTRIBUTING.md) (Englisch)
* [Sicherheitskonzept](docs/SECURITY.md). Schwachstellen bitte vertraulich über [Security → Report a vulnerability](https://github.com/ccbusse/bastion/security/advisories/new) melden, nicht in öffentlichen Issues.

## Lizenz

[AGPL-3.0-or-later](LICENSE). Wer eine veränderte Version anderen über ein Netzwerk anbietet, muss ihnen auch deren Quellcode zugänglich machen.
