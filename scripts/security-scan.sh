#!/usr/bin/env bash
# Lokaler Sicherheits-Scan für Bastion (manuell starten; läuft unter Linux, macOS und Git Bash unter Windows).
# Alle Werkzeuge laufen als Docker-Container, installiert werden muss nur Docker und Node.js 24 (für die eigenen Tests).
#
#   bash scripts/security-scan.sh            # alles
#   SKIP_DYNAMIC=1 bash scripts/security-scan.sh   # ohne Testinstanz (nur Code, Abhängigkeiten, Images)
#
# Schritte:
#   1. Semgrep        statische Code-Analyse (TypeScript/React, C#, OWASP Top 10, Secrets)
#      .NET-Analyse   Sicherheitsregeln des C#-Compilers (CA2100, CA3xxx, CA5xxx)
#   2. gitleaks       Geheimnisse in der gesamten Git-Historie
#   3. Abhängigkeiten dotnet list package --vulnerable, npm audit (web, extension), Trivy über die Lockfiles
#   4. Trivy Images   bastion, bastion-caddy, bastion-backup (frisch gebaut) und Fehlkonfigurationen der Dockerfiles
#   5. Testinstanz    eigene Sicherheitstests (tests/security, Angriffe aus allen Rollen) gegen eine isolierte Instanz
#   6. OWASP ZAP      Angriffe von außen auf die laufende Instanz: ohne Anmeldung und mit Sitzung eines Tenant-Admins
#
# Ergebnis: security-reports/<Zeitpunkt>/ mit zusammenfassung.md und den Rohberichten der Werkzeuge (Ordner ist in .gitignore).
# Der Scan ändert nichts am Code und an keiner bestehenden Instanz; Testinstanz und Scan-Images werden am Ende entfernt,
# auch bei Abbruch. Dauer: komplett ca. 20 Minuten, mit SKIP_DYNAMIC=1 ca. 10 Minuten.
set -uo pipefail

cd "$(dirname "$0")/.."
# Git Bash: Pfade in docker-Argumenten nicht umschreiben (nur je docker-Aufruf, sonst findet run.sh seine Dateien nicht)
DOCKER=(env MSYS_NO_PATHCONV=1 docker)
ROOT=$(pwd -W 2>/dev/null || pwd)               # Windows-Pfad für Docker-Volumes
STAMP=$(date +%Y-%m-%d_%H%M)
OUT="security-reports/$STAMP"
OUT_ABS="$ROOT/$OUT"
mkdir -p "$OUT"
SUMMARY="$OUT/zusammenfassung.md"

# Fest angegebene Versionen (wie in der CI), damit Ergebnisse vergleichbar bleiben
SEMGREP=semgrep/semgrep:1.142.0
GITLEAKS=ghcr.io/gitleaks/gitleaks:v8.30.1@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f
TRIVY=aquasec/trivy:0.76.1@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c
ZAP=ghcr.io/zaproxy/zaproxy:2.17.0
PROJECT=bastion-securityscan
IMAGE=bastion:securityscan

# Aufräumen auch bei Abbruch (Strg+C, Fehler): Testinstanz samt Volumes und die nur für den Scan gebauten Images entfernen.
# Die Platzhalter dienen nur dazu, dass compose die Pflichtvariablen findet.
cleanup() {
  APP_SECRET=x POSTGRES_PASSWORD=x APP_DB_PASSWORD=x docker compose -p "$PROJECT" -f compose.yml -f tests/security/compose.test.yml \
    down -v --remove-orphans >/dev/null 2>&1
  docker image rm "$IMAGE" bastion-caddy:securityscan bastion-backup:securityscan >/dev/null 2>&1
  rm -rf "$OUT/dotnet-analyse-build"
}
trap cleanup EXIT

declare -a ROWS=()
row() { ROWS+=("| $1 | $2 | $3 |"); echo "==> $1: $2 – $3"; }
step() { echo; echo "############ $* ############"; }

