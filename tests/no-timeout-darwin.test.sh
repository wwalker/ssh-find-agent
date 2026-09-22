#!/usr/bin/env bash
# Without GNU timeout, probing a socket must call ssh-add, not a missing command.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
socket="$work/agent.sock"

set +e
out=$(/bin/bash -c '
source "'"$root"'/ssh-find-agent.sh"
sfa_init
sfa_test_agent_socket "'"$socket"'"
' 2>&1)
status=$?
set -e

if printf '%s\n' "$out" | grep -q 'timeout returned <127>'; then
  echo "still reports timeout 127:" >&2
  printf '%s\n' "$out" >&2
  exit 1
fi
if printf '%s\n' "$out" | grep -q 'sh-add'; then
  echo "still calls sh-add" >&2
  exit 1
fi
echo "ssh-find-agent darwin ok"
printf '%s\n' "$out"
rm -rf "$work"
