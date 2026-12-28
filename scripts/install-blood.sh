#!/bin/bash
# Installs the Blood toolchain pinned in package.blood into DIR for CI. Update the digests with the pin.
set -euo pipefail
cd "$(dirname "$0")/.."
dir=${1:?expected an installation directory}
version=$(sed -n 's/^ *toolchain: "\([0-9.]*\)".*/\1/p' package.blood)
case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) file=macos-arm64.tar.gz sha=d057a989731a975d68da322a5cee546b72dff5a0553ae9a7df0bf3cdbe2bf028 ;;
  Linux-aarch64) file=linux-arm64.tar.gz sha=5dfb7513c951b806aa32caf6c2bfedefd07e509571634624f5f27062ad219870 ;;
  Linux-x86_64) file=linux-x86_64.tar.gz sha=48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6 ;;
  MINGW*-x86_64 | MSYS*-x86_64) file=windows-x86_64.zip sha=99ce754484151e748bb0a02d67c5e2889c25ba56f1b1a805a28bc4d96d3f3cbb ;;
  *) echo "Blood has no toolchain for $(uname -sm)" >&2; exit 1 ;;
esac
mkdir -p "$dir"
archive="$dir/blood-$version-$file"
curl -fsSL --retry 3 "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-$file" -o "$archive"
if command -v sha256sum >/dev/null; then actual=$(sha256sum "$archive"); else actual=$(shasum -a 256 "$archive"); fi
[[ ${actual#\\} == "$sha "* ]] || { echo "Blood toolchain checksum mismatch" >&2; exit 1; }
bin=$dir
if [[ $file == *.zip ]]; then
  unzip -q "$archive" -d "$dir"
  bin=$(dirname "$(find "$dir" -name blood.exe | head -n 1)")
else
  # The archive's file times let the compiler trust its own standard library.
  tar -xpzf "$archive" -C "$dir"
fi
rm "$archive"
if [[ -n ${GITHUB_PATH:-} ]]; then
  if command -v cygpath >/dev/null; then cygpath -w "$bin"; else echo "$bin"; fi >> "$GITHUB_PATH"
fi
"$bin/blood" --version
