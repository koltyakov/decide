#!/bin/bash
# Compares the pinned Blood toolchain with upstream releases and security advisories. Needs gh.
# Fails when an advisory was published after the pinned release, or the pin is older than MAX_AGE_DAYS.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=anomalyco/blood
max_age=${MAX_AGE_DAYS:-30}
pin=v$(sed -n 's/^ *toolchain: "\([0-9.]*\)".*/\1/p' package.blood)
[[ $pin =~ ^v[0-9]+(\.[0-9]+)+$ ]] || { echo "cannot read the toolchain pin from package.blood" >&2; exit 1; }

pinned_at=$(gh api "repos/$repo/releases/tags/$pin" --jq .published_at)
latest=$(gh api "repos/$repo/releases/latest" --jq .tag_name)
age=$(jq -nr --arg at "$pinned_at" '(now - ($at | fromdateiso8601)) / 86400 | floor')
advisories=$(gh api --paginate "repos/$repo/security-advisories?per_page=100" \
  --jq ".[] | select(.published_at > \"$pinned_at\") | \"- \(.severity // \"unknown\"): \(.html_url)\"")

failed=0
report="Blood is pinned to $pin, released $age days ago. The latest release is $latest."
if [[ -n $advisories ]]; then
  report+=$'\n\nSecurity advisories published since the pinned release:\n'"$advisories"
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
