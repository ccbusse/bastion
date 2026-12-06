#!/usr/bin/env bash
# Bastion installieren: Compose-Datei und Vorlage laden, Geheimnisse erzeugen, optional den Backup-Schlüssel anlegen, starten.
#
#   Vor dem Ausführen Prüfsummen und Signatur (cosign) prüfen – Anleitung siehe README / OPERATIONS.de.md.
#
# Fragt nach Domain und Ports (ohne Terminal: Standardwerte). Ohne Rückfragen, z. B. für Automatisierung:
#   BASTION_DOMAIN=vault.firma.de BASTION_BACKUP_KEY=ja bash install.sh
#
# Einstellungen über die Umgebung (alle optional):
#   BASTION_DIR          Zielordner (Standard: ./bastion)
#   BASTION_DOMAIN       Domain, z. B. vault.firma.de (Standard: localhost)
#   HTTP_PORT, HTTPS_PORT  Ports des Reverse-Proxys (Standard: 80, 443)
#   ACME_EMAIL           Kontaktadresse für Let's Encrypt (nur bei echter Domain gefragt; leer = ohne)
#   BASTION_PROXY        ja|nein: Davor steht ein Proxy, der HTTPS annimmt, z. B. HAProxy auf pfSense (Standard: nein)
#   TRUSTED_PROXIES      IP-Adresse(n) dieses Proxys (Pflicht, wenn BASTION_PROXY=ja; private_ranges wird abgelehnt)
#   BASTION_BACKUP_KEY   ja|nein: Schlüssel für das Datenbank-Backup jetzt erzeugen (Standard: ja)
#   BASTION_BASE_URL     Quelle für compose.yml und .env.example (Standard: dieses Release auf GitHub)
#   BASTION_ALLOW_UNSIGNED  ja: ohne cosign fortfahren (nur Prüfsummen und per Digest festgelegte Images; nicht empfohlen)
#   BASTION_SKIP_VERIFY  ja: Prüfung der Herkunft ausschalten (nur für Tests mit eigener BASTION_BASE_URL)
# Die Version der Images steht per Digest in compose.yml dieses Releases; für eine andere Version deren install.sh verwenden.
set -euo pipefail
umask 077

# Das Release setzt hier seine Version ein; ohne Ersetzung (Aufruf aus dem Repository) gilt das neueste Release.
RELEASE="__BASTION_RELEASE__"
REPO="https://github.com/ccbusse/bastion"
if [[ $RELEASE == v* ]]; then DEFAULT_BASE="$REPO/releases/download/$RELEASE"; else DEFAULT_BASE="$REPO/releases/latest/download"; fi
BASE_URL=${BASTION_BASE_URL:-$DEFAULT_BASE}
DIR=${BASTION_DIR:-./bastion}

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
info() { printf '  %s\n' "$*"; }
fail() { printf '\n\033[31mFEHLER:\033[0m %s\n' "$*" >&2; exit 1; }

# Rückfragen auch bei "curl … | bash": vom Terminal lesen, nicht von der Standardeingabe (dort steht das Skript)
TTY=
if { : </dev/tty; } 2>/dev/null; then TTY=/dev/tty; fi
ask() { # ask VARIABLE "Frage" Standardwert
  local answer
  if [ -n "${!1:-}" ]; then return 0; fi
  if [ -n "$TTY" ]; then
    read -r -p "  $2 [$3]: " answer <"$TTY" || answer=
    printf -v "$1" '%s' "${answer:-$3}"
  else
    printf -v "$1" '%s' "$3"
  fi
}

rand_b64() { if command -v openssl >/dev/null; then openssl rand -base64 "$1" | tr -d '\n'; else head -c "$1" /dev/urandom | base64 | tr -d '\n'; fi; }
rand_hex() { if command -v openssl >/dev/null; then openssl rand -hex "$1"; else od -An -tx1 -N"$1" /dev/urandom | tr -d ' \n'; fi; }

