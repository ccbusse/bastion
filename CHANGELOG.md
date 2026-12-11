# Änderungen

Alle nennenswerten Änderungen an Bastion. Versionen nach [Semantic Versioning](https://semver.org/lang/de/): Fehlerbehebung → Patch, neue Funktion → Minor, inkompatible Änderung → Major.
Vor jedem Update den Abschnitt der neuen Version lesen, besonders **Hinweise zum Update**.

Neue Einträge kommen unter *Unveröffentlicht*; `scripts/release.sh X.Y.Z` macht daraus die neue Version.

## [Unveröffentlicht]

## [2.16.0] – 2026-12-11

### Neu
- **E-Mail-Adresse merken:** Auf der Anmeldeseite lässt sich die E-Mail-Adresse per Checkbox auf dem Gerät speichern (nur im Browser, standardmäßig aus). Beim nächsten Besuch ist sie vorausgefüllt und der Cursor steht direkt im Masterpasswort-Feld. Haken entfernen und anmelden löscht sie wieder.

### Geändert
- Seitenleiste: Abteilungen und Tenant-Auswahl heben sich mit hellerem Hintergrund und Rahmen besser vom Untergrund ab.

## [2.15.1] – 2026-12-11

### Sicherheit
- **.NET-Laufzeit 10.0.16:** Das Server-Image enthält jetzt .NET 10.0.16 statt 10.0.15. Behoben werden damit Denial-of-Service-Lücken in .NET und ASP.NET Core (CVE-2026-128145, CVE-2026-133285, CVE-2026-133289, CVE-2026-133298, CVE-2026-136568) und eine Rechteausweitung in ASP.NET Core (CVE-2026-133290). Update empfohlen.

## [2.15.0] – 2026-12-08

### Neu
- Ordner verschieben (*Abteilungen & Ordner → Verschieben*, nur Tenant-Admins): Ein Ordner wandert samt Unterordnern und Einträgen in eine andere Abteilung oder unter einen anderen Ordner. Die Rechte richten sich danach nach dem neuen Ort: Berechtigte der Zielabteilung erhalten den Ordnerschlüssel automatisch, wer den Zugriff verliert, verliert auch die Schlüssel, und die betroffenen Ordnerschlüssel werden direkt im Anschluss erneuert. Direkt am Ordner vergebene Rechte bleiben erhalten. Im Audit-Log als `folder.moved`.

## [2.14.0] – 2026-12-06

### Sicherheit
- **Schlüsselrotation und parallele Zugriffe:** Jeder Ordner führt eine Schlüsselgeneration (`folders.key_version`, Migration `0011_folder_key_version`). Beim Schreiben von Einträgen, Verteilen von Ordnerschlüsseln und Hochladen von Notfall-Schlüsselpaketen werden die Ordnerzeilen serialisiert und die verwendete Generation geprüft. Ein noch offener Browser-Tab mit älterem Schlüssel erhält `409 FOLDER_KEY_CHANGED`, lädt den aktuellen Schlüssel nach und verschlüsselt automatisch neu.
- **Audit-Log-Prüfung:** Fehlt die gespeicherte Grundlinie (`audit.baseline`), obwohl Einträge ohne HMAC vorliegen, schlägt die Kettenprüfung mit `BASELINE_MISSING` fehl und legt keine neue Grundlinie automatisch an; beschädigte Grundlinien liefern `BASELINE_INVALID`.
- **SSRF-Schutz für IPv6:** `NetGuard` verwirft IPv6-Zonenkennungen (`%…`), blockiert zusätzliche Übergangs- und Sonderbereiche (`::/96`, NAT64, 6to4 mit Prüfung der eingebetteten IPv4-Adresse, `fec0::/10`, `100::/64`, `fd00:ec2::254`) sowie eigene IPv6-Container-Netze und prüft das Host-Format auch bei SMTP.
- **SFTP-Exportziele:** Die SSH-Server-Kennung wird vor dem ersten Test ohne Übertragung von Zugangsdaten abgerufen (`POST /api/emergency/auto/hostkey`) und muss vom System-Admin ausdrücklich bestätigt werden. Bei geänderter Server-Kennung müssen Zugangsdaten neu eingegeben werden.
- **Vertrauensanker und Notfallschlüssel:** Neue Tenants und neu bestätigte Vertrauensanker ohne ältere unsignierte Schlüssel aktivieren den Herkunftsnachweis sofort (`folderKeyAuth`). Bei abweichendem Vertrauensanker stoppt der Browser jegliche Schlüsselweitergabe und -erneuerung. Der Fingerprint des Notfallschlüssels wird im Browser lokal aus dem öffentlichen Schlüssel berechnet und vor jeder Freigabe geprüft.
- **Mandanten- und 2FA-Schutz:** Die 2FA-Pflicht eines Tenants lässt sich auch über die Systemverwaltung nicht mehr durch System-Admins abschalten. Beim Verlassen, Deaktivieren oder Löschen eines System-Admins mit mehreren Tenants werden Mitgliedschaften, Admin-Prüfungen und Schlüsselbereinigungen konsequent über alle Tenants ausgeführt.
- **Automatische Sperre und Speicherhygiene:** Browser-Erweiterung und Web-App prüfen die Ablaufzeit beim Öffnen, bei Fokuswechsel und nach Ruhezustand gegen die Echtzeit; das geöffnete Popup sperrt sich sofort bei Ablauf. Beim Sperren und Abmelden werden auch im Speicher gehaltene Ordnerschlüssel überschrieben.
- **Transaktionen, Infrastruktur und Lieferkette:** Rein lesende POST-Endpunkte und externe Verbindungstests belegen keine offene Datenbanktransaktion mehr; Benachrichtigungsmails werden erst nach dem Commit versendet; `CreateTenant` läuft atomar in einem Savepoint. `X-Frame-Options` auf `DENY` angeglichen; Steuerzeichen in SMB-Feldern und Zugangsdaten in WebDAV-URLs werden abgelehnt; im Release-Workflow wird das gepushte Image-Digest vor dem Signieren geprüft und das Installationsarchiv in die signierte `SHA256SUMS` aufgenommen.

### Fehlerbehebung
- **Datenbank-Backup:** Zeitplanung bei der Sommerzeit-Umstellung (nicht existierende lokale Uhrzeit wie `02:30` in `Europe/Berlin`) stürzt nicht mehr ab; Sperrdatei wird bei Fehlern zuverlässig freigegeben und auch bei `restore` berücksichtigt.
- **Notfall-Backup und -Werkzeug:** Verschieben in den und aus dem Papierkorb aktualisiert `updated_at`, sodass änderungsbasierte automatische Exporte es erfassen; parallele manuelle Einzelexporte überspringen keinen geplanten Gesamtlauf mehr. Im Offline-Werkzeug wurde das Script-Escaping korrigiert, das Gzip-Entpacken und KDF-Parameter begrenzt sowie beim Schließen der komplette Zustand geleert.
- **Sonstiges:** Atomare Bedingungen gegen parallele Mehrfachausführung bei Einladungsannahme, 2FA-Aktivierung und Beitrittsanfragen; Socket-Freigabe bei fehlgeschlagener SMTP-Anmeldung; Härtungen in `caddy/entrypoint.sh`, `scripts/install.sh`, `scripts/update.sh`, `scripts/release.sh` und `.dockerignore`.

### Hinweise zum Update
- Datenbank-Migration `0011_folder_key_version` (neue Spalte `folders.key_version`, läuft automatisch beim Start).
- Beim Datenbank-Restore vorab sowohl `bastion` als auch `backup` stoppen (`docker compose stop bastion backup`).

## [2.13.1] – 2026-12-05

### Sicherheit
- Einen Ordner kann nur noch anlegen, wer ihn anschließend selbst sehen darf. Bisher konnte z. B. ein Abteilungs-Manager einen Unterordner in einem gesperrten Ordner anlegen; da sein Browser den Schlüssel erzeugt, kannte er ihn und hätte alles entschlüsseln können, was Berechtigte dort speichern. Gesperrte Ordner ohne eigene Zuweisung legen jetzt Tenant-Admins an; Strukturverwalter ohne Tresorrechte legen keine Ordner mehr an. Die Schaltfläche *Neuer Unterordner* erscheint nur noch, wo das möglich ist.
- 2FA-Pflicht und Zustimmungspflicht für den Beitritt von System-Admins kann nur noch ein Tenant-Admin abschalten, nicht mehr jedes Konto mit dem Recht „Einstellungen verwalten“.
- Der Vertrauensanker eines Kontos lässt sich nicht mehr mit einer übernommenen Sitzung allein ersetzen. Der Browser signiert den neuen Anker mit dem Kontoschlüssel, der Server prüft die Signatur.

## [2.13.0] – 2026-12-04

### Neu
- Neuer Eintragstyp **GPG-Schlüssel**: Benutzer-ID, Fingerprint/Key-ID, Gültigkeit und öffentlicher Schlüssel in der Übersicht; privater Schlüssel, Passphrase und Notizen geheim. Auch in der Suche, im Export und im Notfall-Werkzeug.
- Rechte eines Benutzers (*Benutzer → Rollen*): Die Zugriffsstufen sind nach Bereich gruppiert, mit farbigem Abzeichen je Stufe und der dort wirksamen Stufe, auch geerbter. Vergaben, die in einer höheren Stufe enthalten oder von einem übergeordneten Bereich überdeckt sind, werden blass mit Erklärung angezeigt.

### Geändert
- Seitenleiste: Ein Klick auf einen geöffneten, aufgeklappten Ordner klappt ihn wieder zu.
- Rechte-Dialog: Eine gewählte, aber nicht gewährte Zugriffsstufe oder Verwaltungsrolle geht beim Schließen verloren; ein kurzer Hinweis sagt das jetzt.
- Browser-Erweiterung: zeigt GPG-Schlüssel an und kommt mit künftigen, ihr unbekannten Eintragstypen zurecht.

### Sicherheit
- Die `compose.yml` eines Releases legt alle Images per Digest fest; Docker startet damit genau das geprüfte und signierte Image. Die Prüfsummenliste `SHA256SUMS` wird im Release mit cosign signiert. Installation und Update laufen über `install.sh` bzw. das neue `update.sh`, die vor dem Ausführen selbst geprüft werden (siehe Betriebsanleitung) und ihrerseits die geladenen Dateien und die Signaturen aller Images prüfen. cosign ist dafür Pflicht.
- Änderung und Audit-Eintrag gelingen oder scheitern gemeinsam. Jede ändernde Anfrage läuft in einer Datenbank-Transaktion, ihre Audit-Einträge werden darin unmittelbar vor dem Bestätigen geschrieben. Erwartete Fehler wie ein falsches Passwort werden weiterhin protokolliert, notfalls eigenständig nachgetragen.
- Neu laden (F5) sperrt den Tresor wieder. Die mit 2.8.0 eingeführte verschlüsselte Ablage der entsperrten Schlüssel im Tab ist samt Server-Endpunkt entfernt; die Schlüssel liegen wieder nur im Arbeitsspeicher der geöffneten Seite.
- Die Browser-Erweiterung füllt nur noch aus, wenn die Seite genau die im Eintrag gespeicherte Herkunft hat: Protokoll, Host und Port. `www.example.de` und `example.de` gelten nicht mehr als gleich, ein anderer Port ebenfalls nicht. Unmittelbar vor dem Ausfüllen wird die Seite in ihr selbst noch einmal mit dem Eintrag verglichen.
- Der Suchbegriff der Tresorsuche steht nicht mehr in der Adresse (bisher `?q=`), sondern nur im Arbeitsspeicher der Seite. So landet er nicht in Browserverlauf, Screenshots oder Zugriffslogs. Er bleibt beim Wechsel zwischen Ordnern erhalten, nicht aber beim Neuladen.
- Der aktive Tenant gilt je Sitzung statt je Konto. Wechselt ein System-Admin den Tenant in der Browser-Erweiterung, bleibt seine Web-Sitzung im bisherigen Tenant und umgekehrt; neue Anmeldungen starten im zuletzt gewählten. Wird einem System-Admin die Tenant-Rolle entzogen, ist der Tenant in keiner seiner Sitzungen mehr aktiv. Die Doku beschreibt die Erweiterung genauer: Sie ändert keine Einträge, schreibt aber Audit-Ereignisse und darf für System-Admins den Tenant der eigenen Sitzung wechseln.
- `install.sh` schlägt nicht mehr vor, allen privaten Netzen als Proxy zu vertrauen (`private_ranges`), sondern verlangt die Adresse des Proxys und warnt bei großen Netzen. Caddy warnt beim Start, wenn `private_ranges` gesetzt ist.
- `/api/health` nennt keine Version mehr, `/api/auth/status` nur noch die Hauptversion. Die genaue Version sehen angemeldete System-Admins in den Systemeinstellungen.
- Rechte-Ansicht: Tenant-Administratoren werden überall mit der höchsten Stufe angezeigt, und Tresorrechte älterer gemischter Rollen fließen in die wirksame Stufe ein.

### Hinweise zum Update
- Aktualisieren ab jetzt mit `update.sh` (siehe Betriebsanleitung, *Aktualisieren*): Es lädt die `compose.yml` des Releases mit per Digest festgelegten Images, prüft sie, erstellt ein Backup und startet neu. `BASTION_VERSION` in `.env` wird nicht mehr verwendet. Eigene Änderungen an `compose.yml` (außer dem Caddyfile) aus der gesicherten Kopie nachziehen.
- **cosign ist jetzt Pflicht** für `install.sh` und `update.sh`. Vor dem Update einmalig installieren (Betriebsanleitung, Abschnitt *cosign installieren*); bewusst ohne cosign nur mit `BASTION_ALLOW_UNSIGNED=ja`.
- Datenbank-Migration `0010_session_active_tenant` (neue Spalte, läuft automatisch beim Start).
- Neu laden (F5) verlangt wieder das Masterpasswort, wie vor 2.8.0.
- Browser-Erweiterung: Einträge, deren URL sich nur durch `www.` oder den Port von der Anmeldeseite unterscheidet, werden nicht mehr vorgeschlagen. Dann die URL im Eintrag genau so eintragen, wie sie im Browser steht (z. B. `https://www.example.de`).
- Ältere Browser-Erweiterungen kennen den GPG-Schlüssel nicht; der Server liefert ihnen solche Einträge deshalb nicht aus, alles andere funktioniert wie bisher. GPG-Schlüssel erscheinen in der Erweiterung, sobald die neue Version aus dem Chrome Web Store bzw. von Firefox Add-ons installiert ist.

## [2.12.0] – 2026-12-01

### Neu
- Browser-Erweiterung: Die Firefox-Version ist bei Firefox Add-ons veröffentlicht. Unter *Werkzeuge → Browser-Erweiterung* führen zwei Buttons mit Browser-Logo zum Chrome Web Store (auch Edge, Brave, Opera) und zu Firefox Add-ons; die Schritte zur Einrichtung gelten für beide.

### Geändert
- Hilfe und Betriebsanleitung nennen beide Stores. In Firefox sperrt sich die Erweiterung nicht beim Sperren des Rechners, da Firefox das nicht meldet; die Sperre nach Inaktivität und beim Browser-Neustart gilt weiterhin.

## [2.11.0] – 2026-11-30

### Neu
- Suche: durchsucht immer den ganzen Tresor, auch die Namen von Abteilungen und Ordnern (passt ein Name, erscheinen alle Einträge darin, auch aus Unterordnern). Treffer sind orange markiert; in der Seitenleiste werden Abteilungen und Ordner mit Treffern aufgeklappt, kräftig bei passendem Namen, dezent mit Trefferzahl bei passenden Einträgen. Ein Klick auf einen Ordner grenzt die laufende Suche darauf ein.

## [2.10.1] – 2026-11-30

### Abhängigkeiten
- Aktualisierte Basis-Images: Debian (App und Caddy), Postgres 17.12 (Datenbank und Backup, nur Systempakete, gleiche Postgres-Version), Node und .NET SDK für den Build.
- vite 8.4.0, lucide-react 1.81.0, @tanstack/react-query 5.108.4, i18next 27.2.9, react-router 8.5.3; im Release-Workflow cosign-installer 4.1.4.

## [2.10.0] – 2026-11-27

### Neu
- Export: Persönlicher Tresor, Abteilungen, Ordner und Unterordner lassen sich in einer Baumansicht einzeln an- und abwählen, mit Anzahl der Einträge je Zweig. Ein Haken an einer Abteilung oder einem Ordner nimmt alle Unterordner mit. Vorausgewählt ist wie bisher nur der persönliche Tresor.

### Abhängigkeiten
- Npgsql.EntityFrameworkCore.PostgreSQL 10.0.4 (mit EF Core 10.0.15), QRCoder 1.9.0, @tanstack/react-query 5.108.1, i18next 27.2.2, react-i18next 18.0.3, react-router 8.5.2, lucide-react 1.76.0, aktuelles Go-Basis-Image für den Build von Caddy.

## [2.9.0] – 2026-11-27

### Neu
- Eintrag anlegen und bearbeiten: Der Zauberstab im Passwortfeld klappt die Optionen des Passwortgenerators auf (Länge, Groß- und Kleinbuchstaben, Ziffern, Sonderzeichen, verwechselbare Zeichen). Jede Änderung erzeugt das Passwort sofort neu.
- Browser-Erweiterung für Firefox (ab Version 140): `npm run build:firefox` baut das Paket für addons.mozilla.org samt Quellcode-Archiv für die Prüfung durch Mozilla. Das Popup öffnet dort mit Alt+Umschalt+B, da Strg+Umschalt+Y in Firefox belegt ist.

### Geändert
- Seitenleiste: Ein Klick auf einen Ordner klappt auch seine Unterordner auf, nicht nur der Pfeil.

## [2.8.0] – 2026-11-26

### Neu
- Web-App: Neu laden (F5) sperrt den Tresor nicht mehr. Die Schlüssel liegen dafür verschlüsselt im Speicher des Tabs; der Schlüssel dazu existiert nur auf dem Server und gehört zur Sitzung. Ein neuer Tab, Schließen des Tabs, Sperren, Abmelden und Ablauf der Sperrzeit verlangen weiterhin das Masterpasswort.
- Browser-Erweiterung: System-Admins wechseln den Tenant über den Namen im Kopf des Popups.
- Browser-Erweiterung: Suchbegriff und zuletzt geöffneter Eintrag bleiben bis zum Browser-Neustart erhalten, auch über das Schließen des Popups und das Sperren hinweg. Gelöscht wird die Suche über das X im Suchfeld oder mit Esc.
- Systemeinstellungen: eigene Sperrzeit für die Browser-Erweiterung (Standard 60 Minuten, bis 480).

### Geändert
- Browser-Erweiterung: Jede Bedienung im Popup verlängert die automatische Sperre, nicht nur Öffnen und Kopieren. Solange sie entsperrt ist, hält sie ihre Anmeldung am Server aktiv, sodass nach dem Sperren nur das Masterpasswort nötig ist und keine neue Anmeldung.

### Sicherheit
- Browser-Erweiterung: Ordnerschlüssel werden wie in der Web-App nur mit gültigem Herkunftsnachweis verwendet.

## [2.7.0] – 2026-11-26

### Neu
- Ordnerschlüssel werden automatisch erneuert: direkt, wenn ein Manager jemandem Rechte entzieht oder einen Benutzer deaktiviert bzw. löscht, und sonst bei der nächsten Anmeldung eines Managers des Ordners. Ein Hinweis zeigt, welche Ordner erneuert wurden. Ordner mit nicht lesbaren Einträgen werden nie automatisch erneuert und bleiben zur Einzelentscheidung markiert.

### Geändert
- Rechte und Rollen klarer gegliedert: **Zugriffsstufen** (Betrachter, Leser, Bearbeiter, Manager) regeln den Zugriff auf Einträge je Ordner, Abteilung oder für alle Abteilungen; **Verwaltungsrollen** (Tenant-Administrator, Benutzerverwaltung, Auditor, eigene Rollen) regeln die Verwaltung und gelten tenantweit.
  - „Rollen & Rechte“ zeigt die Stufen als Übersicht, was jede Stufe darf, und darunter die Verwaltungsrollen.
  - Beim Benutzer sind Zugriff und Verwaltung getrennte Blöcke; „Gesamter Tenant“ heißt bei Zugriffsstufen jetzt „Alle Abteilungen“.
  - Unter „Abteilungen & Ordner“ wird die Stufe per Kachel mit Kurzbeschreibung gewählt.
- Eigene Rollen enthalten nur noch Verwaltungsrechte. Zugriff auf Einträge gibt es ausschließlich über die Zugriffsstufen.

### Hinweise zum Update
- Bestehende eigene Rollen mit Tresorrechten funktionieren unverändert weiter und sind unter „Rollen & Rechte“ als veraltet markiert. Neue Tresorrechte lassen sich ihnen nicht mehr hinzufügen. Empfehlung: den betroffenen Benutzern stattdessen eine Zugriffsstufe geben und die Rolle danach auf Verwaltungsrechte beschränken oder löschen.

## [2.6.1] – 2026-11-25

### Neu
- Struktur: „Alle empfohlenen erneuern“ erneuert die Schlüssel aller zur Erneuerung markierten Ordner, die man verwaltet, nacheinander mit Fortschrittsanzeige. Ordner mit nicht lesbaren Einträgen werden übersprungen und zur Einzelentscheidung aufgelistet.

### Behoben
- Niemand kann sich mehr selbst Rechte entziehen: Die eigene Rollenzuweisung lässt sich nicht löschen, und eine Rolle, die man selbst trägt, lässt sich weder kürzen noch löschen. Das übernimmt jemand anderes. Bisher konnte sich z. B. ein Manager die eigene Zuweisung entfernen; das gelang zwar, das Rechte-Fenster meldete danach aber fälschlich einen Berechtigungsfehler.

### Geändert
- README auf das Wesentliche gekürzt, mit Screenshots. Die ausführliche Betriebsanleitung (Installation, Aktualisieren, Backups, Rechtemodell, Browser-Erweiterung) steht jetzt in `docs/OPERATIONS.md` bzw. `docs/OPERATIONS.de.md`, Architektur und Entwicklung in `docs/DEVELOPMENT.md` bzw. `docs/DEVELOPMENT.de.md`. Das Installationspaket enthält die Betriebsanleitung.

## [2.6.0] – 2026-11-20

### Neu
- Betrieb hinter einem Proxy, der HTTPS annimmt (z. B. HAProxy auf pfSense): `TLS_MODE=internal` lässt Caddy ein Zertifikat seiner lokalen CA verwenden statt Let's Encrypt. Das funktioniert auch, wenn die Domain nur im internen DNS existiert. `TRUSTED_PROXIES` nennt Adresse oder Netz des Proxys, damit Bastion die echte Client-IP aus `X-Forwarded-For` erhält. `install.sh` fragt danach und zeigt am Ende die nötige Einstellung im Proxy (Backend per HTTPS, Port 443).
- Caddy liefert das Zertifikat der Domain auch an Clients ohne SNI aus (manche Proxys senden keines).

### Hinweise zum Update
- Wer Bastion schon hinter einem Proxy betreibt: in `.env` `TLS_MODE=internal` und `TRUSTED_PROXIES=…` ergänzen, im Proxy das Backend auf HTTPS (Port 443) stellen und `docker compose up -d` ausführen. Eigene Caddyfiles bleiben unverändert gültig.

## [2.5.1] – 2026-11-19

### Behoben
- Anmeldeseite: Auf breiten Bildschirmen (z. B. 2K) waren die Türme der Festung oben abgeschnitten. Die Silhouette ist jetzt breiter angelegt, zeigt auf breiten Bildschirmen mehr Mauer statt sie zu beschneiden, und jeder Turm hat volle Zinnen.

## [2.5.0] – 2026-11-19

### Geändert
- Bastion richtet sich ausdrücklich an Unternehmen **und** private Nutzer (Familie, Haushalt, Verein, nur für sich). Untertitel der Anmeldeseite und Einstieg der Hilfe entsprechend angepasst.
- README auf Englisch (`README.md`), die deutsche Fassung liegt in `README.de.md`.
- Lizenz: Bastion steht jetzt unter der GNU Affero General Public License v3.0 oder später (`LICENSE`, `AGPL-3.0-or-later`). Bisher gab es keine Lizenz.

## [2.4.1] – 2026-11-18

### Neu
- `ACME_EMAIL` in `.env` wirkt jetzt: Let's Encrypt erhält die Adresse als Kontakt (z. B. für Hinweise, falls ein Zertifikat nicht erneuert werden kann). Leer bleibt es wie bisher ohne Angabe. `install.sh` fragt bei einer echten Domain danach.

### Behoben
- Die Weiterleitung von HTTP auf HTTPS verlor einen abweichenden HTTPS-Port (z. B. `HTTPS_PORT=8443` leitete auf `https://host/` statt `https://host:8443/`). Ziel ist jetzt der Ursprung aus `PUBLIC_URL`.

### Hinweise zum Update
- Caddy bekommt dafür `PUBLIC_URL` aus `.env`; `compose.yml` aus diesem Release übernehmen. Wer ein eigenes Caddyfile nutzt, übernimmt bei Bedarf die geänderten Zeilen aus dem neuen (`import /tmp/caddy.d/*` in den globalen Optionen und `redir {$BASTION_ORIGIN:https://localhost}{uri} 308`); ohne sie funktioniert es wie bisher.

## [2.4.0] – 2026-11-18

### Neu
- **Hilfe & Einstieg** (unten in der Seitenleiste): Anleitungen zu allen Funktionen auf Deutsch und Englisch, gegliedert in Grundlagen, Verwaltung und System & Betrieb, mit Suche. Jeder sieht die Anleitungen, die zu seiner Rolle passen. Auf vielen Seiten führt ein „?“ neben der Überschrift direkt zur passenden Anleitung.
- **Erste Schritte:** Checkliste je Rolle (eigenes Konto, Organisation, Installation). Die Schritte haken sich anhand des tatsächlichen Zustands selbst ab, z. B. 2FA eingerichtet, Notfall-Backup freigegeben oder Datenbank-Backup aktuell. Der Fortschritt steht im Menü, die Liste lässt sich ausblenden.
- **Kurztour** beim ersten Login, passend zur Rolle; jederzeit unter *Hilfe & Einstieg* neu startbar.
- **Stand des Datenbank-Backups** für System-Admins unter *Systemeinstellungen*: letztes Backup, Fehler, Zeitplan, Anzahl. Der Dienst `backup` meldet seinen Stand dafür selbst in die Datenbank (ohne Schlüssel oder andere Geheimnisse).
- **Installation mit einem Befehl:** `install.sh` im Release lädt `compose.yml` und die Vorlage, erzeugt alle Geheimnisse und auf Wunsch den Backup-Schlüssel und startet Bastion (README, *Installation*). `compose.yml`, `env.example` und `SHA256SUMS` liegen zusätzlich einzeln im Release.

### Geändert
- Die Compose-Datei heißt jetzt `compose.yml` (bisher `docker-compose.yml`), die Entwicklungs-Ergänzung `compose.build.yml`. Sie braucht kein Caddyfile mehr daneben: Caddy nutzt das im Image enthaltene.
- **Neue Anmeldeseite „Horizont“:** Nachthimmel mit der Festung am Horizont über die ganze Breite statt geteiltem Bildschirm, darüber der Leitsatz „Ihre Schlüssel. Ihre Festung.“ und mittig das Formular. Gilt für Anmelden, Entsperren, Ersteinrichtung und Einladung; die Karte folgt dem Tag-/Nachtmodus.

### Hinweise zum Update
- Wer Bastion vor dem Update schon benutzt hat, bekommt die Kurztour nicht automatisch angezeigt.
- Die Statusanzeige des Datenbank-Backups braucht das Backup-Image dieser Version (`bastion-backup`). Mit einem älteren Image zeigt Bastion „Keine Meldung“.
- Bestehende Installationen: `compose.yml` aus dem neuen Release übernehmen und die alte `docker-compose.yml` löschen (liegen beide im Ordner, nimmt Docker Compose `compose.yml` und warnt). Die `.env` bleibt, Compose-Projektname und Volumes sind unverändert. Wer `COMPOSE_FILE` in `.env` gesetzt hat, passt die Dateinamen an.
- Wer ein eigenes Caddyfile verwendet (z. B. für eigene Zertifikate), legt es neben `compose.yml` und kommentiert dort die Zeile `./Caddyfile:/etc/caddy/Caddyfile:ro` ein.

### Abhängigkeiten
- i18next 27.1.5, react-i18next 18.0.2, lucide-react 1.73.0, aktuelles Node-Basis-Image für den Build von Web-Client und Browser-Erweiterung.

## [2.3.0] – 2026-11-17

### Neu
- **Papierkorb:** Gelöschte Einträge landen im Papierkorb (Seitenleiste unter *Tresor*) und lassen sich wiederherstellen oder endgültig löschen. Nach `TRASH_RETENTION_DAYS` (Standard 30 Tage) löscht der Server sie selbst. Rechte wie beim Löschen; alles im Audit-Log (`item.restored`, `item.purged`, `items.purged_expired`).
- Die Schlüsselerneuerung verschlüsselt auch Einträge im Papierkorb neu.

### Hinweise zum Update
- Die Browser-Erweiterung ist unverändert kompatibel: Gelöschte Einträge erscheinen dort nicht mehr.
- Ein Browser-Tab, der noch die alte Web-Oberfläche geladen hat, kann keine Schlüsselerneuerung durchführen, solange Einträge im Papierkorb liegen (Abbruch ohne Änderung). Seite neu laden.
- Neue optionale Einstellung `TRASH_RETENTION_DAYS` in `.env` (siehe `.env.example`).

## [2.2.0] – 2026-11-17

### Neu
- **Fertige, signierte Images** in der GitHub Container Registry: `ghcr.io/ccbusse/bastion`, `bastion-caddy` und `bastion-backup`, jeweils mit SBOM und Build-Herkunft, signiert mit cosign. Installieren und Aktualisieren ohne Bauen aus dem Quellcode.
- Installationspaket je Version (`bastion-X.Y.Z.tar.gz`: Compose-Datei, Caddyfile, `.env.example`, Doku) im GitHub-Release.
- Anleitung zum Aktualisieren und Zurückrollen (README).
- Release-Prozess: `scripts/release.sh`, Workflow *Release* (veröffentlicht nur Commits mit grüner CI).

### Hinweise zum Update
- `docker-compose.yml` lädt jetzt fertige Images statt sie zu bauen; die Version steht in `BASTION_VERSION` (Standard: die Version der Compose-Datei). Wer selbst baut, nutzt zusätzlich `docker-compose.build.yml` (siehe README, Entwicklung).

## [2.1.0] – 2026-11-17

### Neu
- **Automatisches, verschlüsseltes Datenbank-Backup** (Dienst `backup`): täglich, verschlüsselt mit age für öffentliche Schlüssel, Aufbewahrung nach Anzahl, Healthcheck. Wiederherstellung in eine neue Datenbank mit Tausch erst nach Erfolg. Automatischer Test von Backup und Wiederherstellung in der CI.
- Kritische Aktionen von System-Admins nur mit erneuter Passworteingabe; Sicherheitshinweise per Mail an andere System-Admins und Kontoinhaber (neues Gerät, Browser-Erweiterung).
- Beitritt von System-Admins zu einem Tenant nur mit Zustimmung eines Tenant-Admins.
- 2FA-Einrichtung nur mit Masterpasswort.
- Audit-Eintrag beim ersten Abruf der Einträge je Sitzung (`items.listed`).

### Sicherheit
- PostgreSQL 17.12: Das bisherige Image enthielt Schwachstellen mit Codeausführung.
- Login-Zähler in der Datenbank (bleibt über Neustarts erhalten).
- Schutz gegen DNS-Rebinding bei Exportzielen und SMTP.
- Schlüsselerneuerung bricht bei nicht lesbaren Einträgen ab und übernimmt sie nur nach ausdrücklicher Bestätigung.

### Abhängigkeiten
- .NET 10.0.15, MailKit 5.0.0, Caddy 2.11.9, OpenTelemetry 1.47.0, aktuelle Basis-Images.

### Hinweise zum Update
- Für das Backup `BACKUP_AGE_RECIPIENTS` in `.env` setzen (README, Datenbank-Backup). Ohne Schlüssel sichert der Dienst nichts und meldet sich als `unhealthy`.

## [2.0.0] – 2026-11-11

### Neu
- Server in C# (.NET 10) statt Node.js, Container auf Debian.
- Ordnerschlüssel mit Herkunftsnachweis (Signatur des Absenders).
- Schutz vor Überlastung (Obergrenzen für Speicher und Prozesse, Größenlimits).
- Organisationscode als Vertrauensanker, Schlüsselerneuerung nach Rechteentzug, externer Anker für die Audit-Kette, Protokollierung von Exporten.
- Notfall-Backup mit automatischem Export (WebDAV, SFTP, SMB, Ordner).

### Entfernt
- Exportziel Cloud-Speicher (S3).

### Hinweise zum Update
- Hauptversion: Datenformat der Ordnerschlüssel erweitert. Vor dem Update sichern.

## [1.0.0] – 2026-10-27

### Neu
- Erste stabile Version: Härtung von Schlüsselverteilung und Rechten, Browser-Erweiterung (Chrome Web Store) mit Suchbereich nach Abteilung und Ordner.

## [0.2.0] – 2026-10-23

### Neu
- Unterordner, Import mit Struktur, mehrere Tenants, neues Design.