# ---------- 1. Semgrep ----------
step "1a/6 Semgrep (statische Code-Analyse)"
"${DOCKER[@]}" run --rm -v "$ROOT:/src" -w /src "$SEMGREP" semgrep scan \
  --config p/csharp --config p/typescript --config p/react --config p/owasp-top-ten --config p/secrets \
  --metrics=off --exclude node_modules --exclude dist --exclude '*.test.mjs' --exclude 'tests/' --exclude bin --exclude obj \
  --json --output "$OUT/semgrep.json" server/src web/src extension/src >"$OUT/semgrep.log" 2>&1
n=$(node -e "const r=require('./$OUT/semgrep.json');console.log(r.results.length)" 2>/dev/null || echo "?")
perr=$(node -e "const r=require('./$OUT/semgrep.json');console.log(new Set(r.errors.map(e=>(e.path||e.message||'').split(':')[0])).size)" 2>/dev/null || echo "?")
note=""; [ "$perr" != "0" ] && note=" ($perr Dateien nicht lesbar, v. a. neuere C#-Syntax; C# deckt die .NET-Analyse ab)"
if [ "$n" = "0" ]; then row "Semgrep" "OK" "keine Treffer$note"; else row "Semgrep" "PRÜFEN" "$n Treffer (semgrep.json)$note"; fi

# .NET-Sicherheitsregeln des Compilers (versteht jede C#-Syntax): SQL-Injection CA2100, Injection CA3xxx, Kryptografie CA5xxx.
# Geprüfte, beabsichtigte Stellen (scripts/security-scan/ca-geprueft.txt) werden nicht mehr gemeldet.
step "1b/6 .NET-Sicherheitsanalyse (Roslyn)"
dotnet build server/src/Bastion.Server -c Release --no-incremental -p:AnalysisLevel=latest-all -p:TreatWarningsAsErrors=false \
  -o "$OUT/dotnet-analyse-build" >"$OUT/dotnet-analyse.log" 2>&1
grep -oE "[A-Za-z]+\.cs\([0-9]+,[0-9]+\): warning CA(2100|3[0-9]{3}|5[0-9]{3})[^[]*" "$OUT/dotnet-analyse.log" | sort -u \
  | grep -vFf <(grep -v '^#' scripts/security-scan/ca-geprueft.txt | grep .) >"$OUT/dotnet-analyse-treffer.txt"
rm -rf "$OUT/dotnet-analyse-build"
n=$(grep -c . "$OUT/dotnet-analyse-treffer.txt")
if ! grep -q "0 Fehler\|0 Error" "$OUT/dotnet-analyse.log"; then row ".NET-Analyse" "FEHLER" "Build fehlgeschlagen (dotnet-analyse.log)"
elif [ "$n" = "0" ]; then row ".NET-Analyse" "OK" "keine neuen Sicherheitswarnungen"
else row ".NET-Analyse" "PRÜFEN" "$n Warnungen (dotnet-analyse-treffer.txt)"; fi

# ---------- 2. gitleaks ----------
step "2/6 gitleaks (Geheimnisse in der Git-Historie)"
if "${DOCKER[@]}" run --rm -v "$ROOT:/repo" "$GITLEAKS" git /repo --redact --no-banner --exit-code 1 \
  --report-format json --report-path /repo/"$OUT"/gitleaks.json >"$OUT/gitleaks.log" 2>&1; then
  row "gitleaks" "OK" "keine Geheimnisse in der Historie"
else
  row "gitleaks" "FUND" "siehe gitleaks.json"
fi

# ---------- 3. Abhängigkeiten ----------
step "3/6 Abhängigkeiten"
( cd server && dotnet list package --vulnerable --include-transitive ) >"$OUT/dotnet-vulnerable.txt" 2>&1
if grep -q "has the following vulnerable packages" "$OUT/dotnet-vulnerable.txt"; then row ".NET-Pakete" "FUND" "dotnet-vulnerable.txt"
elif grep -qi "error" "$OUT/dotnet-vulnerable.txt"; then row ".NET-Pakete" "FEHLER" "dotnet-vulnerable.txt"
else row ".NET-Pakete" "OK" "keine bekannten Schwachstellen"; fi
for p in web extension; do
  ( cd "$p" && npm audit --omit=dev --json ) >"$OUT/npm-audit-$p.json" 2>/dev/null
  ( cd "$p" && npm audit --json ) >"$OUT/npm-audit-$p-alle.json" 2>/dev/null
  prod=$(node -e "const v=require('./$OUT/npm-audit-$p.json').metadata.vulnerabilities;console.log(v.total)" 2>/dev/null || echo "?")
  all=$(node -e "const v=require('./$OUT/npm-audit-$p-alle.json').metadata.vulnerabilities;console.log(v.total)" 2>/dev/null || echo "?")
  if [ "$prod" = "0" ] && [ "$all" = "0" ]; then row "npm ($p)" "OK" "keine bekannten Schwachstellen"
  elif [ "$prod" = "0" ]; then row "npm ($p)" "HINWEIS" "ausgeliefert: 0, Build-Werkzeuge: $all"
  else row "npm ($p)" "FUND" "ausgeliefert: $prod, gesamt: $all (npm-audit-$p.json)"; fi
