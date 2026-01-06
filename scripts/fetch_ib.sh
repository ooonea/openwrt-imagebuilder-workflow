#!/bin/sh
set -eu
set -o pipefail 2>/dev/null || true

# Resolve repo root (works even if run from elsewhere)
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
cd "$ROOT_DIR"

usage() {
  cat >&2 <<'EOF'
Usage:
  ./scripts/fetch_ib.sh --ver <openwrt-version> --target <vendor/soc> [--arch <host-arch>]

Examples:
  ./scripts/fetch_ib.sh --ver 25.12.0-rc2 --target qualcommax/ipq807x
  ./scripts/fetch_ib.sh --ver 24.10.2 --target x86/64 --arch Linux-x86_64

Notes:
- If version.env exists, it provides defaults (OWRT_VER, TARGET, HOST_ARCH).
- CLI flags override version.env.
EOF
  exit 2
}

# Load defaults if present (optional)
if [ -f "./version.env" ]; then
  # shellcheck disable=SC1091
  . ./version.env
fi

OWRT_VER_CLI=""
TARGET_CLI=""
HOST_ARCH_CLI=""

while [ $# -gt 0 ]; do
  case "$1" in
    --ver)    OWRT_VER_CLI="${2:-}"; shift 2 ;;
    --target) TARGET_CLI="${2:-}"; shift 2 ;;
    --arch)   HOST_ARCH_CLI="${2:-}"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "[-] Unknown argument: $1" >&2; usage ;;
  esac
done

OWRT_VER="${OWRT_VER_CLI:-${OWRT_VER:-}}"
TARGET="${TARGET_CLI:-${TARGET:-}}"
HOST_ARCH="${HOST_ARCH_CLI:-${HOST_ARCH:-Linux-x86_64}}"

[ -n "$OWRT_VER" ] || { echo "[-] Missing --ver (or OWRT_VER in version.env)" >&2; usage; }
[ -n "$TARGET" ]   || { echo "[-] Missing --target (or TARGET in version.env)" >&2; usage; }

case "$TARGET" in
  */*) : ;;
  *) echo "[-] TARGET must be vendor/soc (got: $TARGET)" >&2; exit 1 ;;
esac

VENDOR="${TARGET%%/*}"
SOC="${TARGET#*/}"
TARGET_SLUG="$(printf '%s' "$TARGET" | tr '/' '_')"

IB="openwrt-imagebuilder-${OWRT_VER}-${VENDOR}-${SOC}.${HOST_ARCH}.tar.zst"
BASE_URL="https://downloads.openwrt.org/releases/${OWRT_VER}/targets/${TARGET}"

mkdir -p cache work

echo "[*] Repo root: $ROOT_DIR"
echo "[*] Version  : $OWRT_VER"
echo "[*] Target   : $TARGET"
echo "[*] Host arch: $HOST_ARCH"
echo "[*] ImageBuilder: $IB"

if [ ! -f "cache/$IB" ]; then
  echo "[*] Download: $BASE_URL/$IB"
  curl -fL -o "cache/$IB" "${BASE_URL}/${IB}"
else
  echo "[*] Cache hit: cache/$IB"
fi

echo "[*] Download sha256sums"
curl -fL -o "cache/sha256sums-${OWRT_VER}-${TARGET_SLUG}" "${BASE_URL}/sha256sums"

echo "[*] Verify checksum"
(
  cd cache
  SUMFILE="sha256sums-${OWRT_VER}-${TARGET_SLUG}"
  awk -v f="$IB" '
    $2==("*"f) { print $1"  "f; found=1; exit }
    END { exit found?0:1 }
  ' "$SUMFILE" | sha256sum -c -
)

OUT="work/ib-${OWRT_VER}-${TARGET_SLUG}"
echo "[*] Extract to: $OUT"
rm -rf "$OUT"
mkdir -p "$OUT"

if command -v unzstd >/dev/null 2>&1; then
  tar --use-compress-program=unzstd -xf "cache/$IB" -C "$OUT" --strip-components=1
elif command -v zstd >/dev/null 2>&1; then
  zstd -dc "cache/$IB" | tar -xf - -C "$OUT" --strip-components=1
else
  echo "[-] Need 'unzstd' or 'zstd' to extract $IB" >&2
  exit 1
fi

echo "[+] Ready: $OUT"
echo "    Next: ./scripts/info.sh --ver \"$OWRT_VER\" --target \"$TARGET\""
