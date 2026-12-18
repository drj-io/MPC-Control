#!/bin/sh
# jam-helper.sh - runs the Maschine JAM's helper on the MPC, as a service of its own.
#
# This file and the program (jam-helper) are copied beside the JAM's script by the installer.
#
#   sh jam-helper.sh start      start the helper, unless it is running. Needed after each
#                               power-on: the service exists in memory only. The JAM's script
#                               does it through jam-helper.so; so does the installer.
#   sh jam-helper.sh restart    stop it, and start the copy beside this file. The installer does
#                               this after copying a new one.
#   sh jam-helper.sh sim        stop it, and start it with a JAM in a web browser instead of the
#                               real one (deploy.sh --sim, to work on the JAM without a JAM).
#                               "restart" goes back to the real one.
#   sh jam-helper.sh probe      stop it, check the JAM with someone at it (questions on this
#                               terminal), then start it again. install.sh --probe runs this.
#   sh jam-helper.sh stop       stop it (the JAM goes dark, and the MPC loses its MIDI ports)
#   sh jam-helper.sh status     say whether it is running
#
# The helper runs as a transient systemd service (jam-helper), so it is not part of the MPC
# software: it has its own log (journalctl -u jam-helper) and is restarted if it fails. Nothing
# is written to the MPC's system: the service exists in memory only, and the program runs from
# a copy in /run (memory), so that the drive this folder is on is never kept busy and the file
# here can be replaced while the helper runs. (Adapted from the Push 2's push2-helper.sh.)
UNIT=jam-helper
RUN="${JAM_HELPER_RUN:-/run/$UNIT}"       # the running copy (another place only for tests)
HERE=$(cd "$(dirname "$0")" && pwd) || exit 1
unset LD_PRELOAD                           # the MPC software's own; not for what is started here

active() { systemctl is-active --quiet "$UNIT"; }
# (pidof, not pgrep -x: the MPC's busybox pgrep finds nothing with -x.)
others() { [ -n "$(pidof "$UNIT" 2>/dev/null)" ]; }

# Stop every helper there is: the service, and any started some other way. Only one program can
# have the JAM. A plain TERM: the helper switches the JAM's lights off and writes what it keeps.
stop() {
  if active; then systemctl stop "$UNIT" || return 1; fi
  others || return 0
  for pid in $(pidof "$UNIT"); do kill -TERM "$pid" 2>/dev/null; done
  n=0
  while others && [ $n -lt 6 ]; do sleep 1; n=$((n + 1)); done
  if others; then echo "jam-helper.sh: a helper is still running and did not stop" >&2; return 1; fi
}

# copy: the program, to memory, from beside this file.
copy() {
  if [ ! -f "$HERE/$UNIT" ]; then echo "jam-helper.sh: no $UNIT beside this file" >&2; return 1; fi
  cp "$HERE/$UNIT" "$RUN.new" && chmod 755 "$RUN.new" && mv -f "$RUN.new" "$RUN"
}

# start [run|sim]
start() {
  how="${1:-run}"
  if active; then return 0; fi
  stop || return 1
  copy || return 1
  systemctl reset-failed "$UNIT" >/dev/null 2>&1
  systemd-run --unit="$UNIT" --quiet --collect --description="Maschine JAM helper" \
    -p Restart=on-failure -p RestartSec=3 -p Nice=5 "$RUN" "$how" -dir "$HERE"
}

command="${1:-}"
[ $# -gt 0 ] && shift
[ $# -eq 0 ] || { echo "usage: sh jam-helper.sh start | restart | sim | probe | stop | status" >&2; exit 2; }
case "$command" in
  start)   start ;;
  restart) stop && start ;;
  sim)     stop && start sim ;;
  probe)   stop || exit 1
           copy || exit 1
           "$RUN" probe -dir "$HERE"
           status=$?
           start
           exit $status ;;
  stop)    stop ;;
  status)  if active; then echo "running"; else echo "not running"; exit 1; fi ;;
  *)       echo "usage: sh jam-helper.sh start | restart | sim | probe | stop | status" >&2; exit 2 ;;
esac