done
"${DOCKER[@]}" run --rm -v "$ROOT:/src" "$TRIVY" fs --no-progress --timeout 15m --skip-dirs "**/bin" --skip-dirs "**/obj" --skip-dirs "**/dist" --scanners vuln,misconfig --severity MEDIUM,HIGH,CRITICAL \
  --skip-dirs node_modules --skip-dirs tests --format json --output /src/"$OUT"/trivy-repo.json /src >"$OUT/trivy-repo.log" 2>&1
n=$(node -e "const r=require('./$OUT/trivy-repo.json');let v=0,m=0;for(const x of r.Results||[]){v+=(x.Vulnerabilities||[]).length;m+=(x.Misconfigurations||[]).filter(c=>c.Status==='FAIL').length}console.log(v+' Schwachstellen, '+m+' Fehlkonfigurationen')" 2>/dev/null || echo "?")
case "$n" in "0 Schwachstellen, 0 Fehlkonfigurationen") row "Trivy (Repo)" "OK" "$n";; *) row "Trivy (Repo)" "PRÜFEN" "$n (trivy-repo.json)";; esac

# ---------- 4. Images ----------
step "4/6 Images bauen und prüfen"
docker build -q -t "$IMAGE" . >"$OUT/build-bastion.log" 2>&1 && \
docker build -q -t bastion-caddy:securityscan caddy >"$OUT/build-caddy.log" 2>&1 && \
docker build -q -t bastion-backup:securityscan backup >"$OUT/build-backup.log" 2>&1 || { row "Images" "FEHLER" "Build fehlgeschlagen (build-*.log)"; }
for img in "$IMAGE" bastion-caddy:securityscan bastion-backup:securityscan; do
  name=${img%%:*}
  "${DOCKER[@]}" run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$OUT_ABS:/out" "$TRIVY" image --no-progress \
    --severity HIGH,CRITICAL --ignore-unfixed --format json --output "/out/trivy-$name.json" "$img" >"$OUT/trivy-$name.log" 2>&1
  n=$(node -e "const r=require('./$OUT/trivy-$name.json');console.log((r.Results||[]).reduce((s,x)=>s+(x.Vulnerabilities||[]).length,0))" 2>/dev/null || echo "?")
  if [ "$n" = "0" ]; then row "Trivy ($name)" "OK" "keine HIGH/CRITICAL mit Fix"; else row "Trivy ($name)" "FUND" "$n HIGH/CRITICAL (trivy-$name.json)"; fi
done

# ---------- 5./6. Testinstanz, eigene Angriffe, ZAP ----------
if [ "${SKIP_DYNAMIC:-0}" = "1" ]; then
  row "Sicherheitstests" "ÜBERSPRUNGEN" "SKIP_DYNAMIC=1"
  row "OWASP ZAP" "ÜBERSPRUNGEN" "SKIP_DYNAMIC=1"
