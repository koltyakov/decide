#!/bin/sh
# Builds decide with its version embedded: build.sh OUTPUT VERSION [TARGET]
set -eu
output=${1:?expected an output path}
version=${2:?expected a version}
target=${3:-}
case "$version" in *[!a-zA-Z0-9_.+-]*) echo 'invalid version' >&2; exit 1;; esac
mkdir -p "$(dirname "$output")"
output="$(cd "$(dirname "$output")" && pwd)/$(basename "$output")"
cd "$(dirname "$0")/.."
# Build a copy, so embedding the version never edits the checkout. It stays for the next build's cache.
stage=tmp/build
mkdir -p "$stage"
rm -rf "$stage/src"
cp -R package.blood package.lock src "$stage/"
printf 'namespace decide\n\npub const VERSION: str = "%s"\n' "$version" > "$stage/src/version.blood"
cd "$stage"
# Run on any CPU of the architecture, not only recent ones.
BLOOD_CPU="${BLOOD_CPU:-generic}"
export BLOOD_CPU
"${BLOOD:-blood}" build --release ${target:+--target "$target"} -o "$output"
