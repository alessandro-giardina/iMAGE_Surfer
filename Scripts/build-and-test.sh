#!/usr/bin/env bash
# Comando unico di build e test di iMAGE Surfer (US-005, AC-3).
#
# Uso: Scripts/build-and-test.sh [fase]
#   packages-build  guardia delle dipendenze (NFR-S8), poi build di ogni pacchetto sotto Packages/
#   packages-test   test Swift Testing di ogni pacchetto
#   app-build       build Debug del target applicativo (architettura attiva)
#   app-universal   build Release universale arm64 + x86_64, verificata con lipo (ADR-017)
#   all             le quattro fasi in quest'ordine (predefinita)
#
# Ogni diagnostica del compilatore è un errore: -warnings-as-errors per i pacchetti,
# SWIFT_TREAT_WARNINGS_AS_ERRORS = YES nelle impostazioni del solo target applicativo. Non si passa
# a riga di comando: Xcode 16 lo applicherebbe anche ai target dei pacchetti, che compila con
# -suppress-warnings, e le due opzioni sono in conflitto.
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT=iMAGESurfer.xcodeproj
SCHEME=iMAGESurfer
DERIVED=build/DerivedData

PACKAGES=()
for m in Packages/*/Package.swift; do
  [ -e "$m" ] || continue
  PACKAGES+=("$(dirname "$m")")
done
if [ ${#PACKAGES[@]} -eq 0 ]; then
  echo "Nessun pacchetto trovato sotto Packages/" >&2
  exit 1
fi

usage() {
  echo "Uso: $0 [packages-build|packages-test|app-build|app-universal|all]" >&2
}

# Guardia delle dipendenze (NFR-S8, AC-7). Legge il manifest valutato da SwiftPM
# (`swift package dump-package`), non il testo: una dichiarazione su più righe, con `name:` o da
# registro non la aggira. Ammessi: GRDB.swift come unica dipendenza remota e, come dipendenze
# locali, solo pacchetti fratelli sotto Packages/. Nel progetto Xcode sono ammessi solo
# riferimenti locali sotto Packages/ e, come remoto, GRDB.swift.
GRDB_URL_RE='^https://github\.com/groue/GRDB\.swift(\.git)?$'

check_dependencies() {
  local root offending="" p found
  root="$(pwd -P)"
  for p in "${PACKAGES[@]}"; do
    found=$(swift package dump-package --package-path "$p" | awk -v pkg="$p/Package.swift" \
      -v grdb="$GRDB_URL_RE" -v allowed="$root/Packages" '
        /^  "dependencies" : \[/ { in_deps = 1; next }
        in_deps && /^  \]/ { in_deps = 0 }
        !in_deps { next }
        /"sourceControl" : \[/ { kind = "remota" }
        /"fileSystem" : \[/ { kind = "locale" }
        /"registry" : \[/ { print pkg ": dipendenza da registro" }
        /"urlString" : "/ {
          split($0, f, "\""); url = f[4]
          if (url !~ grdb) print pkg ": dipendenza remota " url
        }
        kind == "locale" && /"path" : "/ {
          split($0, f, "\""); path = f[4]; parent = path; sub(/\/[^\/]+$/, "", parent)
          if (parent != allowed) print pkg ": dipendenza locale fuori da Packages/ " path
        }
      ')
    [ -n "$found" ] && offending+="$found"$'\n'
  done
  found=$(grep -nE 'repositoryURL = ' "$PROJECT/project.pbxproj" \
    | grep -vE 'repositoryURL = "?https://github\.com/groue/GRDB\.swift(\.git)?"?;' || true)
  [ -n "$found" ] && offending+="$found"$'\n'
  found=$(grep -nE 'relativePath = ' "$PROJECT/project.pbxproj" \
    | grep -vE 'relativePath = "?Packages/[A-Za-z]+"?;' || true)
  [ -n "$found" ] && offending+="$found"$'\n'
  if [ -n "$offending" ]; then
    echo "Dipendenza non ammessa (NFR-S8 / AC-7):" >&2
    printf '%s' "$offending" >&2
    exit 1
  fi
  echo "Dipendenze: nessuna dipendenza esterna non ammessa"
}

# Esegue xcodebuild. In GitHub Actions, se fallisce, ripete le righe `error:` come annotazioni
# (`::error::`), che restano leggibili dalla pagina dell'esecuzione senza aprire il log.
run_xcodebuild() {
  local log
  log="$(mktemp "${TMPDIR:-/tmp}/xcodebuild.XXXXXX")"
  if xcodebuild "$@" 2>&1 | tee "$log"; then
    rm -f "$log"
    return 0
  fi
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    grep -E 'error:' "$log" | sort -u | head -20 | sed 's/^/::error::/' || true
  fi
  rm -f "$log"
  return 1
}

packages_build() {
  check_dependencies
  for p in "${PACKAGES[@]}"; do
    echo "==> build $p/"
    swift build --package-path "$p" -Xswiftc -warnings-as-errors
  done
}

packages_test() {
  for p in "${PACKAGES[@]}"; do
    echo "==> test $p/"
    swift test --package-path "$p" -Xswiftc -warnings-as-errors
  done
}

app_build() {
  run_xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
    -derivedDataPath "$DERIVED" -quiet build
  echo "==> app: build riuscita ($DERIVED/Build/Products/Debug/iMAGE Surfer.app)"
}

app_universal() {
  run_xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
    -derivedDataPath "$DERIVED" -quiet ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build
  local bin archs_found
  bin="$DERIVED/Build/Products/Release/iMAGE Surfer.app/Contents/MacOS/iMAGE Surfer"
  archs_found=$(lipo -archs "$bin")
  echo "==> app universale: $archs_found"
  case " $archs_found " in
    *" arm64 "*) ;;
    *) echo "Binario non universale (AC-8): manca arm64" >&2; exit 1 ;;
  esac
  case " $archs_found " in
    *" x86_64 "*) ;;
    *) echo "Binario non universale (AC-8): manca x86_64" >&2; exit 1 ;;
  esac
}

case "${1:-all}" in
  packages-build) packages_build ;;
  packages-test) packages_test ;;
  app-build) app_build ;;
  app-universal) app_universal ;;
  all)
    packages_build
    packages_test
    app_build
    app_universal
    ;;
  *)
    usage
    exit 2
    ;;
esac
