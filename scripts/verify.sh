#!/bin/sh
set -eu
set -o pipefail 2>/dev/null || true

# -----------------------------------------------------------------------------
# verify.sh
#
# Compare installed package NAMES on a running OpenWrt router (apk) against the
# package NAMES listed in an ImageBuilder-generated *.manifest file.
#
# Read-only: does NOT install/remove anything on the router.
# -----------------------------------------------------------------------------

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
cd "$ROOT_DIR"

usage() {
  cat >&2 <<'EOF'
Usage:
  ./scripts/verify.sh --img <image.sysupgrade.bin> [--host <host>] [--user <user>] [--port <port>] [--identity <keyfile>] [--no-board]

Examples:
  ./scripts/verify.sh --img out/foo.sysupgrade.bin --host 192.168.1.1
  ./scripts/verify.sh --img out/foo.sysupgrade.bin --host root@192.168.1.1
  ./scripts/verify.sh --img out/foo.sysupgrade.bin --host 192.168.1.1 --user root
  ./scripts/verify.sh --img out/foo.sysupgrade.bin --host 192.168.1.1 --port 2222
  ./scripts/verify.sh --img out/foo.sysupgrade.bin --host 192.168.1.1 --identity ~/.ssh/id_ed25519

Notes:
- --img is required.
- --host can be omitted if ROUTER_HOST is set in version.env.
- If --host already contains "user@host", it overrides --user.
- This checks ONLY package NAMES (not versions). That's intentional for rebuilds.
EOF
  exit 2
}

# Load defaults if present (optional).
if [ -f "./version.env" ]; then
  # shellcheck disable=SC1091
  . ./version.env
fi

IMG=""
HOST=""
SSH_USER="${ROUTER_USER:-root}"
SSH_PORT=""
SSH_ID=""
SHOW_BOARD="1"

# Parse flags (POSIX style).
while [ $# -gt 0 ]; do
  case "$1" in
    --img)      IMG="${2:-}"; shift 2 ;;
    --host)     HOST="${2:-}"; shift 2 ;;
    --user)     SSH_USER="${2:-}"; shift 2 ;;
    --port)     SSH_PORT="${2:-}"; shift 2 ;;
    --identity) SSH_ID="${2:-}"; shift 2 ;;
    --no-board) SHOW_BOARD="0"; shift 1 ;;
    -h|--help)  usage ;;
    --) shift; break ;;
    *) echo "[-] Unknown argument: $1" >&2; usage ;;
  esac
done

[ -n "$IMG" ] || { echo "[-] Missing --img" >&2; usage; }
[ -f "$IMG" ] || { echo "[-] Image not found: $IMG" >&2; exit 1; }

case "$IMG" in
  *.sysupgrade.bin) : ;;
  *) echo "[-] Expected a .sysupgrade.bin path (got: $IMG)" >&2; exit 1 ;;
esac

MANIFEST="${IMG%.sysupgrade.bin}.manifest"
[ -f "$MANIFEST" ] || { echo "[-] Manifest not found: $MANIFEST" >&2; exit 1; }

# Host resolution: CLI --host wins; otherwise fallback to version.env.
if [ -z "$HOST" ]; then
  HOST="${ROUTER_HOST:-}"
fi
[ -n "$HOST" ] || { echo "[-] Missing --host (and ROUTER_HOST is not set in version.env)" >&2; usage; }

# Build user@host (if HOST already has user@host, keep it).
case "$HOST" in
  *@*) ROUTER="$HOST" ;;
  *)   ROUTER="${SSH_USER}@${HOST}" ;;
esac

# Build ssh options (kept simple and explicit).
SSH_OPTS=""
if [ -n "$SSH_PORT" ]; then
  SSH_OPTS="$SSH_OPTS -p $SSH_PORT"
fi
if [ -n "$SSH_ID" ]; then
  SSH_OPTS="$SSH_OPTS -i $SSH_ID"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "[*] Router  : $ROUTER"
echo "[*] Image   : $IMG"
echo "[*] Manifest: $MANIFEST"

# Sanity: SSH works and apk exists on the router.
echo "[*] Check SSH + apk on router..."
# shellcheck disable=SC2086
ssh $SSH_OPTS "$ROUTER" 'command -v apk >/dev/null' || {
  echo "[-] apk not found on router (or SSH failed)" >&2
  exit 1
}

# Collect installed package names from the router.
# We intentionally ignore versions to keep this future-proof for rebuilds.
echo "[*] Collect installed package names from router..."
# shellcheck disable=SC2086
ssh $SSH_OPTS "$ROUTER" 'apk list --manifest' \
  | awk 'NF {print $1}' \
  | sort -u > "$tmp/router.names"

# Collect expected package names from the image manifest.
echo "[*] Collect expected package names from image manifest..."
awk 'NF {print $1}' "$MANIFEST" | sort -u > "$tmp/image.names"

ONLY_ROUTER="$(comm -23 "$tmp/router.names" "$tmp/image.names" || true)"
ONLY_IMAGE="$(comm -13 "$tmp/router.names" "$tmp/image.names" || true)"

if [ -z "$ONLY_ROUTER" ] && [ -z "$ONLY_IMAGE" ]; then
  echo
  echo "[OK] No differences: installed package names match the image manifest."
else
  echo
  echo "[WARN] Differences found (names only):"

  if [ -n "$ONLY_ROUTER" ]; then
    echo
    echo "=== Present on router, but NOT in image manifest ==="
    printf "%s\n" "$ONLY_ROUTER"
  fi

  if [ -n "$ONLY_IMAGE" ]; then
    echo
    echo "=== Present in image manifest, but NOT installed on router ==="
    printf "%s\n" "$ONLY_IMAGE"
  fi

  echo
  echo "[!] Interpretation tips:"
  echo "    - 'Present on router only' usually means manual installs or leftover packages."
  echo "    - 'Present in image only' usually means your image recipe expects packages not installed."
fi

if [ "$SHOW_BOARD" = "1" ]; then
  echo
  echo "[*] Board (sanity):"
  # shellcheck disable=SC2086
  ssh $SSH_OPTS "$ROUTER" 'ubus call system board' | sed -n '1,120p'
fi
