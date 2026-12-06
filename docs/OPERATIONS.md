# Operating Bastion

Installation, updates, backups and the permission model in detail. For a quick overview see the [README](../README.md). [Deutsche Fassung](OPERATIONS.de.md)

## Contents

* [Installation](#installation)
* [Updating](#updating)
* [First steps after setup](#first-steps-after-setup)
* [Database backup](#database-backup)
* [Emergency backup](#emergency-backup)
* [Permission model](#permission-model)
* [Browser extension](#browser-extension)

## Installation

Requirements: Docker with Compose v2 on a Linux server (x86-64).

### Quick start

Requires [cosign](#installing-cosign). Download the script with the checksums, verify their signature, then run it:

```bash
B=https://github.com/ccbusse/bastion/releases/latest/download
curl -fsSLO "$B/install.sh" -O "$B/SHA256SUMS" -O "$B/SHA256SUMS.sigstore.json"
cosign verify-blob --bundle SHA256SUMS.sigstore.json SHA256SUMS \
  --certificate-identity-regexp '^https://github\.com/ccbusse/bastion/\.github/workflows/release\.yml@refs/(tags/v[0-9]+\.[0-9]+\.[0-9]+|heads/master)$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  && grep -E ' [ *]install.sh$' SHA256SUMS | sha256sum -c - && bash install.sh
```

The script creates a `bastion/` folder and downloads `compose.yml` and `.env.example` of the current release. It asks for your domain and ports (and an optional email for Let's Encrypt), generates all secrets in `.env` and, if you like, the key for the [database backup](#database-backup). Then it starts Bastion and shows the setup address with the initial password.

* A specific version instead of the latest: `…/releases/download/v2.4.1/install.sh`
* Without questions, e.g. for automation: `BASTION_DOMAIN=vault.example.com BASTION_BACKUP_KEY=yes bash install.sh` (all settings are listed at the top of the script)

Shorter, but without verifying the script itself (it trusts the connection to GitHub; it still verifies the downloaded files and images): `curl -fsSL https://github.com/ccbusse/bastion/releases/latest/download/install.sh | bash`.

### Installing cosign

`install.sh` and `update.sh` require [cosign](https://docs.sigstore.dev/) to verify the signatures. Once on the server (Debian/Ubuntu, x86-64; on ARM use `arm64` instead of `amd64`):

```bash
V=v3.1.6   # current version: https://github.com/sigstore/cosign/releases
curl -fsSLO "https://github.com/sigstore/cosign/releases/download/$V/cosign-linux-amd64"
curl -fsSLO "https://github.com/sigstore/cosign/releases/download/$V/cosign_checksums.txt"
grep ' cosign-linux-amd64$' cosign_checksums.txt | sha256sum -c - \
  && sudo install -m 0755 cosign-linux-amd64 /usr/local/bin/cosign \
  && rm cosign-linux-amd64 cosign_checksums.txt
cosign version
```

Alternatively install the package `cosign_<version>_amd64.deb` from the same release with `sudo apt install ./cosign_*.deb`. To install without cosign on purpose, set `BASTION_ALLOW_UNSIGNED=yes`; the scripts then only check checksums and digests that come from the same source as the files.

### Manual installation

Two files from the [GitHub release](https://github.com/ccbusse/bastion/releases) are all you need: `compose.yml` and the template `env.example`. The package `bastion-X.Y.Z.tar.gz` contains both (the template as `.env.example`) plus Caddyfile, license and docs. The images (`ghcr.io/ccbusse/bastion`, `bastion-caddy`, `bastion-backup`) are pulled ready-built.

```bash
mkdir bastion && cd bastion
curl -fsSLO https://github.com/ccbusse/bastion/releases/latest/download/compose.yml
curl -fsSL https://github.com/ccbusse/bastion/releases/latest/download/env.example -o .env
```

Then set at least `APP_SECRET`, `POSTGRES_PASSWORD`, `APP_DB_PASSWORD`, `PUBLIC_URL` and `BASTION_DOMAIN` in `.env`. Bastion refuses placeholders containing `CHANGE_ME`. Generate secrets with:

```bash
openssl rand -base64 48
```

Use hex only for the database passwords, as they are part of the connection URL:

```bash
openssl rand -hex 32
```

`POSTGRES_PASSWORD` belongs to the owner account that only the one-off `migrate` service uses for migrations. The running application uses the restricted account `bastion_app` with `APP_DB_PASSWORD` (data access only, audit log append-only).

Start:

```bash
docker compose up -d
```

Read the initial password of the first admin from the log:

```bash
docker compose logs bastion
```

Then open `PUBLIC_URL/setup`, sign in as `admin` with the initial password and choose your own master password.

### Verify the origin

`install.sh` and `update.sh` verify what they download:

* A release's `compose.yml` pins all images **by digest** (`…/bastion:2.13.0@sha256:…`). Docker then starts exactly the image the release workflow built, scanned and signed, even if someone later moves the version tag in the registry.
* `compose.yml` and `env.example` must match the release's checksum list `SHA256SUMS`; otherwise the scripts abort.
* With [cosign](#installing-cosign) they verify the signature of `SHA256SUMS` (`SHA256SUMS.sigstore.json`) and of every image: both must come from this repository's release workflow. Without cosign the scripts abort (on purpose: `BASTION_ALLOW_UNSIGNED=yes`).
* The quick start verifies the script itself before running it (see above); a script piped via `curl … | bash` runs before it can be verified.

Manually, e.g. for a custom setup (version and digests are listed in the release under *Images*):

```bash
for ref in $(grep -oE 'ghcr\.io/[a-z0-9./-]+:[0-9.]+@sha256:[0-9a-f]{64}' compose.yml | sort -u); do
  cosign verify "$ref" \
    --certificate-identity-regexp '^https://github\.com/ccbusse/bastion/\.github/workflows/release\.yml@refs/(tags/v[0-9]+\.[0-9]+\.[0-9]+|heads/master)$' \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com > /dev/null && echo "$ref: signature ok"
done
```

### Trying it locally

* With `BASTION_DOMAIN=localhost`, Caddy creates a self-signed certificate. Accept the browser warning once.
* Other ports (e.g. `HTTPS_PORT=8443`) must also appear in `PUBLIC_URL`: `PUBLIC_URL=https://localhost:8443`.

### Production

* `BASTION_DOMAIN=vault.example.com` and `PUBLIC_URL=https://vault.example.com`. With public DNS and open ports 80/443, Caddy obtains a Let's Encrypt certificate automatically. Optionally set `ACME_EMAIL=admin@example.com`: Let's Encrypt contacts you there if a certificate cannot be renewed.
* Requests over HTTP are redirected to `PUBLIC_URL` (including a non-standard HTTPS port).
* Behind a proxy that accepts HTTPS (e.g. HAProxy on pfSense, Nginx Proxy Manager), or with a domain that only exists in internal DNS: set `TLS_MODE=internal` (Caddy uses a certificate from its local CA instead of Let's Encrypt) and `TRUSTED_PROXIES` to the proxy's IP address (e.g. `10.8.10.1`) so Bastion sees the real client IP. `install.sh` asks for this. Do not use `private_ranges` or a whole network if you can avoid it: any host in it could claim an arbitrary client IP (bypassing lockouts, wrong IP in the audit log). Also make sure via firewall that port 443 of the server is only reachable from the proxy. The proxy must talk to Bastion over **HTTPS** on port 443 (pfSense: backend *Encrypt(SSL)* = yes, *SSL checks* = no); plain HTTP to port 443 ends in a redirect loop.
* Your own certificates: put your own `Caddyfile` next to `compose.yml` (template in the release package), add `tls /path/cert.pem /path/key.pem`, mount the files and uncomment the line `./Caddyfile:/etc/caddy/Caddyfile:ro` in `compose.yml`.
* Configure an SMTP server under *System settings → Email (SMTP)* and send a test mail. Without SMTP, Bastion shows invitation links for you to pass on manually.
* Backups: set up the automatic [database backup](#database-backup) **and** keep a copy of `.env` (above all `APP_SECRET`) somewhere else. Without `APP_SECRET`, TOTP secrets and the SMTP password can no longer be read. Vault contents do not depend on it.
* Use disk encryption on the host: names of tenants, departments and folders as well as email addresses are stored unencrypted in the database.

## Updating

Bastion follows [Semantic Versioning](https://semver.org/): patch versions (2.4.**x**) fix bugs, minor versions (2.**x**.0) add features, major versions (**x**.0.0) may require manual steps. New versions and their changes are listed in the [releases](https://github.com/ccbusse/bastion/releases) and in `CHANGELOG.md` (German). Watch the releases on GitHub (*Watch → Custom → Releases*) to hear about security updates.

1. Read the changelog sections of **all** versions since the installed one, especially *Hinweise zum Update* (update notes).
2. Create a backup first:

   ```bash
   docker compose exec backup bastion-backup now
   ```

3. Run the new release's `update.sh` in the installation folder:

   ```bash
   B=https://github.com/ccbusse/bastion/releases/latest/download
   curl -fsSLO "$B/update.sh" -O "$B/SHA256SUMS" -O "$B/SHA256SUMS.sigstore.json"
   cosign verify-blob --bundle SHA256SUMS.sigstore.json SHA256SUMS \
     --certificate-identity-regexp '^https://github\.com/ccbusse/bastion/\.github/workflows/release\.yml@refs/(tags/v[0-9]+\.[0-9]+\.[0-9]+|heads/master)$' \
     --certificate-oidc-issuer https://token.actions.githubusercontent.com \
     && grep -E ' [ *]update.sh$' SHA256SUMS | sha256sum -c - && bash update.sh
   ```

   The script downloads and verifies the release's `compose.yml` and `env.example` (see [Verify the origin](#verify-the-origin)), creates a database backup, keeps the previous `compose.yml` as `compose.yml.bak-<timestamp>`, keeps a custom Caddyfile mounted and starts the new images. Your `.env` stays; new settings in `.env.example` are listed. For a specific version instead of the latest: `…/releases/download/v2.13.0/update.sh`.

   The images are pinned by digest in `compose.yml`; `BASTION_VERSION` in `.env` is no longer used as of 2.13.0. If you updated that way so far, switch once using `update.sh`. Re-apply your own changes to `compose.yml` (other than the Caddyfile) from the saved copy.

   The `migrate` service updates the database automatically at startup.
4. Check: `docker compose ps` (all services `healthy`) and the version at the bottom of the sidebar.

**Rolling back:** database migrations only run forward. An older version does not reliably start on a database that a newer version has changed. Always roll back together: put the saved `compose.yml.bak-<timestamp>` back as `compose.yml` (installations before 2.13.0: set `BASTION_VERSION` to the old version), `docker compose pull`, then restore the backup from step 2 (see [database backup](#database-backup), *Restoring*). Changes since the update are lost.

The browser extension updates itself through the Chrome Web Store or Firefox Add-ons, independently of the server. Older and newer extensions work with every server of the same major version.

## First steps after setup

1. **System admin:** *System → Tenants → New tenant*, inviting the first tenant admin (for private use: yourself or a family member).
2. **Tenant admin:** accepts the invitation. The system admin confirms them under *Tenants → Admins* by comparing fingerprints.
3. **Tenant admin** signs in. The tenant keys (recovery and signing) are generated automatically.
4. **Tenant admin:** creates *Departments & folders* and invites users with a role and scope.
5. **New users** accept the invitation and see two fingerprints: their own key's and the organization keys'. A tenant admin compares both, confirms and thereby endorses the key. Only then are folder keys distributed automatically.
6. **System admins** who join a tenant receive keys only after a tenant admin explicitly endorses them under *Users → Endorsement pending*.

Inside Bastion, *Help & getting started* (bottom of the sidebar) walks you through these steps: a checklist per role that ticks itself off based on the actual state, a short tour and guides for every feature.

## Database backup

The `backup` service backs up the complete database daily (default 02:30) and at startup if the last backup is older than 24 hours. Every backup is encrypted with [age](https://age-encryption.org) for one or more **public** keys. The server therefore cannot read its own backups; the private key is only needed to restore and does not belong on the server. The newest `BACKUP_KEEP` backups are kept (default 14). If backups fail, older ones are not deleted.

The database backup protects operations: broken server, lost volume, operating errors. It contains everything, but is only partly usable without `APP_SECRET` (in `.env`). The [emergency backup](#emergency-backup) is something else: it makes approved vaults readable without Bastion.

**Setup**

1. Create a key pair:

   ```bash
   docker compose run --rm -T backup keygen > bastion-backup-key.txt
   ```

   The command prints the line `BACKUP_AGE_RECIPIENTS=age1…`; it goes into `.env`. The file `bastion-backup-key.txt` contains the private key: keep two copies offline in separate places (e.g. printed in a safe and on a USB stick) and delete it from the server. For several people in charge, create one key pair each and enter all public keys separated by spaces; each of them can restore.
2. Choose a target on **another disk** in `.env`, e.g. a mounted NAS share. The default is the Docker volume `db-backup` on the same host, which protects against operating errors but not against a server failure.

   ```bash
   sudo chown 1000:1000 /mnt/nas/bastion-db-backup
   ```

   ```ini
   BACKUP_PATH=/mnt/nas/bastion-db-backup
   ```

3. `docker compose up -d`. Check:

   ```bash
   docker compose ps backup        # "healthy": last backup younger than 26 hours
   docker compose logs backup
   docker compose run --rm backup list
   ```

   Without `BACKUP_AGE_RECIPIENTS` the service backs up nothing and reports `unhealthy`. An immediate backup: `docker compose exec backup bastion-backup now`.

   System admins also see the status in Bastion under *System settings* (last backup, errors, schedule). The service reports it to the database itself (table `system_settings`, key `backup.database`); the report contains no keys.

**Restoring**

Restoring loads the backup into a new database and swaps only afterwards. The previous database is kept as `bastion_before_restore_<timestamp>`; if anything fails (wrong key, damaged file), everything stays as it was. The backup must come from the same or an older Bastion version; `migrate` applies missing migrations at startup.

```bash
docker compose stop bastion backup
docker compose run --rm -T backup restore bastion-20261117T013000Z.dump.age < bastion-backup-key.txt
docker compose up -d
```

On a new server: set up Bastion with the saved `.env` (same `APP_SECRET`), copy the backup file into the backup directory, then proceed as above. Once everything is fine, delete the old database (the command is shown in the output of the restore).

CI runs the complete cycle on every commit (backup, total loss, restore, sign-in): `tests/backup/run.sh`.

## Emergency backup

An encrypted offline copy of all approved vaults for the worst case (details: [docs/SECURITY.md](SECURITY.md), section 4a, German).

1. *System → Emergency backup*: set up the emergency key. Print the key sheet twice and keep it separate from the passphrase.
2. *Settings → Emergency backup*: a tenant admin of each tenant compares the fingerprint and approves.
3. Download backups manually or choose a target under *Automatic export → Add target*: **Windows share / NAS** (e.g. `\\NAS\Backup`), **Nextcloud** or **Hetzner Storage Box**, as well as SFTP, WebDAV or a folder on the server. Address, user, password and folder are enough; Bastion tests the connection when saving. Exports run after every change (after a quiet period) and daily; older versions are deleted after the configured number.
4. In an emergency, open `bastion-notfall-werkzeug.html` (included with every automatic export) offline in a browser, choose the backup file, enter the code from the key sheet and the passphrase.

Only the target *folder on the Bastion server* needs a Docker setting: Bastion writes to `/backup` inside the container. The default is the Docker volume `emergency-backup`; mount your own directory (e.g. a NAS share) with `EMERGENCY_BACKUP_PATH` in `.env`. It must be writable for UID 1000:

```bash
sudo chown 1000:1000 /mnt/nas/bastion-backup
```

## Permission model

* **Vault permissions** (tenant, department or folder level, inherited downwards):
  `vault.view` (overview only; secrets and their key are **not** transferred) ⊂ `vault.reveal` ⊂ `vault.edit` ⊂ `vault.manage`
* **Administrative permissions** (tenant level only): `tenant.admin`, `tenant.users.invite|confirm|manage`, `tenant.structure.manage`, `tenant.roles.manage`, `tenant.audit.read`, `tenant.settings.manage`
* **Folders without inheritance** (e.g. "Salaries"): only directly authorized users and tenant admins have access.
* **No privilege escalation:** nobody can grant permissions they do not have. Managers can delegate their folders or departments.
* Built-in roles: tenant administrator, manager, editor, reader, viewer, user management, auditor. Custom roles can be defined freely.

## Browser extension

`extension/` contains the extension for Chromium browsers (Chrome, Edge, Brave, Opera) and Firefox (140+), both Manifest V3. It is published in the Chrome Web Store (unlisted): <https://chromewebstore.google.com/detail/bastion/fkdcleihlodonenjchpdcjmgfnpadono> and on Firefox Add-ons: <https://addons.mozilla.org/firefox/addon/bastion-vault/>. In Bastion, *Tools → Browser extension* links to the respective store and explains the setup. In Firefox the extension does not lock when the computer locks (Firefox does not report it), only after inactivity and on browser restart.

Security principles:

* **Zero-knowledge:** the same crypto modules as the web client (`web/src/lib/crypto`); master password and keys never leave the device.
* **Separate session type:** the extension signs in with a bearer token (no cookies). Such sessions may only call explicitly allowed endpoints (`[AllowExtension]`); the server rejects everything else with `EXTENSION_NOT_ALLOWED`. Allowed are signing in, reading items, structure and keys, and exactly two writing calls: logging copy and autofill events in the audit log and, for system admins only, switching the tenant, which applies to the extension's own session only. The extension cannot change items, folders or permissions. They appear under *My account → Active sessions* and can be revoked there.
* **Minimal permissions:** host access only to the configured vault address, no persistent content script. Logins are filled only on click or with `Ctrl+Shift+L` (via `activeTab`), only in the top frame, only for exactly the same origin as in the item (scheme, host and port; no subdomains, `www.` counts as a separate address) and only over HTTPS. The origin is checked again inside the page right before filling.
* **Storage:** token and decrypted keys live only in `chrome.storage.session` (memory, blocked for content scripts). Locks after inactivity (time from the system settings), when the computer locks and when the browser restarts. Copied values are cleared from the clipboard after 30 seconds.

Build locally:

```bash
cd extension && npm install && npm run build
```

Then load `extension/dist` in `chrome://extensions` with "Load unpacked" (developer mode).

Firefox (140+): `npm run build:firefox` creates the package for addons.mozilla.org and the source archive for Mozilla's review (build instructions: `extension/BUILD-FIREFOX.md`). For testing, load `extension/dist/manifest.json` via `about:debugging` → "Load Temporary Add-on".

