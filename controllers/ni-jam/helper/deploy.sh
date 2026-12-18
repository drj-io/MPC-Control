#!/usr/bin/env bash
# deploy.sh - for working on the Maschine JAM's helper: build it, copy it to the MPC and start
# it in place of the one running.
#
# Usage:
#   controllers/ni-jam/helper/deploy.sh mpc-address          the real JAM
#   controllers/ni-jam/helper/deploy.sh --sim mpc-address    a JAM in this computer's browser
#
#   --sim   run the helper with its simulated JAM, and open it here: the page is served on the
#           MPC to the MPC itself only (127.0.0.1:8740), and reached from here through SSH
#           (ssh -L 8740:127.0.0.1:8740). Stays in the foreground holding the tunnel; Ctrl-C
#           closes it and puts the helper back on the real JAM.
#
# To install the JAM with its helper, use install.sh in the project root: it copies the helper
# that build.sh made and needs no Go. This is the shortcut after a change to the helper:
# build.sh, then the helper files to the JAM's folder on the MPC, then "jam-helper.sh restart"
# there (or "sim").
#
# Needs Go (https://go.dev) on this computer, Developer SSH on the MPC, and the JAM installed on
# the MPC. It does not touch the MPC software: nothing restarts, no project is lost.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEVICE="$HERE/.."
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
conf() { sed -n "s/^$1=//p" "$DEVICE/device.conf" | head -n 1 | tr -d '\r' | sed 's/[[:space:]]*$//'; }

SIM=0; HOST="${MPC_HOST:-}"; PORT=8740
while [ $# -gt 0 ]; do
  case "$1" in
    --sim)     SIM=1 ;;
    -h|--help) sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)        die "unknown option: $1 (try --help)" ;;
    *)         HOST="$1" ;;
  esac
  shift
done
[ -n "$HOST" ] || die "no MPC address given (usage: deploy.sh [--sim] mpc-xl.local)"

HELPER=$(conf helper); FOLDER=$(conf folder)
[ -n "$HELPER" ] && [ -n "$FOLDER" ] || die "device.conf has no helper= or folder="
DEST="/nvme/MPC Documents/Devices/$FOLDER"

"$HERE/build.sh"

TARGET="root@${HOST}"
SSH_OPTS=(-o ConnectTimeout=10)
ssh -n "${SSH_OPTS[@]}" "$TARGET" "[ -d '$DEST' ]" \
  || die "no '$DEST' on ${HOST} (or no connection): install the JAM first, with install.sh --device ni-jam"
echo "Copying to ${TARGET}:${DEST} ..."
# Under another name first, so that a copy that breaks off leaves the old program whole.
for f in "$HELPER" "$HELPER.sh" "$HELPER.so"; do
  [ -f "$DEVICE/$f" ] || continue
  scp -q "${SSH_OPTS[@]}" "$DEVICE/$f" "$TARGET:/tmp/$f.new" </dev/null || die "couldn't copy $f to ${TARGET}"
  ssh -n "${SSH_OPTS[@]}" "$TARGET" "mv -f '/tmp/$f.new' '$DEST/$f'" || die "couldn't put $f in place"
done
HOW=restart; [ "$SIM" = 1 ] && HOW=sim
ssh -n "${SSH_OPTS[@]}" "$TARGET" "
  sh '$DEST/$HELPER.sh' $HOW || exit 1
  sleep 2
  if sh '$DEST/$HELPER.sh' status >/dev/null; then echo 'The helper is running. Its log (journalctl -u $HELPER):'
  else echo 'The helper stopped again. Its log (journalctl -u $HELPER):' >&2; fi
  journalctl -u $HELPER -n 6 --no-pager -o cat
  sh '$DEST/$HELPER.sh' status >/dev/null
" || die "the helper is not running on ${HOST}"

[ "$SIM" = 1 ] || exit 0
URL="http://127.0.0.1:$PORT/"
echo
echo "The simulated JAM: $URL (Ctrl-C here to close it and go back to the real JAM)"
back() {
  echo
  echo "Putting the helper back on the real JAM ..."
  ssh -n "${SSH_OPTS[@]}" "$TARGET" "sh '$DEST/$HELPER.sh' restart" || true
}
trap back EXIT
( sleep 1.5; command -v open >/dev/null 2>&1 && open "$URL" || { command -v xdg-open >/dev/null 2>&1 && xdg-open "$URL"; } || true ) &
ssh -N "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -L "$PORT:127.0.0.1:$PORT" "$TARGET"