# Wert in .env setzen (vorhandene Zeile ersetzen, sonst anhängen); Übergabe über ENVIRON vermeidet Backslash-Interpretation
set_env() {
  local key=$1 value=$2 tmp
  tmp=$(mktemp .env.XXXXXX)
  if ! K="$key" V="$value" awk 'BEGIN { k = ENVIRON["K"]; v = ENVIRON["V"]; done = 0 } index($0, k "=") == 1 { print k "=" v; done = 1; next } { print } END { if (!done) print k "=" v }' .env >"$tmp"; then
    rm -f "$tmp"
    fail "Konnte $key nicht in .env schreiben."
  fi
  mv "$tmp" .env
}

download() { # download URL ZIEL
  if command -v curl >/dev/null; then curl -fsSL "$1" -o "$2"
  elif command -v wget >/dev/null; then wget -qO "$2" "$1"
  else fail "curl oder wget wird benötigt."; fi
}

# ---------- Herkunft prüfen ----------
# Jede geladene Datei muss zur Prüfsummenliste SHA256SUMS des Releases passen, und diese Liste sowie alle Images müssen
# vom Release-Workflow dieses Repositorys signiert sein (cosign, Pflicht). Die Images sind in
# compose.yml ohnehin per Digest festgelegt: Ein nachträglich ausgetauschtes Image würde nicht gestartet.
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

bold "Bastion – Installation"

# ---------- Voraussetzungen ----------
command -v docker >/dev/null || fail "Docker ist nicht installiert (https://docs.docker.com/engine/install/)."
docker compose version >/dev/null 2>&1 || fail "Docker Compose v2 fehlt (Befehl \"docker compose\")."
docker info >/dev/null 2>&1 || fail "Docker läuft nicht oder dieser Benutzer darf es nicht verwenden (ggf. mit sudo ausführen)."

mkdir -p "$DIR"
cd "$DIR"
[ -e .env ] && fail "In $(pwd) ist Bastion bereits eingerichtet (.env vorhanden). Aktualisieren: siehe https://github.com/ccbusse/bastion/blob/master/docs/OPERATIONS.de.md#aktualisieren."

# ---------- Dateien ----------
info "Lade compose.yml und .env.example aus $BASE_URL …"
DL=$(mktemp -d)
trap 'rm -rf "$DL"' EXIT
download "$BASE_URL/compose.yml" "$DL/compose.yml"
download "$BASE_URL/env.example" "$DL/env.example"
verify_release "$DL" compose.yml env.example
grep -q '^services:' "$DL/compose.yml" || fail "compose.yml ist keine Compose-Datei. Quelle prüfen: $BASE_URL"
mv "$DL/compose.yml" compose.yml
mv "$DL/env.example" .env.example

# ---------- Fragen ----------
echo
bold "Einstellungen"
ask BASTION_DOMAIN "Domain (z. B. vault.firma.de; localhost zum Ausprobieren)" localhost
[[ $BASTION_DOMAIN =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$ ]] || fail "Ungültige Domain: $BASTION_DOMAIN"
ask HTTPS_PORT "HTTPS-Port" 443
ask HTTP_PORT "HTTP-Port (Weiterleitung und Let's Encrypt)" 80
[[ $HTTPS_PORT =~ ^[0-9]+$ && $HTTP_PORT =~ ^[0-9]+$ ]] && [ "$HTTPS_PORT" -ge 1 ] && [ "$HTTPS_PORT" -le 65535 ] && [ "$HTTP_PORT" -ge 1 ] && [ "$HTTP_PORT" -le 65535 ] \
  || fail "Ports müssen Zahlen zwischen 1 und 65535 sein."
