#!/usr/bin/env bash
# Bastion aktualisieren: compose.yml dieses Releases laden und prüfen, Backup erstellen, neue Images laden und starten.
#
#   Vor dem Ausführen Prüfsummen und Signatur (cosign) prüfen – Anleitung siehe README / OPERATIONS.de.md.
#
# Vorher im Changelog die Abschnitte aller Versionen seit der installierten lesen, besonders "Hinweise zum Update".
# Die Images stehen per Digest in compose.yml; BASTION_VERSION in .env wird nicht mehr verwendet.
#
# Einstellungen über die Umgebung (alle optional):
#   BASTION_DIR          Ordner der Installation (Standard: aktueller Ordner)
#   BASTION_SKIP_BACKUP  ja: kein Backup vor dem Update (nicht empfohlen)
#   BASTION_ALLOW_UNSIGNED, BASTION_SKIP_VERIFY, BASTION_BASE_URL  wie bei install.sh
set -euo pipefail
umask 077

# Das Release setzt hier seine Version ein; ohne Ersetzung (Aufruf aus dem Repository) gilt das neueste Release.
RELEASE="__BASTION_RELEASE__"
REPO="https://github.com/ccbusse/bastion"
if [[ $RELEASE == v* ]]; then DEFAULT_BASE="$REPO/releases/download/$RELEASE"; else DEFAULT_BASE="$REPO/releases/latest/download"; fi
BASE_URL=${BASTION_BASE_URL:-$DEFAULT_BASE}
DIR=${BASTION_DIR:-.}

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
info() { printf '  %s\n' "$*"; }
fail() { printf '\n\033[31mFEHLER:\033[0m %s\n' "$*" >&2; exit 1; }

download() { # download URL ZIEL
  if command -v curl >/dev/null; then curl -fsSL "$1" -o "$2"
  elif command -v wget >/dev/null; then wget -qO "$2" "$1"
  else fail "curl oder wget wird benötigt."; fi
}

# ---------- Herkunft prüfen (gleich wie in install.sh) ----------
SIG_IDENTITY='^https://github\.com/ccbusse/bastion/\.github/workflows/release\.yml@refs/(tags/v[0-9]+\.[0-9]+\.[0-9]+|heads/master)$'
SIG_ISSUER=https://token.actions.githubusercontent.com
is_yes() { [[ $(printf %s "${1:-}" | tr "[:upper:]" "[:lower:]") =~ ^(j|ja|y|yes)$ ]]; }
verify_release() { # verify_release VERZEICHNIS DATEI… (die Dateien liegen unter ihrem Namen im Release im VERZEICHNIS)
  local dir=$1 f line ref
  shift
  if is_yes "${BASTION_SKIP_VERIFY:-}"; then
    info "WARNUNG: Prüfung der Herkunft ausgeschaltet (BASTION_SKIP_VERIFY). Nur für Tests mit eigener Quelle verwenden."
    return 0
  fi
  download "$BASE_URL/SHA256SUMS" "$dir/SHA256SUMS" || fail "SHA256SUMS fehlt in $BASE_URL; ohne Prüfsummen wird nichts installiert."
  for f in "$@"; do
    # Zeile "<Prüfsumme>  <Datei>" bzw. "<Prüfsumme> *<Datei>" (Binärmodus)
    line=$(awk -v f="$f" 'length($1) == 64 && ($2 == f || $2 == "*" f) { print; exit }' "$dir/SHA256SUMS")
    [ -n "$line" ] || fail "$f steht nicht in SHA256SUMS."
    if command -v sha256sum >/dev/null; then
      (cd "$dir" && printf '%s\n' "$line" | sha256sum -c --quiet -) >/dev/null 2>&1 \
        || fail "Prüfsumme von $f stimmt nicht: Die Datei wurde unterwegs verändert oder stammt nicht aus diesem Release."
    else
      (cd "$dir" && printf '%s\n' "$line" | shasum -a 256 -c --quiet -) >/dev/null 2>&1 \
        || fail "Prüfsumme von $f stimmt nicht: Die Datei wurde unterwegs verändert oder stammt nicht aus diesem Release."
    fi
  done
  info "Prüfsummen ok."
  if command -v cosign >/dev/null; then
    download "$BASE_URL/SHA256SUMS.sigstore.json" "$dir/SHA256SUMS.sigstore.json" || fail "Signatur der Prüfsummen (SHA256SUMS.sigstore.json) fehlt."
    cosign verify-blob --bundle "$dir/SHA256SUMS.sigstore.json" --certificate-identity-regexp "$SIG_IDENTITY" \
      --certificate-oidc-issuer "$SIG_ISSUER" "$dir/SHA256SUMS" >/dev/null 2>&1 \
      || fail "Signatur der Prüfsummen ungültig: Die Dateien stammen nicht vom Release-Workflow von Bastion."
    if [ -f "$dir/compose.yml" ]; then
      local verified=0
      while IFS= read -r ref; do
        [ -n "$ref" ] || continue
        cosign verify "$ref" --certificate-identity-regexp "$SIG_IDENTITY" --certificate-oidc-issuer "$SIG_ISSUER" >/dev/null 2>&1 \
          || fail "Signatur des Images $ref ungültig."
        verified=$((verified + 1))
      done < <(grep -oE 'ghcr\.io/[a-z0-9./-]+:[0-9A-Za-z._-]+@sha256:[0-9a-f]{64}' "$dir/compose.yml" | sort -u || true)
      [ "$verified" -gt 0 ] || fail "Keine per Digest festgelegten Bastion-Images in compose.yml gefunden."
    fi
    info "Signaturen von Prüfsummen und Images ok (cosign)."
  elif is_yes "${BASTION_ALLOW_UNSIGNED:-}"; then
    info "WARNUNG: cosign fehlt, Signaturen nicht geprüft (BASTION_ALLOW_UNSIGNED). Geprüft sind nur Prüfsummen und Digests;"
    info "         Prüfsummen und Dateien stammen dann aus derselben Quelle."
  else
    fail "cosign ist nicht installiert; ohne Signaturprüfung wird nichts installiert. Anleitung: https://github.com/ccbusse/bastion/blob/master/docs/OPERATIONS.de.md#cosign-installieren (bewusst ohne: BASTION_ALLOW_UNSIGNED=ja)."
  fi
}

