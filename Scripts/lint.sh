#!/usr/bin/env bash
# Lint di iMAGE Surfer (US-005, AC-4): swift-format in modalità lint e SwiftLint su App/ e
# Packages/. Spikes/ resta fuori. Entrambi gli strumenti girano sempre; lo script esce con 1 se
# almeno uno segnala una violazione, con 2 se SwiftLint non è installato.
set -uo pipefail
cd "$(dirname "$0")/.."

if ! command -v swiftlint >/dev/null 2>&1; then
  echo "SwiftLint non trovato: brew install swiftlint" >&2
  exit 2
fi

status=0

echo "==> swift-format"
find App Packages -name '*.swift' -not -path '*/.build/*' -print0 \
  | xargs -0 swift format lint --strict --configuration .swift-format || status=1

echo "==> SwiftLint"
swiftlint lint --strict --quiet --config .swiftlint.yml || status=1

if [ "$status" -eq 0 ]; then
  echo "Lint: nessuna violazione"
else
  echo "Lint: violazioni trovate"
fi
exit "$status"
