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
# SWIFT_TREAT_WARNINGS_AS_ERRORS=YES per l'app.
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

check_dependencies() {
  local external local_paths
  external=$(grep -nE '\.package\(\s*url:' Packages/*/Package.swift \
    | grep -v 'https://github.com/groue/GRDB.swift' || true)
  local_paths=$(grep -nE '\.package\(\s*(name:[^,]*,\s*)?path:' Packages/*/Package.swift \
    | grep -vE 'path:\s*"\.\./[A-Za-z]+"' || true)
  if [ -n "$external" ] || [ -n "$local_paths" ]; then
    echo "Dipendenza non ammessa (NFR-S8 / AC-7):" >&2
    [ -n "$external" ] && echo "$external" >&2
    [ -n "$local_paths" ] && echo "$local_paths" >&2
    exit 1
  fi
  echo "Dipendenze: nessuna dipendenza esterna non ammessa"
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
  xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
    -derivedDataPath "$DERIVED" -quiet SWIFT_TREAT_WARNINGS_AS_ERRORS=YES build
  echo "==> app: build riuscita ($DERIVED/Build/Products/Debug/iMAGE Surfer.app)"
}

app_universal() {
  xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
    -derivedDataPath "$DERIVED" -quiet ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
    SWIFT_TREAT_WARNINGS_AS_ERRORS=YES build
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
