#!/bin/bash
# Release metadata for the executables in DIR.
#   bundle.sh write DIR VERSION OS/ARCH...   writes decide-manifest.json and checksums.txt
#   bundle.sh check DIR [OS/ARCH...]         verifies them, and that exactly these platforms are listed
set -euo pipefail
fail() { echo "$*" >&2; exit 1; }
mode=${1:?expected write or check}
dir=${2:?expected a directory}
shift 2

digest() { if command -v sha256sum >/dev/null; then sha256sum < "$1"; else shasum -a 256 < "$1"; fi | cut -d ' ' -f 1; }

generate() { # OUT VERSION PLATFORM...
  local out=$1 version=$2 seen=' ' separator='' platform name
  shift 2
  [[ $version =~ ^[a-zA-Z0-9_.+-]+$ ]] || fail 'invalid version'
  [[ $# -gt 0 ]] || fail 'no release platforms'
  : > "$out/checksums.txt"
  printf '{\n  "version": "%s",\n  "assets": [' "$version" > "$out/decide-manifest.json"
  for platform in "$@"; do
    [[ $platform =~ ^(linux|darwin|windows)/(amd64|arm64)$ && $seen != *" $platform "* ]] ||
      fail "invalid or duplicate platform $platform"
    seen+="$platform "
    name="decide_${platform/\//_}"
    if [[ $platform == windows/* ]]; then name+=.exe; fi
    [[ -s $dir/$name && ! -L $dir/$name ]] || fail "missing executable $dir/$name"
    local sha size
    sha=$(digest "$dir/$name")
    size=$(($(wc -c < "$dir/$name")))
    printf '%s\n    {\n      "os": "%s",\n      "arch": "%s",\n      "file": "%s",\n      "size": %s,\n      "sha256": "%s"\n    }' \
      "$separator" "${platform%/*}" "${platform#*/}" "$name" "$size" "$sha" >> "$out/decide-manifest.json"
    printf '%s  %s\n' "$sha" "$name" >> "$out/checksums.txt"
    separator=,
  done
  printf '\n  ]\n}\n' >> "$out/decide-manifest.json"
}

case "$mode" in
  write)
    version=${1:?expected a version}
    shift
    generate "$dir" "$version" "$@"
    ;;
  check)
    # Regenerating from the files and comparing catches any difference, not only the expected ones.
    manifest="$dir/decide-manifest.json"
    version=$(sed -n 's/^  "version": "\(.*\)",$/\1/p' "$manifest")
    listed=$(sed -n -e 's/^      "os": "\(.*\)",$/\1/p' -e 's/^      "arch": "\(.*\)",$/\1/p' "$manifest" | paste -d / - -)
    if [[ $# -gt 0 && $listed != "$(printf '%s\n' "$@")" ]]; then fail 'release platforms differ from the expected list'; fi
    temp=$(mktemp -d)
    trap 'rm -rf "$temp"' EXIT
    # shellcheck disable=SC2086 # one platform per word
    generate "$temp" "$version" $listed
    for file in decide-manifest.json checksums.txt; do
      cmp -s "$temp/$file" "$dir/$file" || fail "$file does not match the executables"
    done
    echo "Verified decide $version: ${listed//$'\n'/ }"
    ;;
  *) fail 'expected write or check' ;;
esac
