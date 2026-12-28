#!/bin/bash
# Compares the pinned Blood toolchain with upstream releases and security advisories. Needs gh.
# Fails when an advisory affects the pinned version, or the pin is older than MAX_AGE_DAYS.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=anomalyco/blood
max_age=${MAX_AGE_DAYS:-30}
pin=v$(sed -n 's/^ *toolchain: "\([0-9.]*\)".*/\1/p' package.blood)
[[ $pin =~ ^v[0-9]+(\.[0-9]+)+$ ]] || { echo "cannot read the toolchain pin from package.blood" >&2; exit 1; }

pinned_at=$(gh api "repos/$repo/releases/tags/$pin" --jq .published_at)
latest=$(gh api "repos/$repo/releases/latest" --jq .tag_name)
age=$(jq -nr --arg at "$pinned_at" '(now - ($at | fromdateiso8601)) / 86400 | floor')

# Lists the advisories that affect the pin. Their dates say nothing about that: many are published
# after the release that fixes them. One that does not clearly spare the pin is listed too.
affecting() {
  jq -r --arg pin "${pin#v}" '
    def version: split(".") | map(tonumber) | until(. == [] or last != 0; .[:-1]);
    def holds($v):
      if .op == "<" then $v < .version elif .op == "<=" then $v <= .version
      elif .op == ">" then $v > .version elif .op == ">=" then $v >= .version
      else $v == .version end;
    # A range is a list of bounds that all apply, such as ">= 0.0.16, <= 0.0.22".
    def verdict($v):
      ((.vulnerable_version_range // "") | split(",")) as $parts
      | [$parts[] | capture("^ *(?<op>[<>]=?|=) *(?<version>[0-9]+(\\.[0-9]+)*) *$") | .version |= version] as $bounds
      | if $bounds == [] or ($bounds | length) < ($parts | length) then "unclear"
        elif all($bounds[]; holds($v)) then "affected"
        elif any($bounds[]; (.op | startswith(">")) and (holds($v) | not)) then "clear"
        elif any((.patched_versions // "") | scan("[0-9]+(?:\\.[0-9]+)+") | version; . <= $v) then "clear"
        else "unclear" end;
    .[] | select(.published_at and (.withdrawn_at | not))
    | [.vulnerabilities[]? | {verdict: verdict($pin | version), fix: (.patched_versions // "")}] as $found
    | [$found[] | select(.verdict == "affected") | .fix] as $affected
    | (if $affected != [] then
        ($affected | map(select(. != "")) | unique | join(", ")) as $fixes
        | if $fixes == "" then "no fix listed" else "fixed in \($fixes)" end
      elif $found == [] or any($found[]; .verdict == "unclear") then "affected versions unclear, check by hand"
      else empty end) as $note
    | "- \(.severity // "unknown"): \(.html_url) (\($note))"'
}
advisories=$(gh api --paginate "repos/$repo/security-advisories?per_page=100" | affecting)

failed=0
report="Blood is pinned to $pin, released $age days ago. The latest release is $latest."
if [[ -n $advisories ]]; then
  report+=$'\n\n'"Security advisories affecting $pin:"$'\n'"$advisories"
  failed=1
fi
if [[ $latest != "$pin" ]] && (( age > max_age )); then
  report+=$'\n\n'"The pin is more than $max_age days old. Update it as AGENTS.md describes."
  failed=1
fi
echo "$report"
if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then echo "$report" >> "$GITHUB_STEP_SUMMARY"; fi
if [[ $failed == 0 && $latest != "$pin" && -n ${GITHUB_ACTIONS:-} ]]; then echo "::notice::Blood $latest is available; $pin is pinned."; fi
exit $failed