else
  step "5/6 Eigene Sicherheitstests gegen eine isolierte Instanz"
  ( cd web && npm ci --no-audit --no-fund >/dev/null 2>&1 )
  PROJECT=$PROJECT KEEP=1 BASTION_TEST_IMAGE=$IMAGE bash tests/security/run.sh >"$OUT/sicherheitstests.log" 2>&1
  pass=$(grep -E "^ℹ pass" "$OUT/sicherheitstests.log" | awk '{print $3}')
  fail=$(grep -E "^ℹ fail" "$OUT/sicherheitstests.log" | awk '{print $3}')
  if [ "${fail:-x}" = "0" ]; then row "Sicherheitstests" "OK" "$pass bestanden"; else row "Sicherheitstests" "FUND" "${fail:-?} fehlgeschlagen, ${pass:-?} bestanden (sicherheitstests.log)"; fi

  step "6/6 OWASP ZAP (ohne Anmeldung und als Tenant-Admin)"
  # ZAP teilt sich das Netz des Bastion-Containers und spricht die App direkt an (ohne Umweg über den Host)
  APP_CONTAINER=$(docker ps -q --filter "label=com.docker.compose.project=$PROJECT" --filter "label=com.docker.compose.service=bastion")
  TARGET=http://127.0.0.1:3000
  ZAPRUN=(env MSYS_NO_PATHCONV=1 docker run --rm --network "container:$APP_CONTAINER" -v "$OUT_ABS:/zap/wrk:rw" -t "$ZAP")
  "${ZAPRUN[@]}" zap-full-scan.py -t "$TARGET" -m 3 -T 25 -I -j \
    -r zap-anonym.html -J zap-anonym.json >"$OUT/zap-anonym.log" 2>&1
  # Angemeldet: Sitzungscookie eines Tenant-Admins aus den Testdaten; CSRF-Header, damit auch schreibende Anfragen ankommen
  COOKIE=$(node scripts/security-scan/session.mjs 2>"$OUT/zap-session.log")
  if [ -n "$COOKIE" ]; then
    "${ZAPRUN[@]}" zap-full-scan.py -t "$TARGET" -m 3 -T 25 -I -j \
      -z "-config replacer.full_list(0).description=cookie -config replacer.full_list(0).enabled=true -config replacer.full_list(0).matchtype=REQ_HEADER -config replacer.full_list(0).matchstr=Cookie -config replacer.full_list(0).regex=false -config replacer.full_list(0).replacement=$COOKIE -config replacer.full_list(1).description=csrf -config replacer.full_list(1).enabled=true -config replacer.full_list(1).matchtype=REQ_HEADER -config replacer.full_list(1).matchstr=X-Requested-With -config replacer.full_list(1).regex=false -config replacer.full_list(1).replacement=bastion" \
      -r zap-angemeldet.html -J zap-angemeldet.json >"$OUT/zap-angemeldet.log" 2>&1
  fi
  for k in anonym angemeldet; do
    f="$OUT/zap-$k.json"
    [ -f "$f" ] || { row "ZAP ($k)" "FEHLER" "kein Bericht (zap-$k.log)"; continue; }
    n=$(node -e "const r=require('./$f');const c={};for(const s of r.site||[])for(const a of s.alerts||[]){const k=a.riskdesc.split(' ')[0];c[k]=(c[k]||0)+1}console.log(['High','Medium','Low','Informational'].map(k=>k+': '+(c[k]||0)).join(', '))" 2>/dev/null || echo "?")
    case "$n" in "High: 0, Medium: 0"*) row "ZAP ($k)" "OK" "$n";; *) row "ZAP ($k)" "PRÜFEN" "$n (zap-$k.html)";; esac
  done
fi

# ---------- Zusammenfassung ----------
{
  echo "# Bastion – Sicherheits-Scan $STAMP"
  echo
  echo "Version $(cat VERSION), Commit $(git rev-parse --short HEAD)$(git diff --quiet || echo ' (mit lokalen Änderungen)')"
  echo
  echo "| Prüfung | Ergebnis | Details |"
  echo "|---|---|---|"
  printf '%s\n' "${ROWS[@]}"
  echo
  echo "Rohberichte liegen im selben Ordner. *PRÜFEN* heißt: Treffer ansehen, nicht jeder ist eine Lücke."
  echo "Bekannte Fehlalarme: ZAP „Bypassing 403“ (Pfade wie /%20/api/… erreichen keinen Controller, GET liefert nur die Startseite),"
  echo "ZAP „Private IP Disclosure“ (Beispieladresse 192.168.1.10 im Hilfetext der Notfall-Backup-Ziele)."
} >"$SUMMARY"
echo; cat "$SUMMARY"