image_of() { grep -oE 'ghcr\.io/[a-z0-9./-]+/bastion:[^@[:space:]]+(@sha256:[0-9a-f]{64})?|\$\{BASTION_REGISTRY[^ ]*/bastion:[^ ]*' "$1" | head -1; }

bold "Bastion – Aktualisieren"

# ---------- Voraussetzungen ----------
cd "$DIR"
[ -f .env ] && [ -f compose.yml ] || fail "Hier ($(pwd)) liegt keine Bastion-Installation (.env und compose.yml fehlen). Im Ordner der Installation ausführen oder BASTION_DIR setzen."
command -v docker >/dev/null || fail "Docker ist nicht installiert."
docker compose version >/dev/null 2>&1 || fail "Docker Compose v2 fehlt (Befehl \"docker compose\")."
docker info >/dev/null 2>&1 || fail "Docker läuft nicht oder dieser Benutzer darf es nicht verwenden (ggf. mit sudo ausführen)."

# ---------- Neue Dateien laden und prüfen ----------
info "Lade compose.yml und env.example aus $BASE_URL …"
DL=$(mktemp -d)
trap 'rm -rf "$DL"' EXIT
download "$BASE_URL/compose.yml" "$DL/compose.yml"
download "$BASE_URL/env.example" "$DL/env.example"
verify_release "$DL" compose.yml env.example
grep -q '^services:' "$DL/compose.yml" || fail "compose.yml ist keine Compose-Datei. Quelle prüfen: $BASE_URL"
info "Bisher: $(image_of compose.yml)"
info "Neu:    $(image_of "$DL/compose.yml")"

# ---------- Backup ----------
if is_yes "${BASTION_SKIP_BACKUP:-}"; then
  info "WARNUNG: Kein Backup vor dem Update (BASTION_SKIP_BACKUP)."
elif grep -qE '^BACKUP_AGE_RECIPIENTS=["'\'']?age1' .env && docker compose ps --status running --services 2>/dev/null | grep -qx backup; then
  info "Erstelle ein Backup …"
  docker compose exec -T backup bastion-backup now || fail "Backup fehlgeschlagen; Update abgebrochen (ohne Backup: BASTION_SKIP_BACKUP=ja)."
else
  info "WARNUNG: Datenbank-Backup ist nicht eingerichtet oder läuft nicht; Update ohne Backup."
  info "         Einrichten: https://github.com/ccbusse/bastion/blob/master/docs/OPERATIONS.de.md#datenbank-backup"
fi

# ---------- Übernehmen ----------
BACKUP_FILE="compose.yml.bak-$(date +%Y%m%d-%H%M%S)"
cp compose.yml "$BACKUP_FILE"
# Eigenes Caddyfile (eingebunden in der bisherigen compose.yml) auch in der neuen einbinden
if grep -qE '^\s*-\s*\./Caddyfile:/etc/caddy/Caddyfile:ro' compose.yml; then
  sed -i -E 's#^(\s*)\#\s*(-\s*\./Caddyfile:/etc/caddy/Caddyfile:ro)#\1\2#' "$DL/compose.yml"
  info "Eigenes Caddyfile bleibt eingebunden."
fi
mv "$DL/compose.yml" compose.yml
mv "$DL/env.example" .env.example
info "Bisherige compose.yml gesichert als $BACKUP_FILE (eigene Änderungen daran ggf. nachziehen)."

# Neue Einstellungen der Vorlage, die in .env noch fehlen (nur Hinweis; Standardwerte gelten)
missing=$(comm -23 <(grep -oE '^[A-Z][A-Z0-9_]*=' .env.example | sort -u) <(grep -oE '^[A-Z][A-Z0-9_]*=' .env | sort -u) | tr -d '=' | tr '\n' ' ')
[ -z "${missing// /}" ] || info "Neu in .env.example (in .env optional): $missing"

info "Lade die neuen Images und starte neu …"
docker compose pull
docker compose up -d
state=
for _ in $(seq 1 60); do
  cid=$(docker compose ps -q bastion 2>/dev/null || true)
  state=$( [ -n "$cid" ] && docker inspect -f '{{.State.Health.Status}}' "$cid" 2>/dev/null || true)
  [ "$state" = healthy ] && break
  sleep 3
done
[ "${state:-}" = healthy ] || fail "Bastion meldet sich nicht als bereit. Protokoll: docker compose logs bastion. Zurück zur alten Version: cp $BACKUP_FILE compose.yml && docker compose up -d"
echo
bold "Bastion ist aktualisiert."
docker compose ps
