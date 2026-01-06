#!/bin/sh
set -eu
set -o pipefail 2>/dev/null || true

# -----------------------------------------------------------------------------
# clean_all.sh
#
# Remove local-only directories so you can restart clean.
# Safe: does NOT touch scripts/, recipes/, files/, version.env.example, README, LICENSE.
# -----------------------------------------------------------------------------

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
cd "$ROOT_DIR"

echo "[*] Cleaning local dirs: cache/ work/ out/ archive/"

rm -rf ./cache ./work ./out ./archive

mkdir -p ./cache ./work ./out ./archive

echo "[+] Done."
echo "    Next:"
echo "      cp version.env.example version.env   # optional local config"
echo "      ./scripts/fetch_ib.sh --ver <ver> --target <vendor/soc>"
echo "      ./scripts/info.sh     --ver <ver> --target <vendor/soc>"
echo "      ./scripts/build.sh    --ver <ver> --target <vendor/soc> --profile <profile> --recipe recipes/minimal"
