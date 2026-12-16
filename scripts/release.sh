#!/bin/bash
# Publie la version du fichier VERSION sur GitHub. Usage : scripts/release.sh "Notes de version"
set -euo pipefail
cd "$(dirname "$0")/.."
source config.sh
[ -n "$UPDATE_REPOSITORY" ] || { echo "Renseignez UPDATE_REPOSITORY dans config.sh"; exit 1; }
# Dossier séparé : on peut publier même si l'app de dist/ est ouverte.
export DIST=.build/release-dist
scripts/test.sh
scripts/build.sh
gh release create "v$(cat VERSION)" "$DIST/T-ranslate.zip" --repo "$UPDATE_REPOSITORY" \
  --title "T-ranslate $(cat VERSION)" --notes "${1:-}"
