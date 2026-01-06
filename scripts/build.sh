#!/bin/sh
set -eu
set -o pipefail 2>/dev/null || true

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
cd "$ROOT_DIR"

usage() {
  cat >&2 <<'EOF'
Usage:
  ./scripts/build.sh --ver <openwrt-version> --target <vendor/soc> --profile <profile> [--recipe <dir>] [--tag <tag>]

Examples:
  ./scripts/build.sh --ver 25.12.0-rc2 --target qualcommax/ipq807x --profile linksys_mx5300 --recipe recipes/luci-openssl --tag openssl
  ./scripts/build.sh --ver 24.10.2 --target x86/64 --profile generic --recipe recipes/minimal

Notes:
- Requires extracted ImageBuilder in work/ (run fetch first).
- recipe dir should contain pkgs.add and pkgs.del (both optional).
- files/ overlay is injected only if it contains at least one file.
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
PROFILE_CLI=""
RECIPE_CLI=""
TAG_CLI=""

while [ $# -gt 0 ]; do
  case "$1" in
    --ver)     OWRT_VER_CLI="${2:-}"; shift 2 ;;
    --target)  TARGET_CLI="${2:-}"; shift 2 ;;
    --profile) PROFILE_CLI="${2:-}"; shift 2 ;;
    --recipe)  RECIPE_CLI="${2:-}"; shift 2 ;;
    --tag)     TAG_CLI="${2:-}"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "[-] Unknown argument: $1" >&2; usage ;;
  esac
done

OWRT_VER="${OWRT_VER_CLI:-${OWRT_VER:-}}"
TARGET="${TARGET_CLI:-${TARGET:-}}"
PROFILE="${PROFILE_CLI:-${PROFILE:-}}"
RECIPE_DIR="${RECIPE_CLI:-${RECIPE_DIR:-}}"
BUILD_TAG="${TAG_CLI:-${BUILD_TAG:-custom}}"

[ -n "$OWRT_VER" ] || { echo "[-] Missing --ver (or OWRT_VER in version.env)" >&2; usage; }
[ -n "$TARGET" ]   || { echo "[-] Missing --target (or TARGET in version.env)" >&2; usage; }
[ -n "$PROFILE" ]  || { echo "[-] Missing --profile (or PROFILE in version.env)" >&2; usage; }

TARGET_SLUG="$(printf '%s' "$TARGET" | tr '/' '_')"
IBDIR="work/ib-${OWRT_VER}-${TARGET_SLUG}"
OUTDIR="out"

[ -d "$IBDIR" ] || { echo "[-] ImageBuilder not found: $IBDIR (run fetch first)" >&2; exit 1; }

mkdir -p "$OUTDIR" "$IBDIR/tmp"
export TMPDIR="$ROOT_DIR/$IBDIR/tmp"

# Resolve recipe files
ADD_FILE=""
DEL_FILE=""

if [ -n "$RECIPE_DIR" ]; then
  ADD_FILE="$RECIPE_DIR/pkgs.add"
  DEL_FILE="$RECIPE_DIR/pkgs.del"
else
  # Fallback: support root-level pkgs.add/pkgs.del if present
  [ -f "./pkgs.add" ] && ADD_FILE="./pkgs.add" || true
  [ -f "./pkgs.del" ] && DEL_FILE="./pkgs.del" || true
fi

# Read package lists (ignore empty lines and comments).
ADD=""
DEL=""

if [ -n "$ADD_FILE" ] && [ -f "$ADD_FILE" ]; then
  ADD="$(awk 'NF && $1 !~ /^#/ {print $1}' "$ADD_FILE" | tr '\n' ' ')"
fi

if [ -n "$DEL_FILE" ] && [ -f "$DEL_FILE" ]; then
  DEL="$(awk 'NF && $1 !~ /^#/ {print "-"$1}' "$DEL_FILE" | tr '\n' ' ')"
fi

PACKAGES="$ADD $DEL"

STAMP="$(date +%F_%H%M)"
BASENAME="${STAMP}_openwrt-${OWRT_VER}_${TARGET_SLUG}_${PROFILE}_${BUILD_TAG}"
LOG="${OUTDIR}/${BASENAME}.build.log"

echo "[*] Repo root : $ROOT_DIR" | tee "$LOG"
echo "[*] Version   : $OWRT_VER" | tee -a "$LOG"
echo "[*] Target    : $TARGET" | tee -a "$LOG"
echo "[*] Profile   : $PROFILE" | tee -a "$LOG"
echo "[*] Tag       : $BUILD_TAG" | tee -a "$LOG"
[ -n "$RECIPE_DIR" ] && echo "[*] Recipe    : $RECIPE_DIR" | tee -a "$LOG" || true
echo "[*] PACKAGES  : $PACKAGES" | tee -a "$LOG"

FILES_ARG=""
if [ -d "files" ] && [ "$(find files -type f | wc -l | tr -d ' ')" != "0" ]; then
  FILES_ARG="FILES=$ROOT_DIR/files"
  echo "[*] Using FILES overlay: files/" | tee -a "$LOG"
fi

FIFO="$(mktemp -u)"
mkfifo "$FIFO"
tee -a "$LOG" <"$FIFO" &
TEEPID=$!

(
  cd "$IBDIR"
  make image PROFILE="$PROFILE" PACKAGES="$PACKAGES" $FILES_ARG
) >"$FIFO" 2>&1
RC=$?

rm -f "$FIFO"
wait "$TEEPID" || true

if [ $RC -ne 0 ]; then
  echo "[-] Build failed (rc=$RC). See log: $LOG" >&2
  exit $RC
fi

BINPATH="$IBDIR/bin/targets/${TARGET}"
SYSUP="$(ls -1t "$BINPATH"/*"${PROFILE}"*sysupgrade.bin 2>/dev/null | head -n1 || true)"
MANI="$(ls -1t "$BINPATH"/*"${PROFILE}"*.manifest 2>/dev/null | head -n1 || true)"

[ -n "$SYSUP" ] || { echo "[-] sysupgrade.bin not found in $BINPATH" >&2; exit 1; }
[ -n "$MANI"  ] || { echo "[-] manifest not found in $BINPATH" >&2; exit 1; }

cp -a "$SYSUP" "${OUTDIR}/${BASENAME}.sysupgrade.bin"
cp -a "$MANI"  "${OUTDIR}/${BASENAME}.manifest"
sha256sum "${OUTDIR}/${BASENAME}.sysupgrade.bin" > "${OUTDIR}/${BASENAME}.sha256"

echo "[+] Firmware: ${OUTDIR}/${BASENAME}.sysupgrade.bin"
echo "[+] Manifest: ${OUTDIR}/${BASENAME}.manifest"
echo "[+] SHA256  : ${OUTDIR}/${BASENAME}.sha256"
echo "[+] Log     : ${OUTDIR}/${BASENAME}.build.log"
