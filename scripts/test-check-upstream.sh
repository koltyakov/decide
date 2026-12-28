#!/bin/bash
# Offline exercise of the actual upstream check, with a simulated gh.
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
mkdir "$temp/bin" "$temp/scripts"
cp scripts/check-upstream.sh "$temp/scripts/"
cat > "$temp/bin/gh" <<'MOCK'
#!/bin/bash
set -euo pipefail
filter=.
for arg; do
  case "$arg" in
    */releases/latest) response=$(jq -n --arg tag "v$pin" '{tag_name: $tag}') ;;
    */releases/tags/*) response=$(jq -n --arg at "$released" '{published_at: $at}') ;;
    */security-advisories*)
      if [[ -n ${offline:-} ]]; then echo 'gh: HTTP 502' >&2; exit 1; fi
      response=$(cat "$advisories") ;;
  esac
  if [[ ${previous:-} == --jq ]]; then filter=$arg; fi
  previous=$arg
done
jq -r "$filter" <<< "$response"
MOCK
chmod +x "$temp/bin/gh"
export PATH="$temp/bin:$PATH" advisories="$temp/advisories.json" pin released
unset GITHUB_STEP_SUMMARY GITHUB_ACTIONS MAX_AGE_DAYS

# Runs the check with PIN and expects its exit code. The report is left in $report.
expect() { # NAME CODE PIN
  local status=0
  pin=$3
  printf 'Package {\n    toolchain: "%s"\n}\n' "$pin" > "$temp/package.blood"
  report=$(bash "$temp/scripts/check-upstream.sh" 2>&1) || status=$?
  [[ $status == "$2" ]] || { echo "FAIL: $1: exited $status, expected $2"; echo "$report"; exit 1; }
  echo "PASS: $1"
}
has() { grep -Fq -- "$1" <<< "$report" || { echo "FAIL: expected '$1' in:"; echo "$report"; exit 1; }; }
listed() { grep -c '^- ' <<< "$report" || true; }

# The nine advisories published after 0.0.26 for flaws that 0.0.24 had already fixed.
released=2026-12-28T19:13:20Z
jq -Rn '[inputs | split(" ") | {
  ghsa_id: .[0], severity: .[1], published_at: .[2], withdrawn_at: null
  , html_url: "https://github.com/anomalyco/blood/security/advisories/\(.[0])"
  , vulnerabilities: [{package: {ecosystem: "other", name: "Blood toolchain"}
    , vulnerable_version_range: "<= 0.0.23", patched_versions: "0.0.24"}]
}]' > "$advisories" <<'NINE'
GHSA-3fm7-8g2x-5g6g high 2026-12-28T19:35:13Z
GHSA-g3q9-9p8c-499c high 2026-12-28T19:35:15Z
GHSA-grfh-x6xf-757m high 2026-12-28T19:35:19Z
GHSA-7v7q-6j9q-867j high 2026-12-28T19:36:47Z
GHSA-wgh9-v49f-7gq7 medium 2026-12-28T19:36:52Z
GHSA-8rpm-297q-vcrf medium 2026-12-28T19:36:57Z
GHSA-8f2p-m5hr-pj66 high 2026-12-28T19:37:02Z
GHSA-28cp-gxh2-gvj6 medium 2026-12-28T19:37:06Z
GHSA-43mg-34j6-59rp low 2026-12-28T19:37:11Z
NINE
ids=$(jq -r '.[].ghsa_id' "$advisories")
[[ $(wc -l <<< "$ids") -eq 9 ]]
expect 'nine advisories fixed before the pinned release' 0 0.0.26
[[ $(listed) == 0 ]]
expect 'nine advisories fixed by the pinned release' 0 0.0.24
expect 'nine advisories that affect the pinned release' 1 0.0.23
has 'Security advisories affecting v0.0.23:'
[[ $(listed) == 9 ]]
for id in $ids; do has "$id (fixed in 0.0.24)"; done

# One advisory with RANGE and PATCHED, each a JSON value, published at AT.
advise() { # RANGE PATCHED [AT] [WITHDRAWN]
  jq -n --argjson range "$1" --argjson patched "$2" --arg at "${3:-2026-12-28T20:00:00Z}" --argjson withdrawn "${4:-null}" '[{
    severity: "high", published_at: $at, withdrawn_at: $withdrawn, html_url: "https://example.test/advisory"
    , vulnerabilities: [{vulnerable_version_range: $range, patched_versions: $patched}]}]' > "$advisories"
}
advise '"<= 0.0.26"' '"0.0.27"' 2026-12-01T00:00:00Z
expect 'an affected pin, though the advisory is older than the release' 1 0.0.26
has '- high: https://example.test/advisory (fixed in 0.0.27)'
advise '"<= 0.0.26"' null
expect 'an affected pin without a fix' 1 0.0.26
has '(no fix listed)'

advise '"<= 0.0.9"' '"0.0.10"'
expect 'versions compare as numbers, above the range' 0 0.0.26
advise '"< 0.0.100"' '"0.0.100"'
expect 'versions compare as numbers, inside the range' 1 0.0.26
advise '"< 0.1"' '"0.1"'
expect 'versions of different lengths can be equal' 0 0.1.0

advise '">= 0.0.16, <= 0.0.22"' '"0.0.23"'
expect 'a pin older than the flaw' 0 0.0.15
expect 'the first affected version' 1 0.0.16
expect 'the last affected version' 1 0.0.22
expect 'the first fixed version' 0 0.0.23
advise '"= 0.0.25"' '"0.0.26"'
expect 'a single affected version' 1 0.0.25
expect 'the version after it' 0 0.0.26

# Anything that does not clearly spare the pin has to be looked at.
for case in 'null|"0.0.24"' '"before 0.0.24"|"0.0.24"' '"> 0.0.1, before 0.0.24"|"0.0.24"' '"<= 0.0.25"|null' '"<= 0.0.25"|"0.0.27"'; do
  advise "${case%|*}" "${case#*|}"
  expect "unclear range ${case%|*} with fix ${case#*|}" 1 0.0.26
  has '(affected versions unclear, check by hand)'
done
advise '"<= 0.0.23"' '"0.0.24"'
jq '.[0].vulnerabilities = []' "$advisories" > "$temp/none" && mv "$temp/none" "$advisories"
expect 'an advisory without versions' 1 0.0.26
has '(affected versions unclear, check by hand)'
advise '"<= 0.0.23"' '"0.0.24"'
jq '.[0].vulnerabilities += [{vulnerable_version_range: "<= 0.0.26", patched_versions: "0.0.27"}]' "$advisories" > "$temp/two" && mv "$temp/two" "$advisories"
expect 'one of two ranges affects the pin' 1 0.0.26
has '(fixed in 0.0.27)'

advise '"<= 0.0.26"' null 2026-12-28T20:00:00Z '"2026-12-28T21:00:00Z"'
expect 'a withdrawn advisory' 0 0.0.26
export offline=1
expect 'advisories that cannot be read' 1 0.0.26
