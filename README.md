<p align="center"><img src="branding/bastion-logo.svg" alt="Bastion" width="320"></p>

<p align="center"><b>Your keys. Your fortress.</b><br>A self-hosted, zero-knowledge password vault for teams, families and yourself.</p>

<p align="center"><a href="README.de.md">Deutsch</a> · <a href="docs/OPERATIONS.md">Operating guide</a> · <a href="docs/SECURITY.md">Security concept</a> · <a href="https://github.com/ccbusse/bastion/releases">Releases</a></p>

![Bastion vault](docs/screenshots/vault.png)

Every item is encrypted in your browser. The server never sees passwords or master passwords.

* **For businesses:** departments and folders, fine-grained roles, invitations with fingerprint check, audit log with hash chain, account recovery by admins.
* **For private use:** shared folders for the household, a personal vault for everyone, two-factor sign-in, browser extension.
* **Backups:** daily encrypted database backup, plus an emergency backup that opens offline without Bastion.
* **Easy to run:** one Docker Compose stack with automatic TLS. German and English UI.

| Departments & folders | Security report |
|---|---|
| ![Departments and folders](docs/screenshots/structure.png) | ![Security report](docs/screenshots/report.png) |

## Installation

You need a Linux server with Docker, Compose v2 and [cosign](docs/OPERATIONS.md#installing-cosign) (verifies the signatures).

```bash
B=https://github.com/ccbusse/bastion/releases/latest/download
curl -fsSLO "$B/install.sh" -O "$B/SHA256SUMS" -O "$B/SHA256SUMS.sigstore.json"
cosign verify-blob --bundle SHA256SUMS.sigstore.json SHA256SUMS \
  --certificate-identity-regexp '^https://github\.com/ccbusse/bastion/\.github/workflows/release\.yml@refs/(tags/v[0-9]+\.[0-9]+\.[0-9]+|heads/master)$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  && grep -E ' [ *]install.sh$' SHA256SUMS | sha256sum -c - && bash install.sh
```

The script downloads the current release, asks for your domain, generates all secrets and starts Bastion. Then open the setup address it shows and choose your master password.

Manual installation, image signatures, running behind a reverse proxy, updates and backups: see the **[operating guide](docs/OPERATIONS.md)**.

## Updating

Read the [changelog](CHANGELOG.md) first, then in the installation folder:

```bash
B=https://github.com/ccbusse/bastion/releases/latest/download
curl -fsSLO "$B/update.sh" -O "$B/SHA256SUMS" -O "$B/SHA256SUMS.sigstore.json"
cosign verify-blob --bundle SHA256SUMS.sigstore.json SHA256SUMS \
  --certificate-identity-regexp '^https://github\.com/ccbusse/bastion/\.github/workflows/release\.yml@refs/(tags/v[0-9]+\.[0-9]+\.[0-9]+|heads/master)$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  && grep -E ' [ *]update.sh$' SHA256SUMS | sha256sum -c - && bash update.sh
```

The script verifies the release files (checksums, and with [cosign](https://docs.sigstore.dev/cosign/system_config/installation/) installed also the signatures), creates a backup and starts the new version. The images are pinned by digest.

## More

* [Operating guide](docs/OPERATIONS.md): installation details, updates, database and emergency backup, permission model, browser extension
* [Development](docs/DEVELOPMENT.md): architecture, building from source, releases
* [Contributing](CONTRIBUTING.md)
* [Security concept](docs/SECURITY.md) (German). Report vulnerabilities privately via [Security → Report a vulnerability](https://github.com/ccbusse/bastion/security/advisories/new), not in public issues.

## License

[AGPL-3.0-or-later](LICENSE). If you offer a modified version to others over a network, you must make its source code available to them.
