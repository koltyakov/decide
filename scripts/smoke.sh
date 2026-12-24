#!/bin/bash
# Exercises a built executable as a process, offline: smoke.sh EXECUTABLE [VERSION]
set -euo pipefail
decide=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export DECIDE_CREDENTIALS_FILE="$work/credentials.json"
fail() { echo "FAIL: $*" >&2; exit 1; }
has() { grep -Fq -- "$2" <<< "$1" || fail "$3: $1"; }

out=$("$decide" --version)
has "$out" "decide version ${2:-}" 'version'

out=$(printf 'piped state' | "$decide" noul --instructions 'Q?' --dry-run)
has "$out" '"state":"piped state"' 'piped state'
out=$("$decide" systemone examples/triage.json --dry-run)
has "$out" '"endpoint":"https://api.typesafe.ai/v1/systemone"' 'recipe preview'

out=$("$decide" batch examples/triage.json --states examples/states.jsonl --jobs 4 --dry-run)
[[ $(grep -o '"index":[0-9]*' <<< "$out") == "$(awk '{print "\"index\":" NR - 1}' examples/states.jsonl)" ]] || fail "batch order: $out"

status=0
out=$("$decide" noul --bogus 2>&1 >/dev/null) || status=$?
[[ $status == 2 ]] || fail "usage error exited $status"
has "$out" '"error":"unknown flag: --bogus"' 'usage error'

hello='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"smoke","version":"1"}}}'
out=$(printf '%s\n' "$hello" '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' | "$decide" mcp)
has "$out" '"protocolVersion":"2025-06-18"' 'MCP initialization'
for tool in noul choice score box systemone models capabilities; do has "$out" "\"name\":\"$tool\"" 'MCP tools'; done

# Ctrl-C must end a read whose writer stays open. Git Bash cannot send SIGINT to a native process.
if [[ $(uname -s) != MINGW* && $(uname -s) != MSYS* ]]; then
  set -m # background jobs ignore SIGINT without job control
  mkfifo "$work/input"
  "$decide" batch examples/triage.json --dry-run < "$work/input" > "$work/rows" 2> "$work/errors" &
  pid=$!
  exec 3> "$work/input"
  echo '"first"' >&3
  for _ in $(seq 100); do if [[ -s $work/rows ]]; then break; fi; sleep 0.05; done
  has "$(cat "$work/rows")" '"ok":true' 'streamed batch row'
  kill -INT "$pid"
  status=0
  wait "$pid" || status=$?
  exec 3>&-
  [[ $status == 130 ]] || fail "interrupted batch exited $status: $(cat "$work/errors")"
fi
echo "PASS: $("$decide" version)"
