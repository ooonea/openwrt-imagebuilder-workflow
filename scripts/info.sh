#!/bin/sh
set -eu
set -o pipefail 2>/dev/null || true

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
cd "$ROOT_DIR"

usage() {
  cat >&2 <<'EOF'
Usage:
  ./scripts/info.sh --ver <openwrt-version> --target <vendor/soc>

Examples:
  ./scripts/info.sh --ver 25.12.0-rc2 --target qualcommax/ipq807x

Notes:
- This uses the already extracted ImageBuilder under work/.
- Run fetch first: ./scripts/fetch_ib.sh ...
EOF
  exit 2
}

if [ -f "./version.env" ]; then
  # shellcheck disable=SC1091
  . ./version.env
fi

OWRT_VER_CLI=""
TARGET_CLI=""

while [ $# -gt 0 ]; do
  case "$1" in
    --ver)    OWRT_VER_CLI="${2:-}"; shift 2 ;;
    --target) TARGET_CLI="${2:-}"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "[-] Unknown argument: $1" >&2; usage ;;
  esac
done

OWRT_VER="${OWRT_VER_CLI:-${OWRT_VER:-}}"
TARGET="${TARGET_CLI:-${TARGET:-}}"

[ -n "$OWRT_VER" ] || { echo "[-] Missing --ver (or OWRT_VER in version.env)" >&2; usage; }
[ -n "$TARGET" ]   || { echo "[-] Missing --target (or TARGET in version.env)" >&2; usage; }

TARGET_SLUG="$(printf '%s' "$TARGET" | tr '/' '_')"
IBDIR="work/ib-${OWRT_VER}-${TARGET_SLUG}"

[ -d "$IBDIR" ] || { echo "[-] ImageBuilder not found: $IBDIR (run fetch first)" >&2; exit 1; }

(
  cd "$IBDIR"
  make info
)
