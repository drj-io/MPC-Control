#!/usr/bin/env bash
# helper_sh_test.sh - jam-helper.sh (the script that runs the Maschine JAM's helper on the MPC as
# a service) against stand-ins for systemctl, systemd-run and pidof: what it asks systemd for,
# that it never leaves two helpers running, and that probe gives the JAM back afterwards.
# (Modelled on tests/push-2/helper_sh_test.sh.)
#
# The stand-ins keep their state in files: "active" exists while the service runs, "strays"
# holds the PIDs of helpers started some other way, and "calls" lists what was run.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/controllers/ni-jam/jam-helper.sh"
T=$(mktemp -d); trap 'kill $(cat "$T/strays" 2>/dev/null) 2>/dev/null; rm -rf "$T"' EXIT
mkdir "$T/bin" "$T/dev"
cp "$SCRIPT" "$T/dev/jam-helper.sh"
# The program: notes how it was run (probe runs it straight, not through systemd).
program() { printf '#!/bin/sh\necho "program $*" >> "$T/calls"\nexit %s\n' "${1:-0}" > "$T/dev/jam-helper"; }
program

cat > "$T/bin/systemctl" <<'FAKE'
#!/bin/sh
echo "systemctl $*" >> "$T/calls"
case "$1" in
  is-active) [ -f "$T/active" ] ;;
  stop)      rm -f "$T/active" ;;
  *)         exit 0 ;;
esac
FAKE
cat > "$T/bin/systemd-run" <<'FAKE'
#!/bin/sh
echo "systemd-run $*" >> "$T/calls"
[ -f "$T/refuse" ] && exit 1
: > "$T/active"
FAKE
cat > "$T/bin/pidof" <<'FAKE'
#!/bin/sh
for pid in $(cat "$T/strays" 2>/dev/null); do kill -0 "$pid" 2>/dev/null && printf '%s ' "$pid"; done
FAKE
chmod +x "$T/bin/"*
export T PATH="$T/bin:$PATH" JAM_HELPER_RUN="$T/run-copy"

failed=0; count=0
ok()   { count=$((count + 1)); echo "  ok   $1"; }
fail() { count=$((count + 1)); failed=$((failed + 1)); echo "  FAIL $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }
run() { sh "$T/dev/jam-helper.sh" "$@" > "$T/out" 2>&1; }
calls() { grep -c "$1" "$T/calls" 2>/dev/null || true; }

: > "$T/calls"; run start
check "start: exits 0" "[ $? = 0 ]"
check "start: the program is copied to where it runs from" "cmp -s '$T/dev/jam-helper' '$T/run-copy'"
check "start: a service named jam-helper, restarted if it fails, running the copy on the real JAM" \
  "grep -q -- \"systemd-run --unit=jam-helper .*-p Restart=on-failure .*$T/run-copy run -dir $T/dev\$\" '$T/calls'"

: > "$T/calls"; run start
check "start while running: nothing is started" "[ \$(calls systemd-run) = 0 ]"

: > "$T/calls"; program; echo '# newer' >> "$T/dev/jam-helper"; run restart
check "restart: the service is stopped, then started" "[ \$(calls 'systemctl stop') = 1 ] && [ \$(calls systemd-run) = 1 ]"
check "restart: the new program is the one that runs" "cmp -s '$T/dev/jam-helper' '$T/run-copy'"

: > "$T/calls"; run sim
check "sim: stopped, then started with the browser JAM" \
  "[ \$(calls 'systemctl stop') = 1 ] && grep -q 'run-copy sim -dir ' '$T/calls'"
: > "$T/calls"; run restart
check "restart after sim: back to the real JAM" "grep -q 'run-copy run -dir ' '$T/calls'"

: > "$T/calls"; run restart extra
check "a command with something after it: refused, nothing run" "[ $? = 2 ] && [ ! -s '$T/calls' ]"

: > "$T/calls"; run probe
check "probe: the service is stopped first" "[ \$(calls 'systemctl stop') = 1 ]"
check "probe: the program asks its questions here, beside the script's folder" "grep -q \"^program probe -dir $T/dev\$\" '$T/calls'"
check "probe: then the service starts again" \
  "[ \$(calls systemd-run) = 1 ] && [ \$(grep -n 'program probe' '$T/calls' | cut -d: -f1) -lt \$(grep -n systemd-run '$T/calls' | cut -d: -f1) ]"
program 3; : > "$T/calls"; run probe
check "a probe that fails: its status is passed on, and the service starts again" "[ $? = 3 ] && [ \$(calls systemd-run) = 1 ]"
program

run status; check "status while running: 'running', exit 0" "[ $? = 0 ] && grep -qx running '$T/out'"
: > "$T/calls"; run stop
check "stop: the service is stopped" "[ \$(calls 'systemctl stop') = 1 ] && [ ! -f '$T/active' ]"
run status; check "status when stopped: 'not running', exit 1" "[ $? = 1 ] && grep -qx 'not running' '$T/out'"

# A helper started some other way must be gone first: only one program can have the JAM.
sleep 300 & stray=$!; disown
echo "$stray" > "$T/strays"
: > "$T/calls"; run start
check "start with another helper running: it is stopped first" "! kill -0 $stray 2>/dev/null"
check "start with another helper running: then the service starts" "[ \$(calls systemd-run) = 1 ]"
run stop

( trap '' TERM; while :; do sleep 1; done ) & stray=$!; disown
sleep 1
echo "$stray" > "$T/strays"
: > "$T/calls"; run start
check "a helper that won't stop: start fails and starts nothing" "[ $? != 0 ] && [ \$(calls systemd-run) = 0 ]"
kill -KILL "$stray" 2>/dev/null; : > "$T/strays"

rm -f "$T/dev/jam-helper"
: > "$T/calls"; run start
check "no program beside the script: start fails and says so" "[ $? != 0 ] && grep -q 'no jam-helper beside' '$T/out'"
program

: > "$T/refuse"; run start
check "systemd refusing: start fails" "[ $? != 0 ]"
rm -f "$T/refuse"

run; check "no command: usage, exit 2" "[ $? = 2 ] && grep -q usage '$T/out'"
run wibble; check "an unknown command: usage, exit 2" "[ $? = 2 ]"

echo "  $count check(s), $failed failed"
[ "$failed" = 0 ]
