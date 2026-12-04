#!/usr/bin/env bash
# Schreibt die Bastion-Images in einer Compose-Datei per Digest fest (Sicherheitsanalyse F-01).
#   scripts/pin-images.sh <compose.yml> <Verzeichnis mit digest-*.txt> <Ausgabe>
# digest-<name>.txt enthält je eine Zeile "ghcr.io/<owner>/<name>:<version>@sha256:<digest>" (vom Release-Workflow).
# Ergebnis: statt "${BASTION_REGISTRY:-…}/<name>:${BASTION_VERSION:-…}" steht die feste Referenz mit Digest. Docker startet
# dann genau das geprüfte und signierte Image, auch wenn jemand das Tag in der Registry später umhängt.
set -euo pipefail

IN=${1:?Compose-Datei fehlt}
DIGESTS=${2:?Verzeichnis mit digest-*.txt fehlt}
OUT=${3:?Ausgabedatei fehlt}

cp "$IN" "$OUT"
for name in bastion bastion-caddy bastion-backup; do
  file="$DIGESTS/digest-$name.txt"
  [ -f "$file" ] || { echo "Fehlt: $file" >&2; exit 1; }
  ref=$(grep -E "^[a-z0-9./-]+/$name:[0-9]+\.[0-9]+\.[0-9]+@sha256:[0-9a-f]{64}$" "$file" | head -1 || true)
  [ -n "$ref" ] || { echo "Keine gültige Referenz mit Digest in $file" >&2; exit 1; }
  # Nur genau das Image dieses Namens ersetzen (bastion nicht in bastion-caddy/-backup)
  sed -i -E "s#image: \\$\\{BASTION_REGISTRY:-[^}]+\\}/$name:\\$\\{BASTION_VERSION:-[^}]+\\}\$#image: $ref#" "$OUT"
done
# Kopfkommentar anpassen: Die Version kommt jetzt aus dieser Datei, nicht mehr aus BASTION_VERSION in .env
sed -i -E 's#^\# Fertige, signierte Images aus der GitHub Container Registry.*$#\# Fertige, signierte Images aus der GitHub Container Registry, per Digest festgelegt (genau dieses Release).\n\# Aktualisieren mit update.sh aus dem neuen Release; BASTION_VERSION in .env wird nicht mehr verwendet.#' "$OUT"

# Kontrolle: keine veränderlichen Tags mehr, jedes Image mit Digest
if grep -E '^\s*image:' "$OUT" | grep -v '@sha256:[0-9a-f]\{64\}' >/dev/null; then
  echo "Nicht alle Images sind per Digest festgelegt:" >&2
  grep -E '^\s*image:' "$OUT" | grep -v '@sha256:' >&2
  exit 1
fi
if grep -v '^\s*#' "$OUT" | grep -q 'BASTION_VERSION'; then
  echo "BASTION_VERSION kommt noch vor" >&2
  exit 1
fi
echo "Images per Digest festgelegt: $(grep -cE '^\s*image:' "$OUT") in $OUT"
