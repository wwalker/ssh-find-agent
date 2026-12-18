#!/usr/bin/env bash
# Exercise ranking without contacting or terminating real agents.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/bin" "$work/sockets"
export HOME="$work"
export PATH="$work/bin:$PATH"
export PROBE_LOG="$work/probes"
cat > "$work/bin/ssh-add" <<'MOCK'
#!/bin/bash
printf '%s\n' "$SSH_AUTH_SOCK" >> "$PROBE_LOG"
case "${SSH_AUTH_SOCK##*/}" in
  empty) printf '%s\n' 'The agent has no identities.'; exit 1 ;;
  broken) printf '%s\n' 'Error connecting to agent' >&2; exit 2 ;;
  refused) printf '%s\n' 'error fetching identities: communication with agent failed' >&2; exit 1 ;;
  slow) exit 124 ;;
  one|one-other) count=1 ;;
  nine) count=9 ;;
  ten) count=10 ;;
  *) exit 2 ;;
esac
printf 'warning on stderr\n' >&2
for ((i=0; i<count; i++)); do printf '256 SHA256:test%s key (ED25519)\n' "$i"; done
MOCK
cat > "$work/bin/timeout" <<'MOCK'
#!/bin/bash
shift
exec "$@"
MOCK
chmod +x "$work/bin/ssh-add" "$work/bin/timeout"
source "$root/ssh-find-agent.sh"
# Supply only private fixture paths; discovery itself is not under test.
sfa_find_all_agent_sockets() {
  _ssh_agent_sockets=("${fixtures[@]}")
}
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
check() {
  local expected=$1
  shift
  fixtures=("$@")
  : > "$PROBE_LOG"
  ssh-find-agent -a || fail 'auto selection failed'
  [[ "$SSH_AUTH_SOCK" == "$expected" ]] || fail "expected $expected, got $SSH_AUTH_SOCK"
  [[ $(wc -l < "$PROBE_LOG") -eq ${#fixtures[@]} ]] || fail 'agent probed more than once'
}
# Put the empty agent lexically last, as in the reported failure.
mkdir -p "$work/a" "$work/z"
check "$work/a/one" "$work/a/one" "$work/z/empty"
check "$work/z/empty" "$work/z/empty"
check "$work/sockets/ten" "$work/sockets/nine" "$work/sockets/ten"
# Equal-ranked agents must both survive sorting; identical records are deduplicated.
fixtures=("$work/sockets/one" "$work/sockets/one-other" "$work/sockets/one")
sfa_init
sfa_print_choose_menu > "$work/list"
[[ $(wc -l < "$work/list") -eq 2 ]] || fail 'equal scores or duplicates mishandled'
# Failed probes must not remove the shared directory or its contents.
touch "$work/sockets/marker"
check "$work/sockets/one" "$work/sockets/broken" "$work/sockets/slow" "$work/sockets/refused" "$work/sockets/one"
[[ -f "$work/sockets/marker" ]] || fail 'socket directory was removed'
fixtures=("$work/sockets/broken" "$work/sockets/refused")
if ssh-find-agent -a; then fail 'selected an unreachable agent'; fi
# Exercise the no-timeout branch directly.
sfa_init
_sfa_no_timeout_command=1
sfa_test_agent_socket "$work/sockets/one" || fail 'no-timeout probe failed'
[[ ${_live_agent_list[0]} == "1:$work/sockets/one" ]] || fail 'incorrect no-timeout rank'
printf 'PASS: agent selection and non-destructive probing\n'