ask BASTION_PROXY "Steht ein Proxy davor, der HTTPS annimmt (z. B. HAProxy auf pfSense)? (ja/nein)" nein
PROXY=
if [[ $(printf %s "$BASTION_PROXY" | tr "[:upper:]" "[:lower:]") =~ ^(j|ja|y|yes)$ ]]; then
  PROXY=1
  # Bewusst ohne Vorbelegung: Nur der Proxy selbst darf die Client-IP (X-Forwarded-For) vorgeben. Wer anderen Adressen
  # vertraut, lässt jeden Rechner dort eine beliebige IP behaupten (Sperren nach Fehlversuchen umgehen, falsche IP im Audit-Log).
  ask TRUSTED_PROXIES "IP-Adresse des Proxys (z. B. 10.8.10.1; bei mehreren durch Leerzeichen getrennt)" ""
  TRUSTED_PROXIES=${TRUSTED_PROXIES//,/ }
  [ -n "${TRUSTED_PROXIES// /}" ] || fail "Keine Adresse des Proxys angegeben (TRUSTED_PROXIES)."
  for p in $TRUSTED_PROXIES; do
    [ "$p" != private_ranges ] || fail "private_ranges würde allen privaten Netzen vertrauen. Bitte die konkrete IP-Adresse des Proxys angeben (bei pfSense die Adresse der Schnittstelle zum Server, nicht die CARP-VIP)."
    [[ $p =~ ^[0-9A-Fa-f.:]+(/[0-9]{1,3})?$ && $p =~ [.:] ]] || fail "Keine IP-Adresse bzw. kein Netz: $p"
    if [[ $p == */* ]]; then
      prefix=${p##*/}
      if { [[ $p == *:* ]] && [ "$prefix" -lt 64 ]; } || { [[ $p != *:* ]] && [ "$prefix" -lt 24 ]; }; then
        info "Achtung: $p ist ein großes Netz. Jeder Rechner darin kann eine beliebige Client-IP vorgeben; besser nur die Adresse des Proxys."
      fi
    fi
  done
fi
ACME_EMAIL=${ACME_EMAIL:-}
if [ "$BASTION_DOMAIN" != "localhost" ] && [ -z "$PROXY" ]; then
  ask ACME_EMAIL "E-Mail für Let's Encrypt (optional, Enter = ohne)" ""
  [ -z "$ACME_EMAIL" ] || [[ $ACME_EMAIL =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || fail "Ungültige E-Mail-Adresse: $ACME_EMAIL"
fi
ask BASTION_BACKUP_KEY "Schlüssel für das tägliche Datenbank-Backup jetzt erzeugen? (ja/nein)" ja

PUBLIC_URL="https://$BASTION_DOMAIN"
[ "$HTTPS_PORT" = "443" ] || PUBLIC_URL="$PUBLIC_URL:$HTTPS_PORT"
INITIAL="Init-$(rand_hex 12)"

# ---------- .env ----------
cp .env.example .env
chmod 600 .env
set_env PUBLIC_URL "$PUBLIC_URL"
set_env BASTION_DOMAIN "$BASTION_DOMAIN"
set_env HTTP_PORT "$HTTP_PORT"
set_env HTTPS_PORT "$HTTPS_PORT"
[ -z "$ACME_EMAIL" ] || set_env ACME_EMAIL "$ACME_EMAIL"
if [ -n "$PROXY" ]; then
  set_env TLS_MODE internal
  set_env TRUSTED_PROXIES "$TRUSTED_PROXIES"
fi
set_env APP_SECRET "$(rand_b64 48)"
set_env POSTGRES_PASSWORD "$(rand_hex 32)"
set_env APP_DB_PASSWORD "$(rand_hex 32)"
set_env INITIAL_ADMIN_PASSWORD "$INITIAL"
info ".env mit zufälligen Geheimnissen angelegt."

# ---------- Backup-Schlüssel ----------
KEYFILE=
if [[ $(printf %s "$BASTION_BACKUP_KEY" | tr "[:upper:]" "[:lower:]") =~ ^(j|ja|y|yes)$ ]]; then
  info "Erzeuge das Schlüsselpaar für das Datenbank-Backup …"
  if ! docker compose run --rm --no-deps -T backup keygen >bastion-backup-key.txt.tmp; then
    rm -f bastion-backup-key.txt.tmp
    fail "Schlüssel konnte nicht erzeugt werden (docker compose run --rm backup keygen)."
  fi
  mv bastion-backup-key.txt.tmp bastion-backup-key.txt
  chmod 600 bastion-backup-key.txt
  RECIPIENT=$(grep -o 'age1[0-9a-z]*' bastion-backup-key.txt | head -1)
  [ -n "$RECIPIENT" ] || fail "Kein öffentlicher Schlüssel in bastion-backup-key.txt."
  set_env BACKUP_AGE_RECIPIENTS "$RECIPIENT"
  KEYFILE="$(pwd)/bastion-backup-key.txt"
fi

# ---------- Start ----------
echo
info "Starte Bastion (lädt beim ersten Mal die Images) …"
docker compose up -d
info "Warte, bis Bastion bereit ist …"
state=
for _ in $(seq 1 90); do
  id=$(docker compose ps -q bastion 2>/dev/null || true)
  state=$( [ -n "$id" ] && docker inspect -f '{{.State.Health.Status}}' "$id" 2>/dev/null || true)
  [ "$state" = "healthy" ] && break
  sleep 2
done
[ "$state" = "healthy" ] || fail "Bastion ist nach 3 Minuten nicht bereit. Protokoll: cd $(pwd) && docker compose logs bastion migrate"

# ---------- Zusammenfassung ----------
echo
bold "Bastion läuft."
echo
info "Ersteinrichtung:   $PUBLIC_URL/setup"
info "Benutzername:      admin"
info "Initialpasswort:   $INITIAL   (gilt einmal; danach vergeben Sie Ihr eigenes Masterpasswort)"
echo
info "Ordner:            $(pwd)"
info "Wichtig:"
info " • .env enthält die Geheimnisse der Installation. Bewahren Sie eine Kopie getrennt vom Server auf"
info "   (ohne APP_SECRET sind 2FA-Secrets und das SMTP-Passwort nach einer Wiederherstellung nicht mehr lesbar)."
if [ -n "$KEYFILE" ]; then
  info " • $KEYFILE enthält den PRIVATEN Schlüssel der Datenbank-Backups."
  info "   Zweimal offline aufbewahren (z. B. ausgedruckt und auf einem USB-Stick) und danach vom Server löschen."
else
  info " • Das Datenbank-Backup ist noch nicht eingerichtet (https://github.com/ccbusse/bastion/blob/master/docs/OPERATIONS.de.md#datenbank-backup)."
fi
if [ -n "$PROXY" ]; then
  SERVER_IP=$(hostname -I 2>/dev/null | awk '{print $1}' || true)
  info " • Proxy davor: Das Backend dort per HTTPS ansprechen (${SERVER_IP:-<IP dieses Servers>}, Port $HTTPS_PORT, verschlüsselt)."
  info "   pfSense/HAProxy: Backend → Encrypt(SSL) = yes, SSL checks = no. Unverschlüsselt ergibt das eine Weiterleitungsschleife."
  info "   Bastion nutzt ein Zertifikat seiner lokalen CA; das Zertifikat für die Browser stellt der Proxy bereit."
  info "   Firewall: Port $HTTPS_PORT dieses Servers nur vom Proxy ($TRUSTED_PROXIES) erreichbar machen, nicht direkt aus dem Netz."
elif [ "$BASTION_DOMAIN" = "localhost" ]; then
  info " • Für localhost erzeugt Bastion ein selbstsigniertes Zertifikat: die Browserwarnung einmal bestätigen."
else
  info " • Für $BASTION_DOMAIN holt Bastion automatisch ein Let's-Encrypt-Zertifikat (DNS und Ports $HTTP_PORT/$HTTPS_PORT müssen erreichbar sein)."
fi
info " • Danach in Bastion: Hilfe & Einstieg → Erste Schritte."
